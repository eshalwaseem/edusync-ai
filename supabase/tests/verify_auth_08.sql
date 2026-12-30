select 'sign_in_failures table exists' as check_name,
       case when to_regclass('auth_guard.sign_in_failures') is not null
            then 'PASS' else 'FAIL' end as result
union all
select 'sign_in_failures has row-level security',
       case when relrowsecurity then 'PASS' else 'FAIL' end
from pg_catalog.pg_class
where oid = 'auth_guard.sign_in_failures'::regclass
union all
select 'app users cannot reach the lockout schema',
       case when not has_schema_privilege('anon', 'auth_guard', 'usage')
             and not has_schema_privilege('authenticated', 'auth_guard', 'usage')
            then 'PASS' else 'FAIL' end
union all
select 'app users cannot read or change failures',
       case when not has_table_privilege('anon', 'auth_guard.sign_in_failures', 'select')
             and not has_table_privilege('authenticated', 'auth_guard.sign_in_failures', 'select')
             and not has_table_privilege('authenticated', 'auth_guard.sign_in_failures', 'delete')
            then 'PASS' else 'FAIL' end;
