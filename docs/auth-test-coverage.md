# Authentication test coverage (AUTH-T1, AUTH-T2, AUTH-T3)

Where each acceptance criterion is tested, and what automated tests cannot show. Paths are under
`backend/tests/` and `edusync_ai/test/`. Files ending in `_db.py` need `TEST_DATABASE_URL` and
`TEST_SUPABASE_DATABASE_URL`; CI runs them in the Database job.

| Criterion | Backend | App |
|---|---|---|
| AC-AUTH-1 sign-in, role home, generic error | `test_sign_in.py`, `test_university_sign_in_db.py` | `auth_bloc_test.dart`, `auth_flow_test.dart` |
| AC-AUTH-2 wrong university, inactive, suspended | `test_auth.py`, `test_accounts_db.py`, `test_university_sign_in_db.py` | `auth_bloc_test.dart` |
| AC-AUTH-3 first login, lockout | `test_password_change.py`, `test_sign_in.py`, `test_lockout_db.py` | `auth_flow_test.dart`, `change_password_cubit_test.dart` |
| AC-AUTH-4 password reset | none: the app calls Supabase directly | `auth_gateway_session_test.dart`, `auth_flow_test.dart` |
| AC-AUTH-5 restart, refresh, logout | `test_logout.py`, `test_accounts_db.py` | `auth_gateway_session_test.dart`, `secure_session_storage_test.dart`, `api_client_refresh_test.dart` |
| AC-AUTH-6 bad tokens, client role or university | `test_token_tampering.py`, `test_auth.py`, `test_next_request.py` | – |
| AC-AUTH-7 profile | `test_profile_update.py`, `test_profile_update_db.py` | `edit_profile_cubit_test.dart`, `profile_page_test.dart` |
| AC-TEN-2 create a university, duplicates | `test_provisioning.py`, `test_provisioning_db.py`, `test_university_sign_in_db.py` | – |
| AC-TEN-3 suspend, reactivate | `test_provisioning_db.py`, `test_university_sign_in_db.py` | – |

## Not proven by automated tests

Supabase Auth is replaced by a stand-in, so these need the manual checks in
[sign-in-checks.md](sign-in-checks.md):

- the reset email is really sent, and its link expires after 15 minutes and works once
  (checks 17 to 20);
- restart, refresh and logout on a device with the real project (checks 21 to 26).

## Open bugs

Found by reading the code during this work. No test covers them yet: a correct test would fail.

1. **An unfinished password reset leaves the user signed in.** Opening a reset link saves its
   session on the phone. If the app is closed before a new password is saved, the next start finds
   a saved session and opens the home screen. AUTH-10 says the link opens only "Choose a new
   password". (`supabase_flutter` `_onAuthStateChange`; `AuthBloc` constructor)
2. **A reset by email does not count as the first password change.** `setNewPassword` changes the
   password only in Supabase, so `must_change_password` stays true. The user then has to enter the
   password they just chose as the "temporary password" and choose another one.
