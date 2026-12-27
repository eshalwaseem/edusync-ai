-- TEN-01 schema test (NFR-015). Run after all migrations.
-- PASS when every table follows the tenant rules; otherwise one FAIL row per
-- broken rule, saying which table and what to fix.

select 'tenant schema rules' as check_name, 'PASS' as result
where not exists (select 1 from public.tenant_schema_violations())
union all
select 'tenant schema rules',
       'FAIL: ' || table_name || ' – ' || rule || ' – ' || detail
from public.tenant_schema_violations();
