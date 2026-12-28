-- TEN-01 isolation test (FR-014, AC-TEN-1, database level).
--
-- Run after the migrations and seed, on a test database only (it adds test
-- users and then rolls everything back). Signs in as a user of DSU and of ETU
-- and, for EVERY table with university data (found automatically, so new
-- tables are covered too), checks the user cannot see a single row of the
-- other university. Fails with an error naming the table if one leaks.

begin;

-- One student per seeded university (see seed.sql).
insert into auth.users (id) values
  ('a0000000-0000-4000-8000-00000000d5a1'),
  ('a0000000-0000-4000-8000-00000000e7a1');

insert into public.profiles (id, university_id, email, full_name, role) values
  ('a0000000-0000-4000-8000-00000000d5a1', '11111111-1111-4111-8111-111111111111',
   'isolation.student@dsu.edu.pk', 'Isolation Test DSU', 'student'),
  ('a0000000-0000-4000-8000-00000000e7a1', '22222222-2222-4222-8222-222222222222',
   'isolation.student@etu.edusync.test', 'Isolation Test ETU', 'student');

do $$
declare
  v_user        uuid;
  v_own_uni     uuid;
  v_table       text;
  v_tables      text[];
  v_other_rows  bigint;
  v_own_rows    bigint;
begin
  -- Every public table with a university_id column, plus universities itself.
  select array_agg(c.relname::text order by c.relname)
  into v_tables
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  join pg_attribute a on a.attrelid = c.oid and a.attname = 'university_id'
                     and not a.attisdropped
  where n.nspname = 'public' and c.relkind in ('r', 'p');

  foreach v_user in array array[
    'a0000000-0000-4000-8000-00000000d5a1'::uuid,
    'a0000000-0000-4000-8000-00000000e7a1'::uuid
  ] loop
    select university_id into v_own_uni from public.profiles where id = v_user;

    -- Act as this signed-in user, exactly as a request from the app would.
    perform set_config('request.jwt.claim.sub', v_user::text, true);
    execute 'set local role authenticated';

    -- The university table itself.
    select count(*) filter (where id <> v_own_uni), count(*) filter (where id = v_own_uni)
    into v_other_rows, v_own_rows
    from public.universities;
    if v_other_rows > 0 then
      raise exception 'LEAK: user % sees % other universities', v_user, v_other_rows;
    end if;
    raise notice 'user % | universities | own rows % | other universities 0',
      v_user, v_own_rows;

    foreach v_table in array v_tables loop
      begin
        execute format(
          'select count(*) filter (where university_id <> $1), '
          || 'count(*) filter (where university_id = $1) from public.%I',
          v_table)
        into v_other_rows, v_own_rows
        using v_own_uni;
      exception when insufficient_privilege then
        -- No read access at all for app users: nothing can leak.
        raise notice 'user % | % | no client access', v_user, v_table;
        continue;
      end;
      if v_other_rows > 0 then
        raise exception 'LEAK: user % sees % rows of another university in %',
          v_user, v_other_rows, v_table;
      end if;
      raise notice 'user % | % | own rows % | other universities 0',
        v_user, v_table, v_own_rows;
    end loop;

    execute 'reset role';
  end loop;

  -- Sanity check that the test is not empty: each student sees their own profile.
  perform set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-00000000d5a1', true);
  execute 'set local role authenticated';
  if not exists (select 1 from public.profiles) then
    raise exception 'Test is broken: the DSU student cannot see their own profile';
  end if;
  execute 'reset role';
end;
$$;

select 'tenant isolation (database)' as check_name, 'PASS' as result;

rollback;
