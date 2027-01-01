grant update (full_name, phone) on public.profiles to authenticated;

create policy profiles_update_self
  on public.profiles
  for update
  to authenticated
  using (
    id = (select auth.uid())
    and university_id = (select public.auth_university_id())
  )
  with check (
    id = (select auth.uid())
    and university_id = (select public.auth_university_id())
  );

comment on table public.profiles is
  'One row per user. Role and university are read by the backend (FR-012). '
  'Users may update only their own full_name and phone (AUTH-15); every other '
  'column is written only by the backend (service role).';
