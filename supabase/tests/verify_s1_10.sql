-- S1-10 checks. Run in the Supabase SQL Editor after the migration and seed.
-- Every row should say PASS.

select 'tables exist' as check_name,
       case when to_regclass('public.universities') is not null
             and to_regclass('public.profiles') is not null
            then 'PASS' else 'FAIL' end as result
union all
select 'RLS on universities',
       case when relrowsecurity then 'PASS' else 'FAIL' end
from pg_class where oid = 'public.universities'::regclass
union all
select 'RLS on profiles',
       case when relrowsecurity then 'PASS' else 'FAIL' end
from pg_class where oid = 'public.profiles'::regclass
union all
select 'two seeded universities',
       case when count(*) = 2 then 'PASS' else 'FAIL (' || count(*) || ')' end
from public.universities where code in ('DSU', 'ETU')
union all
select 'anon cannot read universities',
       case when not has_table_privilege('anon', 'public.universities', 'select')
            then 'PASS' else 'FAIL' end
union all
select 'authenticated cannot write profiles',
       case when not has_table_privilege('authenticated', 'public.profiles', 'insert')
             and not has_table_privilege('authenticated', 'public.profiles', 'update')
             and not has_table_privilege('authenticated', 'public.profiles', 'delete')
            then 'PASS' else 'FAIL' end
union all
select 'profiles.university_id is required',
       case when attnotnull then 'PASS' else 'FAIL' end
from pg_attribute
where attrelid = 'public.profiles'::regclass and attname = 'university_id';
