select 'backend user can act as a signed-in user (set role authenticated)' as check_name,
       case when pg_has_role(current_user, 'authenticated', 'member')
            then 'PASS' else 'FAIL' end as result
union all
select 'signed-in users can read universities (row-level security filters them)',
       case when has_table_privilege('authenticated', 'public.universities', 'select')
            then 'PASS' else 'FAIL' end
union all
select 'signed-in users can read profiles (row-level security filters them)',
       case when has_table_privilege('authenticated', 'public.profiles', 'select')
            then 'PASS' else 'FAIL' end
union all
select 'row-level security is on for every public table',
       case when not exists (
              select 1 from pg_catalog.pg_class c
              join pg_catalog.pg_namespace n on n.oid = c.relnamespace
              where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity)
            then 'PASS' else 'FAIL' end;
