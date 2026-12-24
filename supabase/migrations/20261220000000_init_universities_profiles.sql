-- S1-10: first migration. Universities (tenants) and user profiles.
--
-- Multi-tenant design (S1-04): one shared schema; every tenant table has
-- university_id. Clients (the Flutter app) only read their own data through
-- RLS. All writes go through the FastAPI backend with the service role.
-- The backend reads role and university from this table, never from the
-- client (FR-012).

-- ---------------------------------------------------------------------------
-- Shared helper: keep updated_at current on every UPDATE.
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- universities: one row per tenant (FR-002, FR-003).
-- ---------------------------------------------------------------------------
create table public.universities (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  -- Short code typed on the login screen, e.g. 'DSU'.
  code        text not null,
  -- Institutional email domain, e.g. 'dsu.edu.pk'. Used to find the
  -- university when the code is left empty.
  domain      text not null,
  status      text not null default 'active',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),

  constraint universities_name_key   unique (name),
  constraint universities_code_key   unique (code),
  constraint universities_domain_key unique (domain),
  constraint universities_name_not_blank check (btrim(name) <> ''),
  constraint universities_code_format
    check (code ~ '^[A-Z0-9]{2,10}$'),
  constraint universities_domain_format
    check (domain = lower(domain) and domain ~ '^[a-z0-9-]+(\.[a-z0-9-]+)+$'),
  constraint universities_status_check
    check (status in ('active', 'inactive'))
);

comment on table public.universities is
  'Tenants. One row per university. Written only by the backend (service role).';

create trigger universities_set_updated_at
  before update on public.universities
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- profiles: one row per user account (FR-044, FR-012).
-- ---------------------------------------------------------------------------
create table public.profiles (
  -- Same id as the Supabase Auth user.
  id                    uuid primary key
                          references auth.users (id) on delete cascade,
  university_id         uuid not null
                          references public.universities (id) on delete restrict,
  email                 text not null,
  full_name             text not null,
  phone                 text,
  -- The single role of the account (FR-044, BR-01). Must match the app's
  -- UserRole.fromApi and the API's Role enum.
  role                  text not null,
  status                text not null default 'active',
  -- New accounts get a temporary password and must change it (FR-006).
  must_change_password  boolean not null default true,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),

  constraint profiles_email_key unique (email),
  constraint profiles_email_lower check (email = lower(email)),
  constraint profiles_full_name_not_blank check (btrim(full_name) <> ''),
  constraint profiles_role_check
    check (role in ('student', 'teacher', 'university_admin')),
  constraint profiles_status_check
    check (status in ('active', 'inactive')),
  -- Target for composite foreign keys (user_id, university_id) in later
  -- tables, so a row can never point at a user of another university.
  constraint profiles_id_university_key unique (id, university_id)
);

comment on table public.profiles is
  'One row per user. Role and university are read by the backend (FR-012). '
  'Written only by the backend (service role).';

create index profiles_university_id_idx on public.profiles (university_id);
create index profiles_university_role_idx on public.profiles (university_id, role);

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Helpers for RLS policies. SECURITY DEFINER so a policy on profiles can
-- read profiles without recursing into its own policy.
-- ---------------------------------------------------------------------------
create or replace function public.auth_university_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.university_id
  from public.profiles p
  where p.id = auth.uid() and p.status = 'active';
$$;

create or replace function public.auth_user_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select p.role
  from public.profiles p
  where p.id = auth.uid() and p.status = 'active';
$$;

revoke all on function public.auth_university_id() from public, anon;
revoke all on function public.auth_user_role() from public, anon;
grant execute on function public.auth_university_id() to authenticated, service_role;
grant execute on function public.auth_user_role() to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Privileges. New tables are not exposed automatically in this project, so
-- grant exactly what is needed:
--   anon           nothing (university lookup at login goes through the API)
--   authenticated  read only, filtered by the RLS policies below
--   service_role   full access for the backend (bypasses RLS)
-- ---------------------------------------------------------------------------
revoke all on public.universities, public.profiles from anon, authenticated;
grant select on public.universities, public.profiles to authenticated;
grant all on public.universities, public.profiles to service_role;

-- ---------------------------------------------------------------------------
-- Row-level security (NFR-009 tenant isolation).
-- No insert/update/delete policies: clients cannot write these tables.
-- ---------------------------------------------------------------------------
alter table public.universities enable row level security;
alter table public.profiles enable row level security;

-- A signed-in user can see their own university only.
create policy universities_select_own
  on public.universities
  for select
  to authenticated
  using (id = (select public.auth_university_id()));

-- A signed-in user can see their own profile.
create policy profiles_select_self
  on public.profiles
  for select
  to authenticated
  using (id = (select auth.uid()));

-- A university admin can see the profiles of their own university only.
create policy profiles_select_same_university_admin
  on public.profiles
  for select
  to authenticated
  using (
    (select public.auth_user_role()) = 'university_admin'
    and university_id = (select public.auth_university_id())
  );
