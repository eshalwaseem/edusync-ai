# Load tests (Locust)

Starter configuration from ODT-05. **Locust is not approved yet**
([#59](https://github.com/eshalwaseem/edusync-ai/issues/59)), so it is not in
`requirements-dev.txt` and CI does not run it. The NFR-001 baseline with 50 users is QA-06
([#202](https://github.com/eshalwaseem/edusync-ai/issues/202)).

## Run it

Start the API ([backend README](../README.md)), then in `backend/`, in a virtual environment:

```bash
pip install locust==2.49.0
locust --config loadtests/locust.conf
```

This runs 5 users for 30 seconds against `http://localhost:8000`. Override any setting on the
command line, e.g. `--users 50 --spawn-rate 5 --run-time 5m --csv results`. For the web page with
charts, run `locust -f loadtests/locustfile.py --host http://localhost:8000` instead and open
http://localhost:8089.

| Exit code | Meaning |
|---|---|
| 0 | Every request succeeded |
| 1 | At least one request failed (any 4xx or 5xx, including `429`) |
| 2 | Not started: target refused or not reachable |

Exit code 0 says nothing about speed. Read the 95% column for NFR-001.

## Scenarios

All are `GET` requests that change nothing. Sign-in is left out: failed attempts lock real
accounts, and every attempt goes on to Supabase Auth.

| Endpoint | Runs when |
|---|---|
| `/api/v1/health` | always |
| `/api/v1/universities/lookup` | `LOADTEST_UNIVERSITY_CODE` is set, e.g. `DSU` from `supabase/seed.sql` |
| `/api/v1/me` | `LOADTEST_ACCESS_TOKEN` is set to a test user's access token |

The last two need a database with the Supabase migrations; the plain docker compose database has
none. Never commit a token; set it only in your terminal.

## Before a real measurement

- **Raise the rate limit on the test server.** All simulated users share one address and one token,
  so the default 60 requests per minute answers most of them with `429`. Start that server with
  e.g. `RATE_LIMIT_LOGIN_PER_MINUTE=100000`. Never do this in production.
- **Another host** is refused unless `LOADTEST_ALLOWED_HOST` is exactly its host name. A server that
  reports `APP_ENV=production` is always refused. Ask the DevOps engineer first: a hosted test
  environment shares Supabase plan limits (ODT-06).
