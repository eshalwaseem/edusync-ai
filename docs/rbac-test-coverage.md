# Access control: what is tested (RBAC-T1, RBAC-T2, RBAC-T3)

Issues #119, #120 and #121. The source for every expected answer is the permission matrix in
SRS section 2.3, Table 4 (all 17 rows that apply to university accounts were compared with the
PDF), FR-044 to FR-050 and acceptance criteria AC-RBAC-1 to AC-RBAC-5.

## What these numbers mean

Every endpoint **that exists today** is called by every kind of user. Most of the system does
not exist yet: 16 of the 17 rows of Table 4 have no endpoint. Those rows are checked only
through stand-in endpoints and rules, so AC-RBAC-2 is **not** complete for the whole product.

## Tests

| Criterion | Checked by | State |
|---|---|---|
| AC-RBAC-1: one role; responsibilities only from assignments | `test_roles.py`, `test_roles_db.py` | Rules tested. Stored assignments: blocked, no tables yet |
| AC-RBAC-2: every endpoint, every role | `test_access_matrix_db.py` (real database), `test_permissions.py` (every row, stand-in endpoints) | All existing endpoints tested |
| AC-RBAC-2: another teacher's course, non-enrolled course | `test_ownership.py` (stand-in endpoints) | Real courses: blocked until CRS-01; `test_ownership_db.py` skips 2 tests |
| AC-RBAC-3: row-level security | `test_rls_db.py`, `isolation_rbac_04.sql`, `isolation_ten_01.sql`, `verify_ten_01.sql` | All existing tables tested |
| AC-RBAC-4: 401, 403, 404, next request | `test_access_matrix_db.py`, `test_status_codes.py`, `test_next_request.py` | 401, 403, next request: real endpoints. 404 for another university's record: stand-in, no endpoint takes a record id yet |
| AC-RBAC-5: menus; hidden functions refused by the API | `role_menu_matrix_test.dart`, `role_navigation_test.dart`, `test_access_matrix_db.py` | Every menu tested. Only "Sign-in settings" has an API to call so far |

## Row-level security

Users of each role at two universities query every table directly, as does a client without a
sign-in. Every table of `public` is covered (4 of 4); a new table fails the test until added.

| Table | Read | Insert | Update | Delete |
|---|---|---|---|---|
| `universities` | own university | refused | refused | refused |
| `profiles` | own row; administrator: own university | refused | own name and phone | refused |
| `university_domains` | refused | refused | refused | refused |
| `university_sign_in_policies` | administrator: own university | administrator: own university | administrator: own university | refused |

`auth_guard.sign_in_failures` holds no university data and is closed to all clients. Links
between records of two universities are checked through the schema rule
(`tenant_schema_violations()`) with temporary tables, because no real table links two records
of university data yet.

## Run

```
cd backend
TEST_SUPABASE_DATABASE_URL=... ACCESS_REPORT=report.md pytest tests/test_access_matrix_db.py tests/test_rls_db.py
```

Use a test database only. The row-level security tests never save anything; the access tests
remove what they add. CI runs both in the database job and shows the report on the run's
summary page.

## When an endpoint or table is added

- Endpoint: add it to `ENDPOINTS` in `test_access_matrix_db.py` with its row of Table 4.
- Table: add it to `READABLE` and `CHANGE` in `test_rls_db.py`, and to the insert test.
- Assignment tables (departments, societies, event staff): replace the test assignments in
  `test_access_matrix_db.py` with stored rows.

## Last report

The section below is the output of the test, with its headings one level lower.

### Endpoint access report (RBAC-T1)

Written by `backend/tests/test_access_matrix_db.py` from the answers of the API.

- Endpoints called by all 16 kinds of caller: **9 of 9 (100%)**
- Calls: 144, not as expected: 0
- Rows of SRS Table 4 with an endpoint: 1 of 17

| Caller | `POST /auth/sign-in` | `GET /dashboard` | `GET /health` | `GET /me` | `PATCH /me` | `POST /me/password` | `GET /universities/lookup` | `GET /university/sign-in-policy` | `PUT /university/sign-in-policy` |
|---|---|---|---|---|---|---|---|---|--- |
| admin | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 200 | 200 |
| teacher | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 403 | 403 |
| student | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 403 | 403 |
| department head | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 403 | 403 |
| events supervisor | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 403 | 403 |
| society president | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 403 | 403 |
| student event staff | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 403 | 403 |
| teacher event staff | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 403 | 403 |
| society organizer | 200 | 200 | 200 | 200 | 200 | 204 | 200 | 403 | 403 |
| no token | 200 | 401 | 200 | 401 | 401 | 401 | 200 | 401 | 401 |
| invalid token | 200 | 401 | 200 | 401 | 401 | 401 | 200 | 401 | 401 |
| expired token | 200 | 401 | 200 | 401 | 401 | 401 | 200 | 401 | 401 |
| no profile | 200 | 403 | 200 | 403 | 403 | 403 | 200 | 403 | 403 |
| deactivated admin | 200 | 403 | 200 | 403 | 403 | 403 | 200 | 403 | 403 |
| admin of a suspended university | 200 | 403 | 200 | 403 | 403 | 403 | 200 | 403 | 403 |
| admin with a temporary password | 200 | 403 | 200 | 200 | 403 | 204 | 200 | 403 | 403 |

#### Untested endpoints

- none

#### Answers that do not match

- none

#### Table 4 rows without an endpoint yet

- Create and manage users and roles
- Appoint department heads, Events Supervisor
- Create courses, assign teachers, enroll students
- View courses
- Upload and manage materials
- View and download materials
- Ask the AI Course Assistant
- Mark classroom attendance
- View own attendance and portfolio
- Create and submit events
- Approve, reject, request changes on events
- Publish events, assign staff, submit report
- Register for events and view own tickets
- Confirm payment of tickets
- Check in tickets
- University reports
