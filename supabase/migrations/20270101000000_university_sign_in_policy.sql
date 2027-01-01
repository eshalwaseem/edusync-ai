create table public.university_sign_in_policies (
  university_id        uuid primary key
                         references public.universities (id) on delete cascade,
  max_failed_attempts  smallint not null default 3,
  lock_minutes         smallint not null default 15,
  updated_at           timestamptz not null default now(),

  constraint university_sign_in_policies_attempts_range
    check (max_failed_attempts between 1 and 10),
  constraint university_sign_in_policies_lock_range
    check (lock_minutes between 1 and 1440)
);

comment on table public.university_sign_in_policies is
  'Failed sign-in limit and lock length per university. No row = platform default.';

revoke all on public.university_sign_in_policies from anon, authenticated;
grant select, insert, update on public.university_sign_in_policies to authenticated;
grant all on public.university_sign_in_policies to service_role;

alter table public.university_sign_in_policies enable row level security;

create policy university_sign_in_policies_admin_select
  on public.university_sign_in_policies
  for select
  to authenticated
  using (
    (select public.auth_user_role()) = 'university_admin'
    and university_id = (select public.auth_university_id())
  );

create policy university_sign_in_policies_admin_insert
  on public.university_sign_in_policies
  for insert
  to authenticated
  with check (
    (select public.auth_user_role()) = 'university_admin'
    and university_id = (select public.auth_university_id())
  );

create policy university_sign_in_policies_admin_update
  on public.university_sign_in_policies
  for update
  to authenticated
  using (
    (select public.auth_user_role()) = 'university_admin'
    and university_id = (select public.auth_university_id())
  )
  with check (
    (select public.auth_user_role()) = 'university_admin'
    and university_id = (select public.auth_university_id())
  );
