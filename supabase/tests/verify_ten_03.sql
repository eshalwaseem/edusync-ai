-- TEN-03 checks. Run in the Supabase SQL Editor after the migrations.
-- Every row should say PASS. Read-only: changes nothing.

select 'set_university_status exists' as check_name,
       case when to_regprocedure('public.set_university_status(text, text)') is not null
            then 'PASS' else 'FAIL' end as result
union all
select 'only service_role may change a university status',
       case when has_function_privilege('service_role',
              'public.set_university_status(text, text)', 'execute')
             and not has_function_privilege('authenticated',
              'public.set_university_status(text, text)', 'execute')
             and not has_function_privilege('anon',
              'public.set_university_status(text, text)', 'execute')
            then 'PASS' else 'FAIL' end
union all
select 'own profile needs an active account and university',
       case when count(*) = 1 then 'PASS' else 'FAIL' end
from pg_policies
where schemaname = 'public' and tablename = 'profiles'
  and policyname = 'profiles_select_self' and qual like '%auth_university_id%';
