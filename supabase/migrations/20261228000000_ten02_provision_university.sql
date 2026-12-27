-- TEN-02: platform provisioning (FR-015, FR-016, NFR-007, risk R-03).
--
-- Adds the university's country and its allowed email domains, and one
-- function that creates a university, its domains and its first University
-- Administrator profile in a single transaction: either everything is
-- created or nothing is. The administrator's Supabase Auth login is created
-- first by the backend (Auth admin API); the backend deletes it again if this
-- function fails, so no half-created university or orphan login is left.

-- ---------------------------------------------------------------------------
-- universities.country (ISO 3166-1 alpha-2, e.g. 'PK').
-- ---------------------------------------------------------------------------
alter table public.universities add column country text;
update public.universities set country = 'PK' where country is null;
alter table public.universities
  alter column country set not null,
  add constraint universities_country_format check (country ~ '^[A-Z]{2}$');

comment on column public.universities.country is
  'ISO 3166-1 alpha-2 country code, e.g. PK.';
comment on column public.universities.domain is
  'Primary email domain. Every allowed domain, this one included, is in university_domains.';

-- FR-016: names are unique regardless of case and surrounding spaces
-- ('DHA Suffa University' and 'dha suffa university ' are the same name).
create unique index universities_name_lower_key
  on public.universities (lower(btrim(name)));

-- ---------------------------------------------------------------------------
-- university_domains: every email domain a university allows (FR-015, FR-019).
-- A domain belongs to at most one university, so login lookup by email is
-- never ambiguous.
-- ---------------------------------------------------------------------------
create table public.university_domains (
  domain         text primary key,
  university_id  uuid not null
                   references public.universities (id) on delete cascade,
  created_at     timestamptz not null default now(),

  constraint university_domains_domain_format
    check (domain = lower(domain) and domain ~ '^[a-z0-9-]+(\.[a-z0-9-]+)+$')
);

comment on table public.university_domains is
  'Allowed email domains per university. Written only by the backend (service role).';

create index university_domains_university_id_idx
  on public.university_domains (university_id);

-- Existing universities keep their primary domain as an allowed domain.
insert into public.university_domains (domain, university_id)
select domain, id from public.universities
on conflict (domain) do nothing;

-- Only the backend reads or writes allowed domains.
revoke all on public.university_domains from anon, authenticated;
grant all on public.university_domains to service_role;
alter table public.university_domains enable row level security;

-- ---------------------------------------------------------------------------
-- provision_university: university + domains + first administrator profile,
-- in one transaction. Returns the new university id.
--
-- p_admin_id must already exist in auth.users (created by the backend).
-- Duplicates fail with unique_violation naming the constraint:
--   universities_name_lower_key, universities_code_key,
--   universities_domain_key, university_domains_pkey,
--   profiles_email_key, profiles_pkey
-- Bad input fails with check_violation and one of the constraints:
--   provision_domains_required, provision_admin_email_domain
-- ---------------------------------------------------------------------------
create or replace function public.provision_university(
  p_name             text,
  p_code             text,
  p_country          text,
  p_domains          text[],
  p_admin_id         uuid,
  p_admin_email      text,
  p_admin_full_name  text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_university_id  uuid;
  v_domains        text[];
  v_email          text := lower(btrim(p_admin_email));
  v_email_domain   text := split_part(lower(btrim(p_admin_email)), '@', 2);
begin
  -- Normalise domains: trimmed, lowercase, no blanks or repeats, first one kept
  -- first (it becomes the primary domain).
  select array_agg(d order by first_position)
  into v_domains
  from (
    select lower(btrim(raw)) as d, min(position) as first_position
    from unnest(p_domains) with ordinality as t(raw, position)
    where raw is not null and btrim(raw) <> ''
    group by lower(btrim(raw))
  ) as cleaned;

  if v_domains is null then
    raise exception 'At least one allowed email domain is required.'
      using errcode = 'check_violation', constraint = 'provision_domains_required';
  end if;

  -- The first administrator must use one of the university's domains
  -- (or a subdomain of one), like every other account (FR-019).
  if not exists (
    select 1 from unnest(v_domains) as allowed(d)
    where v_email_domain = allowed.d or v_email_domain like '%.' || allowed.d
  ) then
    raise exception 'The administrator email must use one of the allowed domains.'
      using errcode = 'check_violation', constraint = 'provision_admin_email_domain';
  end if;

  insert into public.universities (name, code, country, domain)
  values (btrim(p_name), upper(btrim(p_code)), upper(btrim(p_country)), v_domains[1])
  returning id into v_university_id;

  insert into public.university_domains (domain, university_id)
  select d, v_university_id from unnest(v_domains) as allowed(d);

  insert into public.profiles (id, university_id, email, full_name, role, must_change_password)
  values (p_admin_id, v_university_id, v_email, btrim(p_admin_full_name),
          'university_admin', true);

  return v_university_id;
end;
$$;

comment on function public.provision_university(text, text, text, text[], uuid, text, text) is
  'TEN-02: create a university, its allowed domains and its first University '
  'Administrator profile in one transaction. Backend (service role) only.';

revoke all on function public.provision_university(text, text, text, text[], uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.provision_university(text, text, text, text[], uuid, text, text)
  to service_role;
