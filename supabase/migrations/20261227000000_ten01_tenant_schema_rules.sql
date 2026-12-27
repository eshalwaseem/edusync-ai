-- TEN-01: tenant-scoped schema rules (FR-014, NFR-015, BR-01).
--
-- public.tenant_schema_violations() inspects every table in the public schema
-- and returns one row per broken rule. An empty result means the schema
-- follows the rules. CI runs it after applying all migrations
-- (supabase/tests/verify_ten_01.sql), so a new table that breaks a rule fails
-- the pull request.
--
-- Rules for every table except the platform tables listed below:
--   1. has_university_id      it has a university_id column
--   2. university_id_not_null that column is NOT NULL
--   3. references_university  university_id references universities (id)
--   4. rls_enabled            row-level security is on (platform tables too)
--   5. composite_foreign_key  a foreign key to another tenant table includes
--                             university_id on both sides, so a row can never
--                             point at another university's row
--   6. university_scoped_unique  every unique constraint or index (except the
--                             primary key) includes university_id, unless it
--                             is listed below as platform-wide on purpose
--
-- To add a platform-wide table or unique rule, add it to the lists below in a
-- new migration (create or replace this function) and explain why in the PR.

create or replace function public.tenant_schema_violations()
returns table (table_name text, rule text, detail text)
language sql
stable
set search_path = ''
as $$
  with
  -- Tables that are not owned by one university.
  platform_tables (name) as (
    values ('universities')
  ),
  -- Unique rules that must hold across the whole platform.
  platform_unique (name) as (
    values
      -- One email address = one account on the whole platform (FR-036).
      ('profiles_email_key')
  ),
  tables as (
    select c.oid, c.relname::text as name, c.relrowsecurity as rls
    from pg_catalog.pg_class c
    join pg_catalog.pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relispartition
  ),
  tenant as (
    select t.oid, t.name, a.attnum as uid, a.attnotnull as uid_not_null
    from tables t
    join pg_catalog.pg_attribute a
      on a.attrelid = t.oid and a.attname = 'university_id' and not a.attisdropped
    where t.name not in (select name from platform_tables)
  )

  select t.name, 'has_university_id',
         'Table holds no university_id. Add one, or list it as a platform table.'
  from tables t
  where t.name not in (select name from platform_tables)
    and t.oid not in (select oid from tenant)

  union all
  select name, 'university_id_not_null', 'university_id must be NOT NULL.'
  from tenant
  where not uid_not_null

  union all
  select t.name, 'references_university',
         'university_id must reference universities (id).'
  from tenant t
  where not exists (
    select 1 from pg_catalog.pg_constraint k
    where k.conrelid = t.oid
      and k.contype = 'f'
      and k.confrelid = 'public.universities'::regclass
      and k.conkey = array[t.uid]
  )

  union all
  select name, 'rls_enabled', 'Row-level security must be enabled.'
  from tables
  where not rls

  union all
  select t.name, 'composite_foreign_key',
         'Foreign key ' || k.conname || ' to ' || r.name
         || ' must include university_id on both sides.'
  from tenant t
  join pg_catalog.pg_constraint k on k.conrelid = t.oid and k.contype = 'f'
  join tenant r on r.oid = k.confrelid
  where not (t.uid = any (k.conkey) and r.uid = any (k.confkey))

  union all
  select t.name, 'university_scoped_unique',
         'Unique ' || ic.relname || ' must include university_id, '
         || 'or be listed as platform-wide.'
  from tenant t
  join pg_catalog.pg_index i on i.indrelid = t.oid and i.indisunique and not i.indisprimary
  join pg_catalog.pg_class ic on ic.oid = i.indexrelid
  where not (t.uid = any (i.indkey::int2[]))
    and ic.relname::text not in (select name from platform_unique)

  order by 1, 2;
$$;

comment on function public.tenant_schema_violations() is
  'TEN-01: one row per table that breaks a tenant schema rule. Empty = all good.';

revoke all on function public.tenant_schema_violations() from public, anon, authenticated;
grant execute on function public.tenant_schema_violations() to service_role;
