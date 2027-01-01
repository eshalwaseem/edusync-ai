# eduSync AI – Backend API

FastAPI service that every eduSync AI client (Flutter mobile, web, admin) calls.
All endpoints live under `/api/v1` (IF-16) and follow the
[API conventions](../docs/eduSync_AI_API_S1-06.pdf).

## Run it with Docker (recommended)

Requires Docker Desktop.

```bash
cd backend
cp .env.example .env        # optional; defaults work without it
docker compose up --build
```

This starts two containers:

| Container | What | Port |
|---|---|---|
| `edusync-api` | The FastAPI service | http://localhost:8000 |
| `edusync-db` | PostgreSQL 17 (user `edusync`, database `edusync`) | localhost:5432 |

Then open:

| URL | What |
|---|---|
| http://localhost:8000/api/v1/health | Health check (see below) |
| http://localhost:8000/api/v1/docs | Interactive API docs (hidden when `APP_ENV=production`) |

A healthy service answers:

```json
{"status": "ok", "service": "eduSync AI API", "version": "0.1.0",
 "environment": "development", "checks": {"database": "ok"}}
```

`status` becomes `degraded` and `checks.database` becomes `unavailable` if PostgreSQL cannot be
reached; it recovers on its own when the database is back. Without `DATABASE_URL`,
`checks.database` is `not_configured`.

Stop it with `docker compose down`. Database data is kept in the `postgres_data` volume;
`docker compose down -v` deletes it.

## Run it without Docker

Requires Python 3.12. Start only the database in Docker, then run the API on your PC:

```bash
cd backend
cp .env.example .env              # DATABASE_URL points at localhost:5432
docker compose up -d db
python -m venv .venv
.venv\Scripts\activate           # Windows   (macOS/Linux: source .venv/bin/activate)
pip install -r requirements-dev.txt
uvicorn app.main:app --reload
```

## Tests and lint

The same checks run in CI on every pull request:

```bash
ruff check .
pytest --cov          # also shows test coverage; fails below 70% (NFR-028)
```

One test runs against a real PostgreSQL and is skipped unless `TEST_DATABASE_URL` is set, e.g.
`TEST_DATABASE_URL=postgresql://edusync:edusync_dev_password@localhost:5432/edusync pytest`.

Load tests (Locust, pending approval in ODT-05) are run by hand: [loadtests/README.md](loadtests/README.md).

## Configuration

Settings come from environment variables or a `.env` file in `backend/`.
See [.env.example](.env.example) for the full list.

| Variable | Default | Meaning |
|---|---|---|
| `APP_ENV` | `development` | `development`, `staging` or `production`. Production hides `/api/v1/docs`. |
| `LOG_LEVEL` | `INFO` | `DEBUG`, `INFO`, `WARNING` or `ERROR` |
| `LOG_FORMAT` | `json` | `json` (one object per line) or `text` (easier to read locally) |
| `RATE_LIMIT_LOGIN_PER_MINUTE` | `60` | Requests per minute for one caller of the university lookup, and of `/me` |
| `RATE_LIMIT_AI_PER_MINUTE` | `20` | Requests per minute for one caller of `/api/v1/ai/...` |
| `FORWARDED_ALLOW_IPS` | `127.0.0.1` | Docker only. Proxies allowed to report the client's address. See [Rate limits](#rate-limits). |
| `MAX_REQUEST_BODY_BYTES` | `1048576` | Largest request body accepted |
| `CORS_ORIGINS` | *(empty)* | Comma-separated browser origins allowed to call the API. `*` is refused in production. |
| `DATABASE_URL` | *(empty)* | PostgreSQL connection string, `postgresql://user:password@host:5432/db`. Set automatically inside docker compose; use the Supabase connection string for the hosted database. |
| `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `POSTGRES_PORT` | `edusync`, `edusync_dev_password`, `edusync`, `5432` | Local database container settings (docker compose only) |
| `SUPABASE_URL` | *(empty)* | Supabase project URL. Access tokens are verified with the project's public keys from `<SUPABASE_URL>/auth/v1/.well-known/jwks.json`. Without it, protected endpoints answer `503`. |
| `SUPABASE_JWT_SECRET` | *(empty)* | Only for projects that still sign tokens with the legacy JWT secret (HS256). Secret: never commit. |
| `SUPABASE_JWT_AUDIENCE` | `authenticated` | Expected `aud` claim of access tokens |
| `SUPABASE_SERVICE_ROLE_KEY` | *(empty)* | Server-only key for the Supabase Auth admin API, used by the provisioning script (TEN-02). Secret: never commit, never put in the app. |
| `DOCKER_DATABASE_URL` | *(empty)* | Database for the API inside docker compose; set it to the Supabase session pooler string for sign-in |

Never commit `.env`; it is ignored by git and CI scans for secrets. How to store and rotate keys:
[docs/secrets.md](../docs/secrets.md).

## Sign-in endpoints

| Endpoint | Token | What it does |
|---|---|---|
| `GET /api/v1/universities/lookup?code=DSU` or `?email=a@dsu.edu.pk` | none | Names the university for the login screen (AUTH-03). Unknown and suspended universities give the same `404`. |
| `POST /api/v1/auth/sign-in` | none | Email and password; returns the Supabase session (AUTH-08). Failed attempts lock the account per the university's limit, by default 3 within 15 minutes for 15 minutes (`429 account_locked`, also banned in Supabase meanwhile; see below); 10 attempts per device (`X-Device-Id`) per 15 minutes and a per-address limit (`429 rate_limited`). Needs `SUPABASE_SERVICE_ROLE_KEY`. |
| `GET /api/v1/me[?university_code=DSU]` | required | Profile, role and university (AUTH-05 to AUTH-07). Refuses an account of another university, an inactive account, a suspended university or a missing profile with the same `403 access_denied`. Works while the temporary password is still in use. |
| `POST /api/v1/me/password` | required | `current_password`, `new_password` (AUTH-08, FR-006). The new one must differ (`422 same_password`) and follow the password rule below (`422 weak_password`); a wrong current password (`422 wrong_current_password`) counts towards the lockout. Clears `must_change_password`. |
| `PATCH /api/v1/me` | required | `full_name` and/or `phone` only (AUTH-15, FR-013). Empty phone removes it. Any other field (role, email, university…) gets `422 validation_failed`. Written with the caller's row-level security: the database lets app users update only these two columns of their own row (`20270101010000_profile_self_update.sql`). Not allowed before the temporary password is changed. |

Every protected endpoint takes `account: CurrentAccount` (`app/core/access.py`). On every
request it:

1. checks the Supabase access token's signature, expiry, audience and issuer (AUTH-04,
   `app/core/security.py`), and that its session still exists in `auth.sessions`: after
   logout the old token is refused with `401 unauthenticated` at once, not only when it
   expires (AUTH-14, FR-010, SEC-13). Tokens without a `session_id` skip this check;
   Supabase puts one in every user token;
2. loads the account from the database and refuses an inactive account, a suspended
   university or a missing profile with the same `403 access_denied` (AUTH-07, FR-005,
   FR-011). A suspension or deactivation therefore applies from the user's next request.
3. refuses an account that still has its temporary password with
   `403 password_change_required` (AUTH-08, FR-006). Only `GET /me` and `POST /me/password`
   use `SignedInAccount`, which skips this step; `tests/test_access.py` keeps it that way.

Only the user id is taken from the token; role and university always come from the database
(FR-012). `tests/test_access.py` fails if a new `/api/v1` route forgets `CurrentAccount`;
public routes are listed in `PUBLIC_ROUTES` there.
These endpoints read `public.profiles` and `public.universities` from `supabase/migrations`.

## Dashboard (DASH-01)

`GET /api/v1/dashboard` returns the dashboard of the **caller's own role**, with data of their own
university only (NFR-020: queries run through `TenantDb`, row-level security plus
`:university_id`). There is no way to ask for another role's dashboard.

| Role | Fields | Filled now | Filled later |
|---|---|---|---|
| `student` (FR-051) | `enrolled_courses`, `recent_materials`, `ai_assistant_available` | AI Course Assistant shortcut | courses and materials (CRS-01, MAT-01 → DASH-05) |
| `teacher` (FR-053) | `assigned_courses` (with `enrolled_students`), `recent_materials` | — | courses and materials (DASH-05) |
| `university_admin` (FR-055) | `totals` (`students`, `teachers`, `courses`), `faculties` with `departments` | students and teachers (active and inactive accounts) | courses (DASH-05), faculties and departments (UNI-01/02) |

Every answer has `role` (which of the three shapes it is) and `university` (`code`, `name`).
Empty lists mean "nothing yet": the app shows its empty state. Not available before the temporary
password is changed. Tests: `tests/test_dashboard.py`, `tests/test_dashboard_db.py` (each
administrator's totals count only their own university).

## Failed sign-in limit per university

Each university sets how many failed sign-ins lock an account and for how long
(`public.university_sign_in_policies`). Without a saved value the platform default applies:
`SIGN_IN_MAX_FAILURES=3`, `SIGN_IN_LOCK_MINUTES=15` in `.env`.

| Endpoint | Who | Body |
|---|---|---|
| `GET /api/v1/university/sign-in-policy` | university administrator | — returns `max_failed_attempts`, `lock_minutes`, `is_default` |
| `PUT /api/v1/university/sign-in-policy` | university administrator | `{"max_failed_attempts": 1-10, "lock_minutes": 1-1440}` |

- Row-level security: an administrator reads and changes only their own university's row.
- At sign-in the backend takes the limit of the account's university, or else of the email
  domain's university, so an address without an account gets the same answer as a real one.
- A change applies from the next failed attempt; a lock already running keeps its end time.
- Until the admin screen exists, set it in the SQL Editor:
  ```sql
  insert into public.university_sign_in_policies (university_id, max_failed_attempts, lock_minutes)
  select id, 5, 30 from public.universities where code = 'DSU'
  on conflict (university_id) do update
    set max_failed_attempts = excluded.max_failed_attempts, lock_minutes = excluded.lock_minutes;
  ```

## Password rule

New passwords need at least 8 characters with an uppercase letter, a lowercase letter, a
number and a special character (`app/auth/password_rules.py`, team decision 1 Jan 2027).
The backend checks it on `POST /me/password`; the app checks it on every new-password field.
A password reset by email goes to Supabase directly, so set the same rule there:

1. Supabase → **Authentication → Providers → Email** (or Sign In / Providers → Email).
2. **Minimum password length**: `8`.
3. **Password requirements**: *Lowercase, uppercase letters, digits and symbols*. Save.

Temporary passwords made by `provision_university` already follow the rule.

## Status codes: 401, 403, 404 (RBAC-05, FR-048)

| Status | `code` | When | Example |
|---|---|---|---|
| 401 | `unauthenticated` | Nobody is proven signed in: token missing, malformed, expired, forged, or its session ended (logout) | "Please sign in again." The app refreshes once, then shows login (AUTH-13) |
| 403 | `access_denied` | Signed in, but the account is refused: no profile, deactivated, university suspended, wrong university code | Applies from the next request (AC-RBAC-4) |
| 403 | `password_change_required` | Temporary password not changed yet | Only `GET /me`, `POST /me/password` work |
| 403 | `forbidden` | The role may not do this (permission matrix, RBAC-02) or the record is not the user's own in the same university (RBAC-03) | Student calling an administrator endpoint |
| 404 | `not_found` | Does not exist *for this user*: unknown route, unknown or suspended university at lookup, or a record of another university | Another university's record gets exactly the same answer as a missing one, so its existence is not revealed (SEC-03) |

Checks run in that order: 401 first, then account and role (403), then the record (404).
All 401s look the same and never say which check failed. `tests/test_status_codes.py` tests
every row.

## Roles and responsibilities (RBAC-01)

Every account has exactly one role: `student`, `teacher` or `university_admin`
(`app/rbac/roles.py`). The database enforces it: `profiles.role` is not null, limited to
these three values, and each login has one profile row. `tests/test_roles.py` keeps the
list in step with the migration and the app's `UserRole`.

Department head, Events Supervisor, society president or organizer and event staff are
not roles. `GET /api/v1/me` returns them under `responsibilities`, derived from stored
assignments by `derive_responsibilities` and only for a role that may hold them
(teachers: department head, Events Supervisor; students: society roles; both: event
staff; administrators: none). The assignments are read in
`SqlAccountRepository.get_assignments`; each table is added there by its own task
(UNI-18 department heads, UNI-20 Events Supervisor, societies, EVT-01 event staff).
Until then every list is empty and `events_supervisor` is `false`.

## Permissions (RBAC-02)

`app/rbac/permissions.py` holds the permission matrix of SRS Section 2.3 (Table 4). Every
`/api/v1` endpoint that is not public declares exactly one capability:

```python
@router.get("/courses/{course_id}/materials")
async def list_materials(
    course_id: uuid.UUID,
    db: TenantDb,
    permission: Annotated[Permission, Depends(require(Capability.VIEW_MATERIALS))],
):
    course = ...  # load it through db
    permission.ensure_owner(is_assigned_or_enrolled(course, permission.account))
```

- A user's columns are their role plus the responsibilities they hold (RBAC-01): a teacher
  who heads a department also gets the department head column. The strongest cell wins.
- "No" answers `403 forbidden` ("You do not have permission to do this.") before the
  endpoint runs. "Own" lets the call through; the endpoint then calls
  `permission.ensure_owner(...)`, which answers `403 forbidden` for another teacher's course
  or a course the student is not enrolled in (RBAC-03).
- `tests/test_permissions.py` checks that the matrix is exactly Table 4, that every endpoint
  declares one capability, and calls every endpoint as every kind of user (administrator,
  teacher, student, department head, Events Supervisor, society president, event staff):
  the answers must match the matrix (AC-RBAC-2).
- The platform owner uses the platform scripts, and external guests have no account, so
  they are not columns here.

## Role changes and deactivation apply from the next request (RBAC-06, FR-049)

Role, status and university are read from the database on **every** request
(`get_signed_in_account`); nothing is cached between requests and the role in the token is
ignored (FR-012). So with the same, still-valid token:

- a role change gives the new permissions on the next request;
- a deactivated account or suspended university gets `403 access_denied` on the next request;
- a reactivated one works again on the next request.

The app reacts (SEC-13): `403 access_denied` signs the user out; `403 forbidden` reloads the
profile and, if the role changed, moves to the new role's home screen. Tests:
`tests/test_next_request.py`, `test_role_and_status_changes_apply_on_the_next_request` in
`tests/test_accounts_db.py` (real database), and the app's `api_client_refusal_test.dart`.

## Ownership checks (RBAC-03)

For an "Own" cell, `require(...)` lets the user through and the endpoint then checks the
record is theirs with `app/rbac/ownership.py` (FR-046). Each answers `403 forbidden` when it
is not; an administrator's "Yes" cell skips the check.

| Check | Rule | Source |
|---|---|---|
| `ensure_course_access(permission, db, course_id)` | teacher: assigned course; student: enrolled course | `course_teachers`, `enrollments` (CRS-01) |
| `ensure_event_organizer(permission, society_id=..., department_id=...)` | society president or organizer of that society, or head of that department | assignments (RBAC-01) |
| `ensure_event_staff(permission, event_id)` | event staff of that event | assignments (RBAC-01) |

Another university's record never gets this far: `TenantDb` and row-level security hide it
(`404`). `tests/test_ownership_db.py` runs once CRS-01 adds the course tables and fails if
their columns differ from `course_id`, `teacher_id`, `student_id`, `university_id`.

## Reading and writing university data (TEN-04)

Every endpoint that reads or writes university data takes `db: TenantDb`
(`app/core/tenant.py`):

```python
@router.get("/courses")
async def list_courses(db: TenantDb):
    rows = await db.execute(
        text("select id, title from public.courses where university_id = :university_id")
    )
```

- The university always comes from the signed-in user's profile (`CurrentAccount`), never
  from the request. `:university_id` is filled in with it; asking for another university's
  id answers `404 not_found`.
- The queries run as the signed-in user (`set local role authenticated` plus Supabase's
  `request.jwt.claims`), so Postgres row-level security filters every query by university,
  even one that forgets its `where`. A new table needs RLS policies (the TEN-01 checker
  already requires RLS to be on) and `grant select ... to authenticated`.
- Before reading or changing one record, compare its university:
  `db.tenant.ensure_same_university(row.university_id)` answers `404 not_found` for another
  university's record, so its existence is not revealed (SEC-03).
- `TenantDb` has no `commit`: the request's transaction commits when the endpoint succeeds
  and rolls back when it fails.
- `tests/test_tenant.py` fails if an `/api/v1` route reads the database as its owner
  (bypassing row-level security) without a reason listed in `OWNER_ACCESS`.
- On a new Supabase project, run `supabase/tests/verify_ten_04.sql`: every row must say PASS.

## Add a university (platform owner, TEN-02)

Creates a university and its first University Administrator (FR-015). No new deployment,
database or code change is needed (NFR-007).

Needs `DATABASE_URL` (Supabase connection string), `SUPABASE_URL` and
`SUPABASE_SERVICE_ROLE_KEY` in `backend/.env`.

```bash
cd backend
python -m app.cli.provision_university \
  --name "DHA Suffa University" --code DSU --country PK \
  --domain dsu.edu.pk --domain cs.dsu.edu.pk \
  --admin-email admin@dsu.edu.pk --admin-name "Ayesha Khan"
```

(With Docker: `docker compose run --rm api python -m app.cli.provision_university ...`)

- `--domain` can be repeated; the first one is the primary domain. The administrator's email
  must use one of them.
- A duplicate name (upper/lower case ignored), code, domain or admin email is refused.
- It prints the administrator's **temporary password once**. They must change it at first
  sign-in (FR-006).

How it works: it creates the administrator's login in Supabase Auth, then calls
`public.provision_university()`, which creates the university, its domains and the admin
profile in **one transaction**. If that fails, the login is deleted again, so nothing is left
half-created (risk R-03).

## Suspend or reactivate a university (platform owner, TEN-03)

Needs `DATABASE_URL` in `backend/.env`.

```bash
python -m app.cli.university_status suspend --code DSU
python -m app.cli.university_status reactivate --code DSU
```

From their next request, users of a suspended university are refused by the API
(`403 access_denied`), the login lookup (`404`) and Supabase row-level security (no rows), even
with a token that is still valid. No data is deleted, and reactivating restores access. The
database stores a suspended university as `status = 'inactive'`.

## Conventions already built in

- **Request IDs:** every response carries an `X-Request-ID` header. A client may send its own ID;
  otherwise one is generated. The same ID appears in the logs and in error bodies.
- **One error format** for every error, including validation errors and unknown routes:
  ```json
  {"code": "not_found", "message": "The requested resource was not found.", "details": null, "request_id": "req_..."}
  ```
  Validation errors (422) list each field: `details.fields: [{"field": ..., "problem": ...}]`.
  Unexpected errors return `500 internal_error` with no stack trace (SEC-05).
  To return an error from an endpoint, raise `ApiError(status_code, code, message, details)`.
- **Logs:** one JSON object per line on stdout, with `timestamp`, `level`, `logger`, `request_id`
  and `message`. Add fields with `logger.info("...", extra={"course_id": ...})`.
  Passwords, tokens and keys are replaced by `[REDACTED]` (NFR-010). That is a safety net: never
  pass a secret or a request body to a logger.

## Rate limits

Above the limit the API answers `429 rate_limited` with a `Retry-After` header (SEC-06).

| Endpoint | Counted per |
|---|---|
| `/api/v1/universities/lookup` | client address |
| `/api/v1/me` | access token (client address without one) |
| `/api/v1/ai/...` | access token (client address without one) |

- Put new AI endpoints under `/api/v1/ai`; they are then limited automatically. For another group,
  add a rule in `app/core/rate_limit.py`.
- Password attempts go from the app straight to Supabase Auth, so this API cannot count them. Set
  their limit in the Supabase dashboard, under Authentication > Rate Limits.
- **Behind a hosting proxy, set `FORWARDED_ALLOW_IPS`** to the proxy's address or network.
  Otherwise all clients look like one address and share one limit. Never use `*`: clients could
  then fake their address.
- Counts are kept in memory per process. Move them to a shared store such as Redis before running
  more than one worker.

## Project layout

```
backend/
├── app/
│   ├── main.py            # create_app(): middleware, error handlers, routers
│   ├── core/
│   │   ├── config.py      # Settings (environment variables)
│   │   ├── errors.py      # Standard error format and ApiError
│   │   ├── logging.py     # Structured logs with request IDs
│   │   ├── rate_limit.py  # Rate limits for login and AI endpoints
│   │   ├── redaction.py   # Removes secrets from logs
│   │   ├── request_id.py  # X-Request-ID middleware and access log
│   │   └── security.py    # Supabase access-token verification, CurrentUser
│   ├── db/
│   │   ├── database.py    # PostgreSQL engine (SQLAlchemy async + asyncpg), get_session
│   │   └── accounts.py    # Profiles and universities for sign-in
│   └── api/v1/
│       ├── router.py      # Collects all /api/v1 routers
│       ├── health.py      # GET /api/v1/health
│       ├── universities.py # GET /api/v1/universities/lookup
│       └── me.py          # GET /api/v1/me
├── tests/
├── Dockerfile
├── docker-compose.yml
└── requirements.txt       # requirements-dev.txt adds pytest, httpx, ruff
```

New endpoint groups go in `app/api/v1/<name>.py` and are added in `router.py`.
