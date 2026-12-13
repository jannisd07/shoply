-- G8 (Server-Rechte für Listen und Profile), stage 2 of 2: closes the open
-- rules. Spec: docs/superpowers/specs/2026-12-13-server-rechte.md.
--
-- Apply only AFTER
--   1. 20261213000000_g8_server_rights.sql (stage 1) is applied (checked
--      below: this file stops with an error otherwise), and
--   2. the app build with G8 is the only one in use (TestFlight testers
--      updated, App Store phased release done), and the Edge Function
--      send-push-notification with the user_ids contract is deployed.
-- Older builds join with a direct insert into list_members, read member
-- names through users(*) and read other people's push tokens; with this
-- file applied they can no longer join a list, show no member names and
-- send no pushes. The G8 build keeps working before and after.
--
-- After this file:
--   - shopping_lists: only the owner and members read a list (the rule that
--     let every account read every shared list with its code is gone).
--   - list_members: joining only through join_list_with_code; the only
--     direct insert left is the owner's own row in their own list
--     (createList). Nobody adds other people.
--   - users: everybody reads only their own row; names and pictures of
--     others come from get_public_profiles.
--
-- NOT applied automatically: the owner pastes it into the SQL editor at
-- step (d), see docs/finish/OWNER.md §1. Do NOT apply it with
-- `supabase db push` before that step: push takes every pending file, so it
-- would close the rules together with stage 1 and cut off old builds at once.
-- One transaction: it applies completely or not at all. At the end it checks
-- that no other permissive rule still opens these tables (see "check") and
-- rolls back if one does.
-- Way back: supabase/rollback/20261213000100_g8_close_open_reads_down.sql.
-- Idempotent: safe to run more than once.
-- Test: supabase/tests/server_rights_test.ts.

begin;

do $$
begin
  if pg_catalog.to_regprocedure('public.join_list_with_code(text)') is null
     or pg_catalog.to_regprocedure('public.get_public_profiles(uuid[])') is null
     or pg_catalog.to_regclass('public.recipe_rating_pushes') is null
     or not exists (
       select 1 from pg_catalog.pg_trigger t
       where t.tgname = 'g8_guard_member_insert'
         and t.tgrelid = pg_catalog.to_regclass('public.list_members'))
     or not exists (
       select 1 from pg_catalog.pg_trigger t
       where t.tgname = 'g8_guard_list_owner'
         and t.tgrelid = pg_catalog.to_regclass('public.shopping_lists')) then
    raise exception 'G8 stage 1 is missing: apply 20261213000000_g8_server_rights.sql first, then this file'
      using errcode = 'P0001';
  end if;
end
$$;

-- ------------------------------------------------------------------ shopping_lists
-- "Users can view lists they are members of" (owner or member) stays.

drop policy if exists "Anyone can find shared lists by share code" on public.shopping_lists;

-- ------------------------------------------------------------------ list_members

drop policy if exists "Anyone can join shared lists" on public.list_members;
drop policy if exists "Users can join lists" on public.list_members;
drop policy if exists "Owners can add members" on public.list_members;

drop policy if exists "Owners add their own row" on public.list_members;
create policy "Owners add their own row"
  on public.list_members
  for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1
      from public.shopping_lists sl
      where sl.id = list_members.list_id
        and sl.owner_id = (select auth.uid())
    )
  );

-- ------------------------------------------------------------------ users
-- "Users can view own data" stays.

drop policy if exists "Allow authenticated users to read fcm_tokens" on public.users;
drop policy if exists "Allow reading fcm_tokens for notifications" on public.users;

-- ------------------------------------------------------------------ check
-- Policies are OR-ed: one more permissive rule anywhere would undo this file.
-- So before committing, make sure none is left that still opens
--   list_members for inserts (other than the owner's own row),
--   users for reading other rows (a rule reading only auth.uid() = id is fine),
--   shopping_lists for reading (other than owner or member).
-- Restrictive policies only narrow access and are ignored. If something is
-- found, the whole file is rolled back and the names are in the error.
do $$
declare
  v_left text;
begin
  select pg_catalog.string_agg(
           pg_catalog.format('%s "%s" (%s)', p.tablename, p.policyname, p.cmd),
           ', ' order by p.tablename, p.policyname)
  into v_left
  from pg_catalog.pg_policies p
  where p.schemaname = 'public'
    and p.permissive = 'PERMISSIVE'
    and (
      (p.tablename = 'list_members'
       and p.cmd in ('INSERT', 'ALL')
       and p.policyname <> 'Owners add their own row')
      or (p.tablename = 'users'
          and p.cmd in ('SELECT', 'ALL')
          and coalesce(p.qual, '') not in (
            '(auth.uid() = id)',
            '(id = auth.uid())',
            '(( SELECT auth.uid() AS uid) = id)',
            '(id = ( SELECT auth.uid() AS uid))'))
      or (p.tablename = 'shopping_lists'
          and p.cmd in ('SELECT', 'ALL')
          and p.policyname <> 'Users can view lists they are members of')
    );

  if v_left is not null then
    raise exception 'G8 stage 2 not applied: these rules would still open access: %. Remove or narrow them, then run this file again.', v_left
      using errcode = 'P0001';
  end if;
end
$$;

commit;
