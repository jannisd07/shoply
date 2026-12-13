-- G8 stage 2, way back: undoes 20261213000100_g8_close_open_reads.sql.
--
-- ONLY for going back after step (d) (stage 2 applied), e.g. when devices
-- with an old build turn up that can no longer join lists, show member names
-- or send pushes. Run it by hand in the SQL editor. It lives outside
-- supabase/migrations/ on purpose, so `supabase db push` never picks it up.
--
-- It recreates the six rules stage 2 dropped, word for word as in
-- production (docs/finish/pg_policies-2026-11.md; same as the test stand-in
-- supabase/tests/fixtures/server_rights_schema.sql), and drops
-- "Owners add their own row". That reopens the holes stage 2 closed: every
-- signed-in account again reads every shared list with its code and the
-- e-mail, allergies, age and push token of every account. Stage 1 stays as
-- it is (RPCs, attempts table, rating push marker, and the guards: nobody
-- takes a list over, adds other people, adds an 'owner' row to someone
-- else's list or picks their own joined_at).
--
-- One transaction. Idempotent: safe to run more than once. Running stage 2
-- again afterwards closes everything again.
-- Test: supabase/tests/server_rights_test.ts.

begin;

-- ------------------------------------------------------------------ shopping_lists

drop policy if exists "Anyone can find shared lists by share code" on public.shopping_lists;
create policy "Anyone can find shared lists by share code" on public.shopping_lists
  for select to authenticated
  using ((is_shared = true) AND (share_code IS NOT NULL));

-- ------------------------------------------------------------------ list_members

drop policy if exists "Owners add their own row" on public.list_members;

drop policy if exists "Anyone can join shared lists" on public.list_members;
create policy "Anyone can join shared lists" on public.list_members
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "Owners can add members" on public.list_members;
create policy "Owners can add members" on public.list_members
  for insert to public
  with check ((list_id IN (SELECT shopping_lists.id FROM public.shopping_lists WHERE (shopping_lists.owner_id = auth.uid()))) OR (user_id = auth.uid()));

drop policy if exists "Users can join lists" on public.list_members;
create policy "Users can join lists" on public.list_members
  for insert to public
  with check (user_id = auth.uid());

-- ------------------------------------------------------------------ users

drop policy if exists "Allow authenticated users to read fcm_tokens" on public.users;
create policy "Allow authenticated users to read fcm_tokens" on public.users
  for select to authenticated
  using (true);

drop policy if exists "Allow reading fcm_tokens for notifications" on public.users;
create policy "Allow reading fcm_tokens for notifications" on public.users
  for select to authenticated
  using (true);

commit;
