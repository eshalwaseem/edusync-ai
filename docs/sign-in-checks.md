# Sign-in checks (AC-AUTH-1, AC-AUTH-2)

How sign-in works and how to check the two acceptance criteria by hand.
Automated tests: `backend/tests/test_auth.py`, `backend/tests/test_accounts_db.py`
and `edusync_ai/test/features/auth/`.

## How it works

1. **Identify the university** (FR-002, AUTH-03). The app uses the typed university code.
   Without a code it asks `GET /api/v1/universities/lookup?email=...`, which finds the
   university from the email domain. Unknown or suspended universities answer the same 404:
   the app then asks the user to enter the code.
2. **Sign in with Supabase Auth** (FR-001, AUTH-02). A wrong password creates no session and
   shows the generic message.
3. **Check the account** (AUTH-04 to AUTH-07). The app calls
   `GET /api/v1/me?university_code=<CODE>` with the new access token. The backend verifies
   the token, loads the profile from the database and refuses with the same
   `403 access_denied` when:
   - the account belongs to another university,
   - the account is inactive,
   - the university is suspended (status `inactive`),
   - the user has no profile.

   On a refusal the app ends the new session and shows one generic message.
4. **Open the role's home screen** (AC-AUTH-1). Role and university come from the database,
   never from the app or the token (FR-012).

After an app restart, the app calls `GET /api/v1/me` without a code: the account and
university checks still run.

## Test accounts (dev project only)

1. Supabase dashboard: **Authentication > Users > Add user > Create new user**, with
   **Auto Confirm User** ticked (no email is sent). Create:

   | Email | Use |
   |---|---|
   | `test.student@dsu.edu.pk` | active student of DSU |
   | `test.inactive@dsu.edu.pk` | inactive student of DSU |
   | `test.teacher@etu.edusync.test` | active teacher of ETU |

   Use any test password. Never use real people's addresses or passwords.

2. SQL Editor: give them profiles.

   ```sql
   insert into public.profiles (id, university_id, email, full_name, role, status, must_change_password)
   select u.id, uni.id, u.email, v.full_name, v.role, v.status, false
   from (values
       ('test.student@dsu.edu.pk',       'DSU', 'Test Student',  'student', 'active'),
       ('test.inactive@dsu.edu.pk',      'DSU', 'Test Inactive', 'student', 'inactive'),
       ('test.teacher@etu.edusync.test', 'ETU', 'Test Teacher',  'teacher', 'active')
     ) as v(email, code, full_name, role, status)
   join auth.users u on u.email = v.email
   join public.universities uni on uni.code = v.code
   on conflict (id) do nothing;
   ```

## Run

- Backend `.env`: `SUPABASE_URL=https://<ref>.supabase.co` and
  `DOCKER_DATABASE_URL=` the **Session pooler** connection string from **Connect** in the
  Supabase dashboard. Then `docker compose up --build`.
- App `env/dev.json`: `API_BASE_URL` `http://localhost:8000` (iOS simulator) or
  `http://10.0.2.2:8000` (Android emulator), plus the Supabase URL and anon key. Then
  `flutter run --dart-define-from-file=env/dev.json`.

## Checks

| # | Criterion | Steps | Expected | Result |
|---|---|---|---|---|
| 1 | AC-AUTH-1 | Code empty, `test.student@dsu.edu.pk`, right password | Student home screen | |
| 2 | AC-AUTH-1 | Code `DSU`, `test.student@dsu.edu.pk`, right password | Student home screen | |
| 3 | AC-AUTH-1 | `test.student@dsu.edu.pk`, wrong password | "We could not sign you in. Check your details and try again." | |
| 4 | AC-AUTH-2 | Code `ETU`, `test.student@dsu.edu.pk`, right password | Same generic message, stays on login | |
| 5 | AC-AUTH-2 | `test.inactive@dsu.edu.pk`, right password | Same generic message | |
| 6 | AC-AUTH-2 | SQL: `update public.universities set status = 'inactive' where code = 'ETU';` then sign in as `test.teacher@etu.edusync.test`. Afterwards set it back to `'active'`. | Same generic message | |
| 7 | FR-002 | Code empty, `someone@unknown.test` | "We could not identify your university from this email. Enter your university code." | |
| 8 | FR-009 | Sign in (check 1), close and reopen the app | Student home screen without signing in again | |

Take a screenshot of each result for the sprint report.
