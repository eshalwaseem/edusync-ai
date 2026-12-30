
create schema if not exists auth_guard;

revoke all on schema auth_guard from public, anon, authenticated;
grant usage on schema auth_guard to service_role;

create table auth_guard.sign_in_failures (
  email           text        primary key check (email = lower(btrim(email)) and email <> ''),
  failures        integer     not null default 0 check (failures >= 0),
  last_failed_at  timestamptz not null default now(),
  locked_until    timestamptz
);

comment on table auth_guard.sign_in_failures is
  'AUTH-08: recent failed sign-ins per email; a row with locked_until in the future is locked.';

alter table auth_guard.sign_in_failures enable row level security;
revoke all on table auth_guard.sign_in_failures from public, anon, authenticated;
grant select, insert, update, delete on table auth_guard.sign_in_failures to service_role;
