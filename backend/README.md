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

## Configuration

Settings come from environment variables or a `.env` file in `backend/`.
See [.env.example](.env.example) for the full list.

| Variable | Default | Meaning |
|---|---|---|
| `APP_ENV` | `development` | `development`, `staging` or `production`. Production hides `/api/v1/docs`. |
| `LOG_LEVEL` | `INFO` | `DEBUG`, `INFO`, `WARNING` or `ERROR` |
| `CORS_ORIGINS` | *(empty)* | Comma-separated browser origins allowed to call the API. `*` is refused in production. |
| `DATABASE_URL` | *(empty)* | PostgreSQL connection string, `postgresql://user:password@host:5432/db`. Set automatically inside docker compose; use the Supabase connection string for the hosted database. |
| `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `POSTGRES_PORT` | `edusync`, `edusync_dev_password`, `edusync`, `5432` | Local database container settings (docker compose only) |
| `SUPABASE_URL` | *(empty)* | Supabase project URL. Access tokens are verified with the project's public keys from `<SUPABASE_URL>/auth/v1/.well-known/jwks.json`. Without it, protected endpoints answer `503`. |
| `SUPABASE_JWT_SECRET` | *(empty)* | Only for projects that still sign tokens with the legacy JWT secret (HS256). Secret: never commit. |
| `SUPABASE_JWT_AUDIENCE` | `authenticated` | Expected `aud` claim of access tokens |
| `DOCKER_DATABASE_URL` | *(empty)* | Database for the API inside docker compose; set it to the Supabase session pooler string for sign-in |

Never commit `.env`; it is ignored by git.

## Sign-in endpoints

| Endpoint | Token | What it does |
|---|---|---|
| `GET /api/v1/universities/lookup?code=DSU` or `?email=a@dsu.edu.pk` | none | Names the university for the login screen (AUTH-03). Unknown and suspended universities give the same `404`. |
| `GET /api/v1/me[?university_code=DSU]` | required | Profile, role and university (AUTH-05 to AUTH-07). Refuses an account of another university, an inactive account, a suspended university or a missing profile with the same `403 access_denied`. |

Every protected endpoint uses the `CurrentUser` dependency (`app/core/security.py`), which
checks the Supabase access token's signature, expiry, audience and issuer (AUTH-04). Only the
user id is taken from the token; role and university always come from the database (FR-012).
These endpoints read `public.profiles` and `public.universities` from `supabase/migrations`.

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

## Project layout

```
backend/
├── app/
│   ├── main.py            # create_app(): middleware, error handlers, routers
│   ├── core/
│   │   ├── config.py      # Settings (environment variables)
│   │   ├── errors.py      # Standard error format and ApiError
│   │   ├── logging.py     # Log format with request IDs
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
