-- Stand-ins for what Supabase provides, so the migrations can run on a plain
-- PostgreSQL (CI and local testing). NEVER run this on a Supabase project:
-- there these already exist.
--
--   roles anon, authenticated, service_role
--   auth.users (only the id column the migrations need)
--   auth.uid(): the signed-in user, read from request.jwt.claim.sub as Supabase does

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin bypassrls;
  end if;
end;
$$;

create schema if not exists auth;
create table if not exists auth.users (id uuid primary key);

create or replace function auth.uid()
returns uuid
language sql
stable
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

grant usage on schema auth, public to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;
