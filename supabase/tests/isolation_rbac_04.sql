begin;

-- A student and an administrator per seeded university (see seed.sql).
insert into auth.users (id) values
  ('b0000000-0000-4000-8000-0000000d5a01'),
  ('b0000000-0000-4000-8000-0000000d5a02'),
  ('b0000000-0000-4000-8000-0000000e7a01'),
  ('b0000000-0000-4000-8000-0000000e7a02');

insert into public.profiles (id, university_id, email, full_name, role, must_change_password) values
  ('b0000000-0000-4000-8000-0000000d5a01', '11111111-1111-4111-8111-111111111111',
   'rls.student@dsu.edu.pk', 'RLS Student DSU', 'student', false),
  ('b0000000-0000-4000-8000-0000000d5a02', '11111111-1111-4111-8111-111111111111',
   'rls.admin@dsu.edu.pk', 'RLS Admin DSU', 'university_admin', false),
  ('b0000000-0000-4000-8000-0000000e7a01', '22222222-2222-4222-8222-222222222222',
   'rls.student@etu.edusync.test', 'RLS Student ETU', 'student', false),
  ('b0000000-0000-4000-8000-0000000e7a02', '22222222-2222-4222-8222-222222222222',
   'rls.admin@etu.edusync.test', 'RLS Admin ETU', 'university_admin', false);

-- Rows for both universities in the admin-only table, so the test is not empty.
insert into public.university_sign_in_policies (university_id, max_failed_attempts, lock_minutes)
values ('11111111-1111-4111-8111-111111111111', 4, 20),
       ('22222222-2222-4222-8222-222222222222', 6, 40)
on conflict (university_id) do nothing;

do $$
declare
  v_user     uuid;
  v_role     text;
  v_own_uni  uuid;
  v_table    text;
  v_tables   text[];
  v_count    bigint;
  v_before   bigint;
begin
  -- Every public table with university data: a university_id column, plus universities.
  select array_agg(c.relname::text order by c.relname)
  into v_tables
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  join pg_attribute a on a.attrelid = c.oid and a.attname = 'university_id'
                     and not a.attisdropped
  where n.nspname = 'public' and c.relkind in ('r', 'p');

  -- 1. Row-level security is enabled on every one of them.
  select string_agg(c.relname, ', ')
  into v_table
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relname = any (v_tables || array['universities'])
    and not c.relrowsecurity;
  if v_table is not null then
    raise exception 'RLS OFF: row-level security is not enabled on %', v_table;
  end if;

  -- 2. Signed-in users of every role: read, change, delete.
  foreach v_user in array array[
    'b0000000-0000-4000-8000-0000000d5a01'::uuid, 'b0000000-0000-4000-8000-0000000d5a02'::uuid,
    'b0000000-0000-4000-8000-0000000e7a01'::uuid, 'b0000000-0000-4000-8000-0000000e7a02'::uuid
  ] loop
    select university_id, role into v_own_uni, v_role from public.profiles where id = v_user;

    perform set_config('request.jwt.claims',
      json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_user::text, true);
    execute 'set local role authenticated';

    -- The universities table itself.
    select count(*) into v_count from public.universities where id <> v_own_uni;
    if v_count > 0 then
      raise exception 'LEAK: % % sees % other universities', v_role, v_user, v_count;
    end if;
    begin
      update public.universities set name = name where id <> v_own_uni;
      get diagnostics v_count = row_count;
      if v_count > 0 then
        raise exception 'LEAK: % % changed another university', v_role, v_user;
      end if;
    exception when insufficient_privilege then null;  -- no write access at all
    end;

    foreach v_table in array v_tables loop
      -- Read.
      begin
        execute format('select count(*) from public.%I where university_id <> $1', v_table)
        into v_count using v_own_uni;
        if v_count > 0 then
          raise exception 'LEAK: % % sees % rows of another university in %',
            v_role, v_user, v_count, v_table;
        end if;
      exception when insufficient_privilege then null;  -- no read access at all
      end;

      -- Change (a no-op update that RLS must still filter).
      begin
        execute format(
          'update public.%I set university_id = university_id where university_id <> $1',
          v_table) using v_own_uni;
        get diagnostics v_count = row_count;
        if v_count > 0 then
          raise exception 'LEAK: % % changed % rows of another university in %',
            v_role, v_user, v_count, v_table;
        end if;
      exception when insufficient_privilege then null;  -- column or table not writable
      end;

      -- Delete, without a WHERE clause: then only the delete policies apply, so
      -- a too-wide one shows. Counted as the owner, then undone.
      execute 'reset role';
      execute format('select count(*) from public.%I where university_id <> $1', v_table)
      into v_before using v_own_uni;
      execute 'set local role authenticated';
      begin
        execute format('delete from public.%I', v_table);
        execute 'reset role';
        execute format('select count(*) from public.%I where university_id <> $1', v_table)
        into v_count using v_own_uni;
        if v_count < v_before then
          raise exception 'LEAK: % % deleted % rows of another university in %',
            v_role, v_user, v_before - v_count, v_table;
        end if;
        raise exception using errcode = 'RB004';  -- undo the delete
      exception
        when insufficient_privilege then null;  -- no delete access
        when sqlstate 'RB004' then null;
      end;
      execute 'set local role authenticated';
    end loop;

    raise notice '% % | % tables | no other university readable, changeable or deletable',
      v_role, v_user, coalesce(array_length(v_tables, 1), 0) + 1;
    execute 'reset role';
  end loop;

  -- Sanity: the administrator really uses the extra policies (not an empty test).
  perform set_config('request.jwt.claim.sub', 'b0000000-0000-4000-8000-0000000d5a02', true);
  execute 'set local role authenticated';
  select count(*) into v_count from public.profiles;
  if v_count < 2 then
    raise exception 'Test is broken: the DSU administrator should see DSU profiles';
  end if;
  select count(*) into v_count from public.university_sign_in_policies;
  if v_count <> 1 then
    raise exception 'Test is broken: the DSU administrator should see exactly DSU''s policy';
  end if;
  execute 'reset role';

  -- 3. anon (not signed in) gets nothing from any of them.
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  execute 'set local role anon';
  foreach v_table in array v_tables || array['universities'] loop
    begin
      execute format('select count(*) from public.%I', v_table) into v_count;
      if v_count > 0 then
        raise exception 'LEAK: anon sees % rows in %', v_count, v_table;
      end if;
    exception when insufficient_privilege then null;  -- expected: no access at all
    end;
  end loop;
  execute 'reset role';
  raise notice 'anon | no rows in any table with university data';
end;
$$;

select 'row-level security on every table (RBAC-04)' as check_name, 'PASS' as result;

rollback;
