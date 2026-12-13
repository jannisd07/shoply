-- Stand-in of the production schema for supabase/tests/server_rights_test.ts
-- (PGlite only, never run against Supabase).
--
-- Rebuilds the four tables G8 guards (users, shopping_lists, list_members,
-- shopping_items) as read from production on 13.12.2026, with their RLS
-- policies word for word (docs/finish/pg_policies-2026-11.md), the
-- security definer helper is_list_member and Supabase's default grants. The
-- open rules are the point: the test first shows the holes here, then that
-- the G8 migrations close them. Columns are cut to what the policies and
-- the migrations use; constraints and defaults that decide whether a write
-- goes through are kept.

-- Roles -----------------------------------------------------------------------

do $$
begin
  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit bypassrls;
  end if;
end
$$;

grant usage on schema public to anon, authenticated, service_role;

-- Supabase's defaults: every role may use every new table, sequence and
-- function in public. The migrations have to take rights away themselves.
alter default privileges in schema public
  grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public
  grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public
  grant execute on functions to anon, authenticated, service_role;

-- auth ------------------------------------------------------------------------

create schema if not exists auth;
grant usage on schema auth to anon, authenticated, service_role;

create table auth.users (
  id uuid primary key,
  email text
);

-- Like Supabase's: the JWT subject of the request, null without one.
create function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

-- public: helpers -------------------------------------------------------------

-- Legacy trigger function without its own search_path, as in production.
create function public.update_updated_at_column()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- public: tables --------------------------------------------------------------

create table public.users (
  id uuid primary key default gen_random_uuid(), -- uuid_generate_v4() in production; no FK to auth.users
  email text not null unique,
  display_name text,
  avatar_url text,
  fcm_token text,
  allergies text[] default '{}',
  age integer,
  updated_at timestamp default now()
);

create table public.shopping_lists (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_id uuid references public.users (id) on delete cascade,
  share_code text unique,
  share_link text unique,
  is_shared boolean default false,
  created_at timestamp default now(),
  updated_at timestamp default now()
);

create trigger update_shopping_lists_updated_at
  before update on public.shopping_lists
  for each row execute function update_updated_at_column();

create table public.list_members (
  id uuid primary key default gen_random_uuid(),
  list_id uuid references public.shopping_lists (id) on delete cascade,
  user_id uuid references public.users (id) on delete cascade,
  role text default 'member',
  joined_at timestamp default now(),
  unique (list_id, user_id)
);

create table public.shopping_items (
  id uuid primary key default gen_random_uuid(),
  list_id uuid references public.shopping_lists (id) on delete cascade,
  name text not null,
  added_by uuid references public.users (id)
);

-- Only as the FK target of recipe_rating_pushes (stage 1). author_id has no
-- FK in production.
create table public.recipes (
  id uuid primary key default gen_random_uuid(),
  name text,
  author_id uuid,
  language varchar
);

-- Created before the default privileges could reach them in a real project;
-- Supabase grants them all the same.
grant all on all tables in schema public to anon, authenticated, service_role;

-- As in production: security definer, search_path public, EXECUTE for
-- everyone (anon included, Advisor 0028, left as it is by G8).
create function public.is_list_member(list_uuid uuid, user_uuid uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  RETURN EXISTS (SELECT 1 FROM list_members WHERE list_id = list_uuid AND user_id = user_uuid);
end;
$$;

-- RLS: on, not forced ---------------------------------------------------------

alter table public.users enable row level security;
alter table public.shopping_lists enable row level security;
alter table public.list_members enable row level security;
alter table public.shopping_items enable row level security;

-- Policies as in production (13.12.2026) --------------------------------------

create policy "Owners can remove members" on public.list_members
  for delete to public
  using ((user_id = auth.uid()) OR (list_id IN (SELECT shopping_lists.id FROM shopping_lists WHERE (shopping_lists.owner_id = auth.uid()))));

create policy "Users can remove themselves" on public.list_members
  for delete to public
  using (user_id = auth.uid());

create policy "Anyone can join shared lists" on public.list_members
  for insert to authenticated
  with check (user_id = auth.uid());

create policy "Owners can add members" on public.list_members
  for insert to public
  with check ((list_id IN (SELECT shopping_lists.id FROM shopping_lists WHERE (shopping_lists.owner_id = auth.uid()))) OR (user_id = auth.uid()));

create policy "Users can join lists" on public.list_members
  for insert to public
  with check (user_id = auth.uid());

create policy "Users can view list memberships" on public.list_members
  for select to public
  using ((user_id = auth.uid()) OR is_list_member(list_id, auth.uid()));

create policy "Members can view items" on public.shopping_items
  for select to public
  using (list_id IN (SELECT shopping_lists.id FROM shopping_lists WHERE ((shopping_lists.owner_id = auth.uid()) OR is_list_member(shopping_lists.id, auth.uid()))));

create policy "Members can add items" on public.shopping_items
  for insert to public
  with check (list_id IN (SELECT shopping_lists.id FROM shopping_lists WHERE ((shopping_lists.owner_id = auth.uid()) OR is_list_member(shopping_lists.id, auth.uid()))));

create policy "Members can update items" on public.shopping_items
  for update to public
  using (list_id IN (SELECT shopping_lists.id FROM shopping_lists WHERE ((shopping_lists.owner_id = auth.uid()) OR is_list_member(shopping_lists.id, auth.uid()))));

create policy "Members can delete items" on public.shopping_items
  for delete to public
  using (list_id IN (SELECT shopping_lists.id FROM shopping_lists WHERE ((shopping_lists.owner_id = auth.uid()) OR is_list_member(shopping_lists.id, auth.uid()))));

create policy "Owners can delete lists" on public.shopping_lists
  for delete to public
  using (owner_id = auth.uid());

create policy "Users can create lists" on public.shopping_lists
  for insert to public
  with check (auth.uid() = owner_id);

create policy "Anyone can find shared lists by share code" on public.shopping_lists
  for select to authenticated
  using ((is_shared = true) AND (share_code IS NOT NULL));

create policy "Users can view lists they are members of" on public.shopping_lists
  for select to public
  using ((owner_id = auth.uid()) OR (EXISTS (SELECT 1 FROM list_members WHERE ((list_members.list_id = shopping_lists.id) AND (list_members.user_id = auth.uid())))));

create policy "Users can update lists they are members of" on public.shopping_lists
  for update to public
  using ((owner_id = auth.uid()) OR (EXISTS (SELECT 1 FROM list_members WHERE ((list_members.list_id = shopping_lists.id) AND (list_members.user_id = auth.uid())))));

create policy "Users can insert own data" on public.users
  for insert to public
  with check (auth.uid() = id);

create policy "Allow authenticated users to read fcm_tokens" on public.users
  for select to authenticated
  using (true);

create policy "Allow reading fcm_tokens for notifications" on public.users
  for select to authenticated
  using (true);

create policy "Users can view own data" on public.users
  for select to public
  using (auth.uid() = id);

create policy "Users can update own data" on public.users
  for update to public
  using (auth.uid() = id);
