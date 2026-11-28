-- F9 (Konto löschen): delete one person's account and data in one transaction.
--
-- public.delete_account(p_user_id uuid) -> jsonb
--   Only caller: the Edge Function `delete-account` with the service role,
--   after it checked the JWT and a fresh sign-in. Every step below runs in
--   this one call, including the auth user as the very last step, so either
--   all of it happens or nothing does (the app then truthfully says "nothing
--   was deleted").
--
-- Owner decisions (Konzept 18): shared lists the person owns go to the member
-- who joined first, lists without other members are deleted (F18-08); the
-- person's published recipes are deleted together with other people's
-- ratings, comments and saves of them (F18-09); items the person added in
-- other people's lists stay, without their name.
--
-- Trips the person recorded but someone else paid go to the payer (not in trips_deleted).
-- Open shares others owe the person on trips the person paid are marked settled.
-- notifications to others about the person (related_user_id) are deleted, not unlinked.
--
-- Storage: a direct DELETE on storage.objects is blocked (trigger
-- storage.protect_delete), so the function only reads the person's files
-- before deleting anything and returns them as "storage"; the Edge Function
-- removes them afterwards through the Storage API. list-backgrounds is never
-- listed: a handed-over list may still show its image.
--
-- Returns
--   {"storage": [{"bucket": "...", "name": "..."}], "lists_deleted": n,
--    "lists_handed_over": n, "lists_left": n, "recipes_deleted": n,
--    "trips_deleted": n}
-- A second call for a deleted person deletes nothing and returns zeros;
-- "storage" lists only files still in storage.objects, so it is empty once
-- the first removal went through and lists leftovers again if it did not.
--
-- NOT applied automatically: the owner applies it (SQL editor or
-- `supabase db push`), see docs/finish/OWNER.md §8.
-- Idempotent: safe to run more than once.
-- Test: supabase/tests/delete_account_test.ts (PGlite against a stand-in of the
-- production schema, supabase/tests/fixtures/delete_account_schema.sql).

create or replace function public.delete_account(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid text;
  v_storage jsonb;
  v_handed_lists uuid[];
  v_orphan_lists uuid[];
  v_recipe_ids uuid[];
  v_lists_deleted integer;
  v_lists_left integer;
  v_recipes_deleted integer;
  v_trips_deleted integer;
begin
  if p_user_id is null then
    raise exception 'p_user_id must not be null' using errcode = '22004';
  end if;

  v_uid := p_user_id::text;

  -- Lock the person's lists and their member rows first: a concurrent join
  -- (its FK check needs a KEY SHARE lock on the list) or leave waits for the
  -- commit, so the heir picked in step 3 cannot change halfway.
  perform 1
  from public.shopping_lists l
  where l.owner_id = p_user_id
  order by l.id
  for update;

  perform 1
  from public.list_members m
  where m.list_id in (select l.id from public.shopping_lists l where l.owner_id = p_user_id)
  order by m.id
  for update;

  -- 1. Files to remove afterwards, read before anything is deleted. Owner
  --    columns catch files outside the person's folder (owner_id is text).
  select coalesce(
           pg_catalog.jsonb_agg(
             pg_catalog.jsonb_build_object('bucket', o.bucket_id, 'name', o.name)
             order by o.bucket_id collate pg_catalog."C", o.name collate pg_catalog."C"),
           '[]'::jsonb)
  into v_storage
  from (
    select distinct so.bucket_id, so.name
    from storage.objects so
    where so.bucket_id in ('profile-pictures', 'meal-photos', 'recipe-images')
      and so.name is not null
      and (
        (so.bucket_id in ('profile-pictures', 'meal-photos') and so.name like (v_uid || '/%'))
        or (so.bucket_id = 'recipe-images' and so.name like ('recipes/' || v_uid || '/%'))
        or so.owner_id = v_uid
        or so.owner = p_user_id
      )
  ) o;

  -- 2. Items the person added anywhere lose their name (added_by has NO
  --    ACTION and would block step 10).
  update public.shopping_items i
  set added_by = null
  where i.added_by = p_user_id;

  -- 3. Shared lists go to the other member who joined first; ties by row id
  --    so the result does not depend on the physical row order.
  with heirs as (
    select distinct on (m.list_id) m.list_id, m.user_id as heir_id
    from public.list_members m
    join public.shopping_lists l on l.id = m.list_id
    where l.owner_id = p_user_id
      and m.user_id is not null
      and m.user_id <> p_user_id
    order by m.list_id, m.joined_at asc nulls last, m.id
  ),
  moved as (
    update public.shopping_lists l
    set owner_id = h.heir_id
    from heirs h
    where l.id = h.list_id
    returning l.id
  )
  select coalesce(pg_catalog.array_agg(moved.id order by moved.id), '{}')
  into v_handed_lists
  from moved;

  -- The new owner_id is the heir.
  update public.list_members m
  set role = 'owner'
  from public.shopping_lists l
  where l.id = any (v_handed_lists)
    and m.list_id = l.id
    and m.user_id = l.owner_id;

  -- 4. Trips the person recorded but someone else paid belong to the payer:
  --    other people's shares in them are debts to that payer and must stay.
  update public.shopping_history h
  set user_id = h.paid_by_user_id
  where h.user_id = p_user_id
    and h.paid_by_user_id is not null
    and h.paid_by_user_id <> p_user_id;

  --    The rest of the person's trips go with their items and splits
  --    (user_id has no FK).
  delete from public.shopping_history h
  where h.user_id = p_user_id;
  get diagnostics v_trips_deleted = row_count;

  --    In the trips that stay, the person's open share counts as settled, so
  --    nobody waits for money from an account that is gone.
  update public.expense_splits s
  set is_paid = true,
      paid_at = case when s.is_paid then s.paid_at
                     else coalesce(s.paid_at, pg_catalog.now()) end,
      user_id = null
  where s.user_id = p_user_id;

  --    Likewise what others still owe the person on trips the person paid:
  --    the payer is gone, so nobody can collect it.
  update public.expense_splits s
  set is_paid = true,
      paid_at = coalesce(s.paid_at, pg_catalog.now())
  from public.shopping_history h
  where h.id = s.history_id
    and h.paid_by_user_id = p_user_id
    and not s.is_paid;

  -- 5. Lists left without other members are deleted. Other people's trips on
  --    them stay, unlinked (shopping_history.list_id has NO ACTION).
  select coalesce(pg_catalog.array_agg(l.id), '{}')
  into v_orphan_lists
  from public.shopping_lists l
  where l.owner_id = p_user_id;

  update public.shopping_history h
  set list_id = null
  where h.list_id = any (v_orphan_lists);

  delete from public.shopping_lists l
  where l.id = any (v_orphan_lists);
  get diagnostics v_lists_deleted = row_count;

  -- 6. Leave other people's lists. The handed-over lists still hold the
  --    person's member row but count as handed over, not as left.
  select pg_catalog.count(distinct m.list_id)::integer
  into v_lists_left
  from public.list_members m
  where m.user_id = p_user_id
    and m.list_id <> all (v_handed_lists);

  delete from public.list_members m
  where m.user_id = p_user_id;

  -- 7. Recipes. saves and favorites have no FK to recipes, so they go by id.
  --    saved_recipes.recipe_id is text and may hold ids that are no uuid:
  --    compare as text, never cast it.
  select coalesce(pg_catalog.array_agg(r.id), '{}')
  into v_recipe_ids
  from public.recipes r
  where r.author_id = p_user_id;

  delete from public.saved_recipes s
  where pg_catalog.lower(s.recipe_id) = any (v_recipe_ids::text[]);

  delete from public.favorite_recipes f
  where f.recipe_id = any (v_recipe_ids);

  delete from public.recipes r
  where r.id = any (v_recipe_ids);
  get diagnostics v_recipes_deleted = row_count;

  -- 8. System and featured collections stay for everyone, without their
  --    creator; the person's own ones go (created_by has NO ACTION).
  update public.recipe_collections c
  set created_by = null
  where c.created_by = p_user_id
    and (coalesce(c.is_system, false) or coalesce(c.is_featured, false));

  delete from public.recipe_collections c
  where c.created_by = p_user_id;

  -- 9. Notifications the person sent carry their name and photo. List
  --    notifications to others about the person name them in title/body
  --    (related_user_id would only become null in step 10).
  delete from public.user_notifications n
  where n.from_user_id = p_user_id;

  delete from public.notifications n
  where n.related_user_id = p_user_id;

  -- 10. The profile; cascades the rest of public. public.users.id has no FK
  --     to auth.users, so it needs its own step.
  delete from public.users u
  where u.id = p_user_id;

  -- 11. Last, the sign-in itself (cascades every FK to auth.users).
  delete from auth.users u
  where u.id = p_user_id;

  return pg_catalog.jsonb_build_object(
    'storage', v_storage,
    'lists_deleted', v_lists_deleted,
    'lists_handed_over', pg_catalog.cardinality(v_handed_lists),
    'lists_left', v_lists_left,
    'recipes_deleted', v_recipes_deleted,
    'trips_deleted', v_trips_deleted
  );
end;
$$;

comment on function public.delete_account(uuid) is
  'F9: deletes one person''s account (lists, trips, recipes, profile, auth user) in one transaction and returns the storage files to remove. Only for the delete-account edge function (service_role).';

revoke execute on function public.delete_account(uuid) from public, anon, authenticated;
grant execute on function public.delete_account(uuid) to service_role;
