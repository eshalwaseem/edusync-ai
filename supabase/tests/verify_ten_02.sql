-- TEN-02 checks. Run in the Supabase SQL Editor after the migrations and seed.
-- Every row should say PASS. Read-only: creates nothing.

select 'universities.country is required' as check_name,
       case when attnotnull then 'PASS' else 'FAIL' end as result
from pg_attribute
where attrelid = 'public.universities'::regclass and attname = 'country'
union all
select 'university_domains exists with RLS',
       case when relrowsecurity then 'PASS' else 'FAIL' end
from pg_class where oid = 'public.university_domains'::regclass
union all
select 'every university has its primary domain allowed',
       case when count(*) = 0 then 'PASS' else 'FAIL (' || count(*) || ')' end
from public.universities u
where not exists (
  select 1 from public.university_domains d
  where d.university_id = u.id and d.domain = u.domain
)
union all
select 'names unique regardless of case',
       case when to_regclass('public.universities_name_lower_key') is not null
            then 'PASS' else 'FAIL' end
union all
select 'provision_university exists',
       case when to_regprocedure(
              'public.provision_university(text, text, text, text[], uuid, text, text)'
            ) is not null then 'PASS' else 'FAIL' end
union all
select 'only service_role may provision',
       case when has_function_privilege('service_role',
              'public.provision_university(text, text, text, text[], uuid, text, text)', 'execute')
             and not has_function_privilege('authenticated',
              'public.provision_university(text, text, text, text[], uuid, text, text)', 'execute')
             and not has_function_privilege('anon',
              'public.provision_university(text, text, text, text[], uuid, text, text)', 'execute')
            then 'PASS' else 'FAIL' end
union all
select 'clients cannot read university_domains',
       case when not has_table_privilege('anon', 'public.university_domains', 'select')
             and not has_table_privilege('authenticated', 'public.university_domains', 'select')
            then 'PASS' else 'FAIL' end;
