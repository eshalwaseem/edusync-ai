# Supabase (database) – eduSync AI

S1-10: dev project, first migration (universities, profiles) and seed of two
test universities.

```
supabase/
  migrations/
    20261220000000_init_universities_profiles.sql   tables, constraints, RLS
  seed.sql                                          two test universities (dev only)
  tests/verify_s1_10.sql                            checks: every row must say PASS
```

## What the migration creates

| Table | Purpose | Key rules |
|---|---|---|
| `universities` | One row per tenant | `code` (e.g. `DSU`, uppercase, unique), `domain` (e.g. `dsu.edu.pk`, lowercase, unique), `status` active/inactive |
| `profiles` | One row per user, same `id` as `auth.users` | `university_id` required; `role` is `student`, `teacher` or `university_admin`; `status`; `must_change_password` (default true, FR-006); email unique and lowercase; `unique (id, university_id)` for composite foreign keys in later tables |

Delete rules: deleting an auth user deletes its profile (cascade). A
university that still has users cannot be deleted (restrict).

Access (tenant isolation, NFR-009):

| Who | universities | profiles |
|---|---|---|
| `anon` (not signed in) | no access | no access |
| `authenticated` (app) | read **own** university | read **own** profile; a `university_admin` reads profiles of **their** university |
| `service_role` (FastAPI backend only) | full | full |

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
3. `seed.sql`.
4. `tests/verify_s1_10.sql` – every row must say **PASS**.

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

## 3. Rules for new migrations

- Never edit a migration that has been run. Add a new file:
  `supabase migration new <name>` or
  `migrations/<YYYYMMDDHHMMSS>_<what_it_does>.sql`.
- Every tenant table gets `university_id uuid not null`, RLS enabled, and
  explicit `grant`s (new tables are not exposed automatically in this
  project).
- Reference users with a composite foreign key
  `(user_id, university_id) references profiles (id, university_id)`.
- Never run `seed.sql` on production.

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
