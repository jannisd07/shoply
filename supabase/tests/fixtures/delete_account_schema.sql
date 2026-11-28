-- Stand-in of the production schema for supabase/tests/delete_account_test.ts
-- (PGlite only, never run against Supabase).
--
-- Mirrors the read-only schema notes of 28.11.2026
-- (.superpowers/sdd/f9-plan/schema-notes.md) for every table, column and
-- foreign key that public.delete_account touches or that its cascades reach.
-- Columns are reduced to what the test needs; NOT NULL, defaults and delete
-- rules are kept, because they decide whether a delete goes through. The NO
-- ACTION foreign keys are the traps the function has to clear first:
-- shopping_items.added_by, shopping_history.list_id, recipe_collections.created_by.
--
-- Left out on purpose: tables whose only links are CASCADE or SET NULL to
-- auth.users/public.users/shopping_lists and that nothing references
-- (post_likes, user_stats, meal_plan_entries, ...). They cannot block a
-- delete; a few representatives (user_preferences, water_log, meal_plans)
-- stand in for them.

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

-- Supabase grants EXECUTE on every new function in public to these roles by
-- default; the test proves the migration's revoke wins over that.
alter default privileges in schema public
  grant execute on functions to anon, authenticated, service_role;

-- auth ------------------------------------------------------------------------

create schema if not exists auth;

create table auth.users (
  id uuid primary key,
  email text
);

create table auth.identities (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  provider text not null,
  provider_id text not null,
  identity_data jsonb not null default '{}'::jsonb
);

create table auth.sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade
);

-- Like Supabase's: the JWT subject of the request, null for the service role.
create function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

-- storage ---------------------------------------------------------------------

create schema if not exists storage;

create table storage.buckets (
  id text primary key,
  name text not null,
  public boolean default false
);

create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets (id),
  name text,
  owner uuid,
  owner_id text,
  created_at timestamptz default now(),
  unique (bucket_id, name)
);

-- Stands in for storage.protect_delete: any direct DELETE fails unless the
-- Storage API flag is set. Statement level, so even a DELETE that matches no
-- row fails; the function must never issue one.
create function storage.protect_delete()
returns trigger
language plpgsql
as $$
begin
  if coalesce(current_setting('storage.allow_delete_query', true), '') <> 'true' then
    raise exception 'Direct deletion from storage tables is not allowed. Use the Storage API instead.'
      using errcode = '42501';
  end if;
  return null;
end;
$$;

create trigger protect_objects_delete
  before delete on storage.objects
  for each statement
  execute function storage.protect_delete();

-- public: profile -------------------------------------------------------------

-- Legacy trigger function without its own search_path, as in production: it
-- also has to work while delete_account runs with search_path = ''.
create function public.update_updated_at_column()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create table public.users (
  id uuid primary key, -- no FK to auth.users, like production
  email text not null,
  display_name text,
  avatar_url text,
  auth_provider text,
  fcm_token text,
  updated_at timestamptz default now()
);

create trigger update_users_updated_at
  before update on public.users
  for each row execute function public.update_updated_at_column();

-- public: lists ---------------------------------------------------------------

create table public.shopping_lists (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_id uuid references public.users (id) on delete cascade,
  share_code text,
  is_shared boolean default false,
  background_type text,
  background_value text,
  background_image_url text,
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  last_accessed_at timestamptz
);

create trigger update_shopping_lists_updated_at
  before update on public.shopping_lists
  for each row execute function public.update_updated_at_column();

create table public.list_members (
  id uuid primary key default gen_random_uuid(),
  list_id uuid references public.shopping_lists (id) on delete cascade,
  user_id uuid references public.users (id) on delete cascade,
  role text default 'member',
  joined_at timestamp default now()
);

create table public.shopping_items (
  id uuid primary key default gen_random_uuid(),
  list_id uuid references public.shopping_lists (id) on delete cascade,
  name text not null,
  added_by uuid references public.users (id), -- NO ACTION
  is_checked boolean default false,
  updated_at timestamptz default now()
);

create trigger update_shopping_items_updated_at
  before update on public.shopping_items
  for each row execute function public.update_updated_at_column();

-- As in 20261108000300_b_list_store.sql: the stamp trigger also fires on the
-- SET NULL cascade of updated_by.
create table public.list_store_assignments_b (
  list_id uuid primary key references public.shopping_lists (id) on delete cascade,
  chain_id text not null check (chain_id ~ '^[a-z0-9-]{1,64}$'),
  source text not null check (source in ('user', 'name', 'learned', 'location')),
  updated_by uuid references auth.users (id) on delete set null default auth.uid(),
  updated_at timestamptz not null default now()
);

create function public.list_store_assignments_b_stamp()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and old.source = 'user' and new.source <> 'user' then
    raise exception 'A market picked by a person is not replaced by a detected one'
      using errcode = 'check_violation';
  end if;
  new.updated_by := auth.uid();
  new.updated_at := now();
  return new;
end;
$$;

create trigger list_store_assignments_b_stamp
  before insert or update on public.list_store_assignments_b
  for each row
  execute function public.list_store_assignments_b_stamp();

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users (id) on delete cascade,
  title text not null,
  body text,
  type text not null,
  related_list_id uuid references public.shopping_lists (id) on delete cascade,
  related_user_id uuid references public.users (id) on delete set null,
  is_read boolean default false,
  created_at timestamptz default now()
);

create table public.meal_plans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users (id) on delete cascade,
  target_list_id uuid references public.shopping_lists (id) on delete set null
);

-- public: trips ---------------------------------------------------------------

create table public.shopping_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null, -- no FK
  list_name text not null,
  total_items integer not null,
  completed_at timestamptz default now(),
  list_id uuid references public.shopping_lists (id), -- NO ACTION
  completed_by_name text,
  total_cost numeric,
  paid_by_user_id uuid references public.users (id) on delete set null,
  paid_by_name text
);

create table public.shopping_history_items (
  id uuid primary key default gen_random_uuid(),
  history_id uuid not null references public.shopping_history (id) on delete cascade,
  name text not null
);

create table public.expense_splits (
  id uuid primary key default gen_random_uuid(),
  history_id uuid not null references public.shopping_history (id) on delete cascade,
  user_id uuid references public.users (id) on delete set null,
  participant_name text not null,
  amount numeric not null,
  is_paid boolean not null default false,
  paid_at timestamptz,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- public: recipes -------------------------------------------------------------

create table public.recipes (
  id uuid primary key default gen_random_uuid(),
  name text,
  description text,
  image_url text,
  author_id uuid not null, -- no FK
  author_name text not null,
  author_avatar_url text
);

create table public.saved_recipes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  recipe_id text not null, -- TEXT, no FK
  created_at timestamptz default now()
);

create table public.favorite_recipes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users (id) on delete cascade,
  recipe_id uuid, -- no FK
  created_at timestamptz default now()
);

create table public.recipe_ratings (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid references public.recipes (id) on delete cascade,
  user_id uuid references auth.users (id) on delete cascade,
  rating integer
);

create table public.recipe_comments (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid references public.recipes (id) on delete cascade,
  user_id uuid references auth.users (id) on delete cascade,
  body text
);

create table public.recipe_collections (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  is_featured boolean default false,
  is_system boolean default false,
  created_by uuid references auth.users (id) -- NO ACTION
);

create table public.recipe_collection_items (
  id uuid primary key default gen_random_uuid(),
  collection_id uuid references public.recipe_collections (id) on delete cascade,
  recipe_id uuid references public.recipes (id) on delete cascade
);

create table public.recipe_of_the_day (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid references public.recipes (id) on delete cascade,
  day date
);

create table public.recipe_variations (
  id uuid primary key default gen_random_uuid(),
  original_recipe_id uuid references public.recipes (id) on delete cascade,
  user_id uuid references auth.users (id) on delete cascade
);

create table public.recipe_variation_votes (
  id uuid primary key default gen_random_uuid(),
  variation_id uuid references public.recipe_variations (id) on delete cascade,
  user_id uuid references auth.users (id) on delete cascade
);

create table public.food_log_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users (id) on delete cascade,
  source_recipe_id uuid references public.recipes (id) on delete set null,
  name text
);

-- public: community -----------------------------------------------------------

create table public.community_posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid references auth.users (id) on delete cascade,
  body text
);

create table public.post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid references public.community_posts (id) on delete cascade,
  user_id uuid references auth.users (id) on delete cascade,
  parent_id uuid references public.post_comments (id) on delete cascade,
  body text
);

create table public.user_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  type text not null,
  from_user_id uuid references auth.users (id) on delete set null,
  from_user_name text,
  from_user_avatar text,
  post_id uuid references public.community_posts (id) on delete cascade,
  comment_id uuid references public.post_comments (id) on delete cascade,
  message text not null,
  created_at timestamptz default now()
);

-- public: representatives of the plain cascades -------------------------------

create table public.user_preferences (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete cascade,
  theme_mode text
);

create table public.water_log (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users (id) on delete cascade,
  ml integer
);
