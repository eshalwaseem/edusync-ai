# Supabase (database) – eduSync AI

S1-10: dev project, first migration (universities, profiles) and seed of two
test universities.

```
supabase/
  migrations/
    20261220000000_init_universities_profiles.sql   tables, constraints, RLS
    20261227000000_ten01_tenant_schema_rules.sql    TEN-01 schema rule checker
    20261228000000_ten02_provision_university.sql   TEN-02 country, allowed domains,
                                                    provision_university() (see backend/README)
    20261230000000_ten03_university_status.sql      TEN-03 set_university_status(); RLS refuses
                                                    users of a suspended university
    20261231000000_auth_sign_in_lockout.sql         AUTH-08 auth_guard.sign_in_failures: failed
                                                    sign-ins per email (backend only)
  seed.sql                                          two test universities (dev only)
  tests/
    verify_*.sql                                    checks: every row must say PASS
    isolation_ten_01.sql                            TEN-01 isolation test (test DB only)
    local_auth_stub.sql                             Supabase stand-ins for plain PostgreSQL (CI only)
```

## What the migration creates

| Table | Purpose | Key rules |
|---|---|---|
| `universities` | One row per tenant | `code` (e.g. `DSU`, uppercase, unique), `domain` (e.g. `dsu.edu.pk`, lowercase, unique), `status` active/inactive (inactive = suspended) |
| `profiles` | One row per user, same `id` as `auth.users` | `university_id` required; `role` is `student`, `teacher` or `university_admin`; `status`; `must_change_password` (default true, FR-006); email unique and lowercase; `unique (id, university_id)` for composite foreign keys in later tables |

Delete rules: deleting an auth user deletes its profile (cascade). A
university that still has users cannot be deleted (restrict).

Access (tenant isolation, NFR-009):

| Who | universities | profiles |
|---|---|---|
| `anon` (not signed in) | no access | no access |
| `authenticated` (app) | read **own** university | read **own** profile; a `university_admin` reads profiles of **their** university |
| `service_role` (FastAPI backend only) | full | full |

An inactive account, or any user of a suspended university, reads nothing
(TEN-03).

Clients can never insert, update or delete these tables, so a user cannot
change their own role. All writes go through the backend.

Seed data:

| Code | Name | Domain |
|---|---|---|
| `DSU` | DHA Suffa University | `dsu.edu.pk` |
| `ETU` | eduSync Test University (fictional) | `etu.edusync.test` |

Two tenants let us test that one university never sees the other.

## 1. Dev project (once, by the project owner)

Project `edusync-ai`, region closest to Pakistan (Mumbai). In
*Project Settings*:

- Authentication → Sign In / Providers: **turn off "Allow new users to sign
  up"**. Accounts are created by the University Administrator (backend).
- API keys: put the **URL** and **anon** key in `edusync_ai/env/dev.json`
  (app) and the **URL**, **anon** and **service_role** keys in
  `backend/.env`. Never commit them; never put service_role in the app.
- Invite teammates under *Organization → Team*.

## 2. Apply the migration and seed

**Option A – SQL Editor (no install).** In the Supabase dashboard open
*SQL Editor → New query* and run, in order:

1. If you created `universities` or `profiles` earlier by clicking in the
   Table Editor and they hold only test data, remove them first:
   ```sql
   drop table if exists public.profiles;
   drop table if exists public.universities;
   ```
2. The whole of `migrations/20261220000000_init_universities_profiles.sql`.
3. Each later file in `migrations/`, oldest first.
4. `seed.sql`.
5. Every `tests/verify_*.sql` – every row must say **PASS**.

**Option B – Supabase CLI (keeps the migration history in Supabase).**

```bash
brew install supabase/tap/supabase
supabase login
supabase init          # only if supabase/config.toml does not exist yet
supabase link --project-ref <project-ref>   # from the dashboard URL
supabase db push                            # runs new files in migrations/
```

Then run `seed.sql` and `tests/verify_s1_10.sql` in the SQL Editor.
(`supabase db push` does not run the seed on a hosted project.)

## Row-level security (RBAC-04, ODT-01)

Row-level security (RLS) is the second layer behind the backend's checks (FR-047, SEC-04).
Decision ODT-01 (#57): the backend verifies the token, then runs queries as the `authenticated`
role with the user's id (`TenantDb`, TEN-04), so these policies apply to app data. Four
endpoints use the owner connection on purpose (sign-in, university lookup, `GET /me`,
`POST /me/password`); `backend/tests/test_tenant.py` fails if another one does.

| Table | App users (`authenticated`) may | `anon` |
|---|---|---|
| `universities` | read their own university | nothing |
| `profiles` | read their own row; an administrator reads their university's rows; update own `full_name` and `phone` only (AUTH-15) | nothing |
| `university_domains` | nothing (read by the backend at sign-in) | nothing |
| `university_sign_in_policies` | administrator: read, add, change their own university's row | nothing |

Policies use `public.auth_university_id()` and `public.auth_user_role()`, which return nothing for
an inactive account or a suspended university, so such users see no rows at all.

**How it is checked in CI** (every pull request):
- `verify_ten_01.sql`: every `public` table has RLS enabled and follows the tenant schema rules
  (NFR-015), so a new table without RLS fails the build.
- `isolation_ten_01.sql` and `isolation_rbac_04.sql`: for every table with a `university_id`,
  found automatically, a student and an administrator of each university can neither read,
  change nor delete a row of the other university, and `anon` gets nothing (AC-RBAC-3).
- Per-table pytest: `test_sign_in_policy_db.py`, `test_profile_update_db.py`,
  `test_tenant_isolation_db.py` (inserts and API calls).

**A new table with university data needs:** `university_id uuid not null references universities`,
RLS enabled, policies that compare `university_id` with `(select public.auth_university_id())`,
and grants only for what the app may do. The tests above then cover it without changes.

## Auth settings for password reset (AUTH-11, ODT-03)

These live only in the Supabase dashboard, so they are listed here. Do them in the dev
project now and in every new project (staging, production). Take a screenshot of each page
as evidence.

| # | Where (Supabase dashboard) | Setting |
|---|---|---|
| 1 | Authentication → URL Configuration → **Redirect URLs** | Add `edusyncai://reset-password`. No wildcards. Leave Site URL as it is. |
| 2 | Authentication → Emails → **Reset Password** | Subject `Reset your eduSync AI password`; message body = `supabase/templates/reset_password.html` (paste all of it). |
| 3 | Authentication → Sign In / Providers → Email | **Email OTP Expiration** `900` seconds (the link works 15 minutes). |
| 4 | Same page | **Minimum password length** `8`; **Password requirements** *Lowercase, uppercase letters, digits and symbols* (same rule as the app and backend). |

Supabase may name or place these slightly differently; the setting is the same.

**Decision (ODT-03).** One app and one Supabase project serve every university, so one
redirect URL and one shared template cover them all (Supabase has one set of templates per
project). Web subdomains are added to the Redirect URLs only if the web app is approved.

**Email delivery.** Supabase's built-in email reaches only members of the Supabase
organisation, about 2 emails per hour. Real users need a custom SMTP provider (OD-10), set in
Authentication → Emails → SMTP Settings.

**Check it works** (manual checks 17–20 in `docs/sign-in-checks.md`): request a reset in the
app, copy the link from the email and open it on the Simulator with
`xcrun simctl openurl booted "<link>"`. The app shows "Choose a new password".

## 3. Rules for new migrations

- Never edit, rename or delete a migration that is on `main`. Add a new file:
  `supabase migration new <name>` or
  `migrations/<YYYYMMDDHHMMSS>_<what_it_does>.sql`, with a later version than
  every file on `main`.
- CI checks both rules. Before you push:
  `python scripts/check_migrations.py --base origin/main`.
- Never run `seed.sql` on production.
- Every new table must follow the tenant rules below (TEN-01). CI checks them.

## 4. Tenant schema rules (TEN-01)

Every table that holds a university's data (FR-014, NFR-015):

| # | Rule | Why |
|---|---|---|
| 1 | Has a `university_id` column | Every record belongs to exactly one university |
| 2 | `university_id uuid not null` | No record without a university |
| 3 | `references public.universities (id)` | It must be a real university |
| 4 | Row-level security enabled | Users only see rows of their own university |
| 5 | Links to other tenant tables use **both** columns: `(x_id, university_id) references x (id, university_id)` | A row can never point at another university's row |
| 6 | Unique rules include `university_id`, e.g. `unique (university_id, registration_no)` | Two universities may use the same course code or registration number |

Template for a new table:

```sql
create table public.courses (
  id             uuid primary key default gen_random_uuid(),
  university_id  uuid not null references public.universities (id) on delete restrict,
  course_code    text not null,
  title          text not null,
  created_by     uuid not null,

  -- Rule 6: unique per university, not across the platform.
  constraint courses_code_key unique (university_id, course_code),
  -- Lets other tables link here with a composite key (rule 5).
  constraint courses_id_university_key unique (id, university_id),
  -- Rule 5: the creator must be a user of the same university.
  foreign key (created_by, university_id) references public.profiles (id, university_id)
);

alter table public.courses enable row level security;           -- rule 4
revoke all on public.courses from anon, authenticated;
grant select on public.courses to authenticated;
grant all on public.courses to service_role;

create policy courses_select_own_university on public.courses
  for select to authenticated
  using (university_id = (select public.auth_university_id()));
```

**Exceptions:** `universities` is the only platform table. `profiles.email` is
unique on the whole platform on purpose (one email = one account, FR-036). A
new exception goes in the lists at the top of
`public.tenant_schema_violations()` (in a new migration) with the reason in
the pull request.

### How the rules are checked

`public.tenant_schema_violations()` lists every table that breaks a rule (empty
= all good). On every pull request the CI **Database** job:

1. checks the migration files (`scripts/check_migrations.py`), starts an empty
   PostgreSQL, adds Supabase's stand-ins (`tests/local_auth_stub.sql`), applies
   all migrations and the seed (`scripts/apply_migrations.sh`);
2. runs every `tests/verify_*.sql` – any `FAIL` fails the build
   (`verify_ten_01.sql` runs the rule check);
3. runs `tests/isolation_ten_01.sql`: signs in as a DSU and an ETU student and,
   for **every** table with `university_id`, checks neither sees a single row
   of the other university;
4. runs `backend/tests/test_tenant_isolation_db.py`: the same through the API,
   and fails if a new endpoint has no isolation test yet.

To check the dev project by hand, run `tests/verify_ten_01.sql` in the SQL
Editor. Run `isolation_ten_01.sql` only on a test database: it adds test users
(and rolls them back).

## Tested

Run against PostgreSQL 16 with Supabase's `auth.users`, `auth.uid()` and
`anon` / `authenticated` / `service_role` roles in place:

- migration and seed apply cleanly; the seed can run twice;
- all checks in `verify_s1_10.sql` pass;
- RLS: a DSU student sees only their own profile and DSU; a DSU admin sees
  only DSU profiles; an ETU student sees only ETU; anon is refused; a
  student cannot update their own role;
- constraints reject a wrong role or status, a profile without a
  university, uppercase or duplicate emails, bad or duplicate codes and
  domains, blank names, and deleting a university that has users;
- deleting an auth user removes the profile; `updated_at` updates itself.
