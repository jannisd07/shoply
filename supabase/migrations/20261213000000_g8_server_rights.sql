-- G8 (Server-Rechte für Listen und Profile), stage 1 of 2: new server paths
-- and guards. Spec: docs/superpowers/specs/2026-12-13-server-rechte.md.
--
-- Today every signed-in account can read every shared list with its code,
-- add itself to any list (also as 'owner' and with any joined_at, which
-- decides who inherits a list in delete_account), take over a list it is a
-- member of by changing owner_id, and read e-mail, allergies, age and push
-- token of every account. This file adds:
--
--   public.join_list_with_code(p_code text) -> jsonb
--     Joins the list with this share code as 'member' (joined_at = now()).
--     {"list": <shopping_lists row>, "joined": true|false}, or null when no
--     shared list has the code. At most 20 failed codes per person and hour
--     (table list_join_attempts), then 'too_many_attempts' (P0001).
--   public.get_public_profiles(p_ids uuid[]) -> table (id, display_name, avatar_url)
--     Other people's names and pictures, nothing else, at most 200 ids per
--     call. A display_name that is an e-mail address (contains '@') only
--     goes to the person and to people who share a list with them.
--   Guard triggers on direct writes by the roles authenticated and anon:
--     shopping_lists.owner_id changes only by the current owner and only to
--     a member of the list; list_members inserts are only ever one's own
--     row, get joined_at = now(), and are either 'owner' in one's own list
--     or 'member' in a shared list (is_shared).
--     Server code (service_role, security definer functions such as
--     delete_account, the SQL editor) is not affected, so the trigger
--     functions are deliberately NOT security definer.
--   public.recipe_rating_pushes (recipe_id, rater_id) -> sent_at
--     "Rating push already sent" marker for the Edge Function
--     send-push-notification (one push per recipe and rater). Only
--     service_role reads and writes it.
--
-- Apply any time: it takes nothing away that an app build uses (old builds
-- join with a direct insert of their own row as 'member' into a list found
-- by its share code, which is always shared; create lists with their own
-- 'owner' row; and read users directly; all of that still works). The open
-- reads go in stage 2, 20261213000100_g8_close_open_reads.sql.
-- The whole file runs in one transaction: it applies completely or not at all.
-- Order for the owner (spec, decision 8): (a) deploy the Edge Function
-- send-push-notification, (b) this file, (c) the build with G8 on every
-- device, (d) stage 2.
--
-- NOT applied automatically: the owner pastes it into the SQL editor, see
-- docs/finish/OWNER.md §1. Not with `supabase db push`: that would also
-- apply stage 2 right away (it takes every pending file).
-- Idempotent: safe to run more than once.
-- Test: supabase/tests/server_rights_test.ts (PGlite against a stand-in of the
-- production schema, supabase/tests/fixtures/server_rights_schema.sql).

begin;

-- ------------------------------------------------------------------ attempts
-- Failed join codes, written only by join_list_with_code. RLS on without
-- policies and no grants: nobody but the function reads or writes it.

create table if not exists public.list_join_attempts (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  attempted_at timestamptz not null default now()
);

create index if not exists list_join_attempts_user_time_idx
  on public.list_join_attempts (user_id, attempted_at);

alter table public.list_join_attempts enable row level security;

revoke all on table public.list_join_attempts from public, anon, authenticated;

comment on table public.list_join_attempts is
  'G8: failed share codes per person, for the rate limit in join_list_with_code. No policies on purpose.';

-- ------------------------------------------------------------------ join
create or replace function public.join_list_with_code(p_code text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_code text;
  v_list public.shopping_lists%rowtype;
  v_inserted integer;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  -- Same rule as the app (lib/core/utils/share_code.dart): drop spaces
  -- (also no-break and zero-width ones) and dashes of every kind, upper
  -- case, then exactly 6 of A-Z/0-9. Anything else cannot be a code, so it
  -- is no guess and is not counted. Input over 64 characters is no code
  -- either and never reaches the regex.
  if p_code is null or pg_catalog.length(p_code) > 64 then
    return null;
  end if;

  v_code := pg_catalog.upper(pg_catalog.regexp_replace(
    p_code,
    -- E'' keeps the backslashes whatever standard_conforming_strings says;
    -- the \uXXXX are regex escapes, so no invisible characters sit in here.
    E'[\\s\\u00a0\\u1680\\u2000-\\u200d\\u2010-\\u2015\\u2028\\u2029\\u202f\\u205f\\u2060\\u2212\\u3000\\ufeff-]',
    '',
    'g'));

  if v_code !~ '^[A-Z0-9]{6}$' then
    return null;
  end if;

  -- One call per person at a time, so parallel requests cannot all pass the
  -- limit before any of them has written its attempt.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('g8_join:' || v_uid::text));

  delete from public.list_join_attempts a
  where a.user_id = v_uid
    and a.attempted_at < pg_catalog.now() - interval '1 day';

  if (select pg_catalog.count(*)
      from public.list_join_attempts a
      where a.user_id = v_uid
        and a.attempted_at > pg_catalog.now() - interval '1 hour') >= 20 then
    raise exception 'too_many_attempts' using errcode = 'P0001';
  end if;

  select l.*
  into v_list
  from public.shopping_lists l
  where l.share_code = v_code
    and l.is_shared is true;

  if not found then
    insert into public.list_join_attempts (user_id) values (v_uid);
    return null;
  end if;

  -- The owner opened their own code: nothing to join.
  if v_list.owner_id = v_uid then
    return pg_catalog.jsonb_build_object('list', pg_catalog.to_jsonb(v_list), 'joined', false);
  end if;

  insert into public.list_members (list_id, user_id, role, joined_at)
  values (v_list.id, v_uid, 'member', pg_catalog.now())
  on conflict (list_id, user_id) do nothing;
  get diagnostics v_inserted = row_count;

  return pg_catalog.jsonb_build_object('list', pg_catalog.to_jsonb(v_list), 'joined', v_inserted > 0);
end;
$$;

comment on function public.join_list_with_code(text) is
  'G8: joins the shared list with this code as member; {"list", "joined"} or null. 20 failed codes per person and hour.';

revoke all on function public.join_list_with_code(text) from public, anon;
grant execute on function public.join_list_with_code(text) to authenticated, service_role;

-- ------------------------------------------------------------------ profiles
create or replace function public.get_public_profiles(p_ids uuid[])
returns table (id uuid, display_name text, avatar_url text)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  if p_ids is null then
    return;
  end if;

  if pg_catalog.cardinality(p_ids) > 200 then
    raise exception 'too_many_ids' using errcode = '22023';
  end if;

  return query
  with my_lists as (
    select s.id as list_id
    from public.shopping_lists s
    where s.owner_id = v_uid
    union
    select m.list_id
    from public.list_members m
    where m.user_id = v_uid
  ),
  partners as (
    select s.owner_id as user_id
    from public.shopping_lists s
    join my_lists ml on ml.list_id = s.id
    union
    select m.user_id
    from public.list_members m
    join my_lists ml on ml.list_id = m.list_id
  )
  select
    u.id::uuid,
    (case
       when u.display_name is null or pg_catalog.strpos(u.display_name, '@') = 0 then u.display_name
       when u.id = v_uid then u.display_name
       when exists (select 1 from partners p where p.user_id = u.id) then u.display_name
       else null
     end)::text,
    u.avatar_url::text
  from public.users u
  where u.id = any (p_ids);
end;
$$;

comment on function public.get_public_profiles(uuid[]) is
  'G8: id, display_name, avatar_url of the given people (max 200). E-mail addresses as names only for the person and people sharing a list.';

revoke all on function public.get_public_profiles(uuid[]) from public, anon;
grant execute on function public.get_public_profiles(uuid[]) to authenticated, service_role;

-- ------------------------------------------------------------------ owner guard
-- A policy cannot compare old and new values, so this is a trigger. It only
-- judges direct writes by app roles: inside a security definer function
-- current_user is the function's owner, and service_role is its own role.
-- It does not touch list_members.role on a hand-over: the old owner keeps
-- their 'owner' row and the new one keeps 'member' (no app path hands a list
-- over today; delete_account sets the heir's role itself).
create or replace function public.g8_guard_list_owner()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.owner_id is distinct from old.owner_id
     and current_user in ('authenticated', 'anon') then
    if auth.uid() is null
       or old.owner_id is distinct from auth.uid()
       or new.owner_id is null
       or not public.is_list_member(new.id, new.owner_id) then
      raise exception 'only_owner_can_transfer' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

comment on function public.g8_guard_list_owner() is
  'G8: owner_id changes by app roles only by the current owner and only to a list member. Does not change list_members.role.';

revoke all on function public.g8_guard_list_owner() from public, anon, authenticated;

drop trigger if exists g8_guard_list_owner on public.shopping_lists;
create trigger g8_guard_list_owner
  before update of owner_id on public.shopping_lists
  for each row
  execute function public.g8_guard_list_owner();

-- ------------------------------------------------------------------ member guard
-- The only direct inserts an app build makes are its own rows: createList
-- (the 'owner' row of the new list) and the old join by code ('member' in a
-- list found by its share code, which is always shared). Nobody adds other
-- people. joined_at decides who inherits a list (delete_account), so the
-- server sets it. The list checks read with the caller's rights: a list the
-- caller cannot see counts as neither owned nor shared.
create or replace function public.g8_guard_member_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if current_user in ('authenticated', 'anon') then
    new.joined_at := pg_catalog.now();
    new.role := coalesce(new.role, 'member');

    if v_uid is null or new.user_id is distinct from v_uid then
      raise exception 'role_not_allowed' using errcode = '42501';
    end if;

    if new.role = 'owner' then
      if not exists (
        select 1
        from public.shopping_lists s
        where s.id = new.list_id
          and s.owner_id = v_uid
      ) then
        raise exception 'role_not_allowed' using errcode = '42501';
      end if;
    elsif new.role = 'member' then
      if not exists (
        select 1
        from public.shopping_lists s
        where s.id = new.list_id
          and s.is_shared is true
      ) then
        raise exception 'list_not_shared' using errcode = '42501';
      end if;
    else
      raise exception 'role_not_allowed' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

comment on function public.g8_guard_member_insert() is
  'G8: list_members inserts by app roles: only one''s own row, joined_at = now(), owner in one''s own list or member in a shared list.';

revoke all on function public.g8_guard_member_insert() from public, anon, authenticated;

drop trigger if exists g8_guard_member_insert on public.list_members;
create trigger g8_guard_member_insert
  before insert on public.list_members
  for each row
  execute function public.g8_guard_member_insert();

-- ------------------------------------------------------------------ rating pushes
-- One "new rating" push per recipe and rater. The Edge Function
-- send-push-notification inserts the pair with the service key BEFORE it
-- sends; a unique violation (23505) means it was already sent. RLS on
-- without policies and no grants for app roles: only service_role.

create table if not exists public.recipe_rating_pushes (
  recipe_id uuid not null references public.recipes (id) on delete cascade,
  rater_id uuid not null references public.users (id) on delete cascade,
  sent_at timestamptz not null default now(),
  primary key (recipe_id, rater_id)
);

alter table public.recipe_rating_pushes enable row level security;

revoke all on table public.recipe_rating_pushes from public, anon, authenticated;
grant select, insert on table public.recipe_rating_pushes to service_role;

comment on table public.recipe_rating_pushes is
  'G8: rating push already sent (one per recipe and rater), written by send-push-notification with the service role. No policies on purpose.';

commit;
