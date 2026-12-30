-- TEN-03: suspend and reactivate a university (FR-017, AC-TEN-3).
--
-- universities.status is 'active' or 'inactive'; 'inactive' means suspended.
-- The API already refuses users of a suspended university on every request.
-- This migration adds the platform function that changes the status, and makes
-- row-level security refuse them too: their Supabase access token stays valid
-- until it expires, so without this they could still read data directly.

-- ---------------------------------------------------------------------------
-- set_university_status: returns the university and its previous status, or no
-- row if the code is unknown. An invalid status fails with check_violation.
-- ---------------------------------------------------------------------------
create or replace function public.set_university_status(p_code text, p_status text)
returns table (university_id uuid, name text, previous_status text)
language sql
security definer
set search_path = ''
as $$
  with target as (
    select u.id, u.name, u.status
    from public.universities u
    where u.code = upper(btrim(p_code))
    for update
  ),
  changed as (
    update public.universities u
    set status = p_status
    from target t
    where u.id = t.id and u.status is distinct from p_status
  )
  select t.id, t.name, t.status from target t;
$$;

comment on function public.set_university_status(text, text) is
  'TEN-03: suspend (inactive) or reactivate (active) a university. '
  'Backend (service role) only.';

revoke all on function public.set_university_status(text, text)
  from public, anon, authenticated;
grant execute on function public.set_university_status(text, text) to service_role;

-- ---------------------------------------------------------------------------
-- Row-level security: a user of a suspended university has no university and
-- no role, so every policy built on these helpers returns nothing.
-- ---------------------------------------------------------------------------
create or replace function public.auth_university_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.university_id
  from public.profiles p
  join public.universities u on u.id = p.university_id
  where p.id = auth.uid() and p.status = 'active' and u.status = 'active';
$$;

create or replace function public.auth_user_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select p.role
  from public.profiles p
  join public.universities u on u.id = p.university_id
  where p.id = auth.uid() and p.status = 'active' and u.status = 'active';
$$;

-- This policy checked only the user id, not the account or university status.
alter policy profiles_select_self on public.profiles
  using (
    id = (select auth.uid())
    and university_id = (select public.auth_university_id())
  );
