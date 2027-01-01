# Sign-in checks (AC-AUTH-1, AC-AUTH-2)

How sign-in works and how to check the two acceptance criteria by hand.
Automated tests: `backend/tests/test_auth.py`, `backend/tests/test_accounts_db.py`
and `edusync_ai/test/features/auth/`.

## How it works

1. **Identify the university** (FR-002, AUTH-03). The app uses the typed university code.
   Without a code it asks `GET /api/v1/universities/lookup?email=...`, which finds the
   university from the email domain. Unknown or suspended universities answer the same 404:
   the app then asks the user to enter the code.
2. **Sign in through the backend** (FR-001, FR-007, AUTH-02, AUTH-08). The app sends email and
   password to `POST /api/v1/auth/sign-in`, which asks Supabase Auth and returns the session;
   the app hands it to Supabase (`setSession`), which keeps and refreshes it as before. A wrong
   password creates no session and shows the generic message. Protection (team decision,
   30 Dec 2026):
   - **Per account:** 3 failed sign-ins within 15 minutes lock the email address for
     15 minutes. While locked even the right password is refused, and the login is banned in
     Supabase for the same time, so calling Supabase directly does not get around it. The app
     shows "Too many failed attempts. Try again in N minutes." for any address, real or not.
   - **Per device:** 10 attempts per 15 minutes (`X-Device-Id` header, a random id per app
     install), plus a per-address limit so changing the id does not help.
3. **Check the account** (AUTH-04 to AUTH-07). The app calls
   `GET /api/v1/me?university_code=<CODE>` with the new access token. The backend verifies
   the token, loads the profile from the database and refuses with the same
   `403 access_denied` when:
   - the account belongs to another university,
   - the account is inactive,
   - the university is suspended (status `inactive`),
   - the user has no profile.

   On a refusal the app ends the new session and shows one generic message.
4. **First login: change the temporary password** (FR-006, AUTH-08). An account created with a
   temporary password goes straight to "Choose a new password" and can do nothing else: every
   endpoint except `GET /me` and `POST /me/password` answers `403 password_change_required`.
   The user enters the temporary password and a new one; the new one must be different
   (`422 same_password`). Wrong temporary passwords count towards the lockout.
5. **Open the role's home screen** (AC-AUTH-1). Role and university come from the database,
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
| 1 | AC-AUTH-1 | Code empty, `test.student@dsu.edu.pk`, right password | Student home screen |<img width="180" alt="AC-AUTH 1 SS" src="https://github.com/user-attachments/assets/2f6281a4-2b2e-4889-a3c3-68c7836adea3" /><img width="180" alt="AC-AUTH 1 SS 2" src="https://github.com/user-attachments/assets/200c3808-a2e5-4004-aa3e-639d6f6a399c" />|
| 2 | AC-AUTH-1 | Code `DSU`, `test.student@dsu.edu.pk`, right password | Student home screen |<img width="180" alt="AC-AUTH 1 SS 3" src="https://github.com/user-attachments/assets/779afe2a-307d-4654-babd-c4b4fc69e40a" /> <img width="180" alt="AC-AUTH 1 SS 4" src="https://github.com/user-attachments/assets/15481428-c721-45b1-a791-6f3dff6ff6cb" />|
| 3 | AC-AUTH-1 | `test.student@dsu.edu.pk`, wrong password | "We could not sign you in. Check your details and try again." |<img width="180" alt="AC-AUTH 1 SS 5" src="https://github.com/user-attachments/assets/ba6ab5b4-a5cf-40af-b748-a973857063a1" />|
| 4 | AC-AUTH-2 | Code `ETU`, `test.student@dsu.edu.pk`, right password | Same generic message, stays on login |<img width="180" alt="AC-AUTH 2 SS 1" src="https://github.com/user-attachments/assets/580650ad-bc84-4e25-9f48-13c518b94a47" />|
| 5 | AC-AUTH-2 | `test.inactive@dsu.edu.pk`, right password | Same generic message |<img width="180" alt="AC-AUTH 2 SS 2" src="https://github.com/user-attachments/assets/191c7ecc-7013-40bc-92d7-7f7b0e322ab6" />|
| 6 | AC-AUTH-2 | In `backend/`: `python -m app.cli.university_status suspend --code ETU`, then sign in as `test.teacher@etu.edusync.test`. Afterwards run it again with `reactivate`. | Same generic message |<img width="806" height="70" alt="AC-AUTH 2 SS 3" src="https://github.com/user-attachments/assets/c1667b66-bb83-4db4-92a3-0358711b3082" /><img width="180" alt="AC-AUTH 2 SS 4" src="https://github.com/user-attachments/assets/1697891e-5c92-49cd-a14d-be6245cae9f8" /><img width="800" height="63" alt="AC-AUTH 2 SS 5" src="https://github.com/user-attachments/assets/bf44db06-2633-4c19-afe6-b12558eb5a45" /><img width="180" alt="AC-AUTH 2 SS 6" src="https://github.com/user-attachments/assets/5e83f4e1-0302-4721-b15b-f65adaae3aaf" /><img width="180" alt="AC-AUTH 2 SS 7" src="https://github.com/user-attachments/assets/c6fd54c5-d16a-45c5-a09e-01175985b7fe" />|
| 7 | FR-002 | Code empty, `someone@unknown.test` | "We could not identify your university from this email. Enter your university code." |<img width="180" alt="FR-002 SS" src="https://github.com/user-attachments/assets/5288b700-782f-481f-bad4-bd4e245e3dfa" />|
| 8 | FR-009 | Sign in (check 1), close and reopen the app | Student home screen without signing in again |<img width="180" alt="FR-009 SS" src="https://github.com/user-attachments/assets/1af7693f-2fa3-4927-9324-8713c8758330" />|

### Lockout and password change (AUTH-08)

Before these checks, run `supabase/migrations/20261231000000_auth_sign_in_lockout.sql` in the
Supabase SQL Editor, and set `SUPABASE_SERVICE_ROLE_KEY` in `backend/.env` (Project Settings →
API Keys → service_role; never in the app or in Git). To clear a lock early during testing:
`delete from auth_guard.sign_in_failures where email = '...';` and unban the user in
Authentication → Users.

| # | Requirement | Steps | Expected | Result |
|---|---|---|---|---|
| 9 | FR-007 | `test.student@dsu.edu.pk`, wrong password three times | 1st and 2nd: generic message. 3rd: "Too many failed attempts. Try again in 15 minutes." |<img width="180" alt="FR-007 SS 1" src="https://github.com/user-attachments/assets/26c252c6-6c76-4f20-b14b-f4ee7ed97c22" />|
| 10 | FR-007 | Straight after check 9, the right password | Still the lock message | |
| 11 | FR-007 | Same as 9 with `nobody@dsu.edu.pk` (no such account) | Same messages as check 9: nothing shows the account does not exist |<img width="180" alt="FR-007 SS 3" src="https://github.com/user-attachments/assets/7dc8274d-b24d-48f9-b2f7-d7097922774b" />|
| 12 | SEC-13 | 11 sign-in attempts from one simulator within 15 minutes (use different emails) | 11th: "Too many requests. Please try again later." |<img width="180" alt="SEC-13 SS" src="https://github.com/user-attachments/assets/d9d300ba-7bec-4ac9-a16d-368705468a39" />|
| 13 | FR-006 | Set `must_change_password = true` for `test.teacher@etu.edusync.test` in `profiles`, then sign in | "Choose a new password" screen; nothing else opens |<img width="180" alt="FR-006 SS" src="https://github.com/user-attachments/assets/5ae006d0-282e-4908-bd1e-f43004ad1b84" />|
| 14 | AUTH-08 | On that screen, new password = the temporary one | "Your new password must be different from your temporary password." |<img width="180" alt="AUTH-08 SS 1" src="https://github.com/user-attachments/assets/b848e1eb-f65b-40f1-9626-39220cb239b6" />|
| 15 | AUTH-08 | Wrong temporary password | "Your temporary password is not correct." |<img width="338" height="675" alt="AUTH-08 SS 2" src="https://github.com/user-attachments/assets/63bd5fd0-6da1-4096-a972-445627969773" />|
| 16 | FR-006 | Right temporary password, new valid password | Teacher home screen; signing in again needs the new password |<img width="337" height="697" alt="FR-006 SS 2" src="https://github.com/user-attachments/assets/d52c5b71-6401-49fe-bdd5-04f9b9fb8d2f" />|

### Password reset by email (AUTH-10, AUTH-11)

**How it works.** "Forgot password?" asks Supabase to email a link. The answer is the same for
every address ("If an account exists…"), so it never shows which accounts exist. The link opens
the app (`edusyncai://reset-password`), which shows only "Choose a new password". After saving,
the user is signed out and signs in with the new password, through the usual lockout and
university checks. An expired or already used link shows a message that points to a new request.
The link works only on the phone that asked for it (Supabase PKCE), and expires after 15 minutes (ODT-03).

**One-time Supabase setup (AUTH-11):**
1. Authentication → URL Configuration → **Redirect URLs** → Add URL: `edusyncai://reset-password`.
2. Authentication → Emails → **Reset Password** template: keep `{{ .ConfirmationURL }}` as the
   link (the default does).
3. Authentication → Sign In / Providers → Email → **Email OTP Expiration**: `900` seconds
   (15 minutes, ODT-03).
4. Supabase's built-in email only reaches **members of your Supabase organisation**, about 2
   emails per hour. For testing, create a test user with the real email of a team member who is
   in the Supabase organisation, plus its profile (same SQL as the other test users). Real users
   need a custom SMTP provider (decision OD-10).

**Opening the link on the iOS Simulator.** The email arrives on your Mac, where the link cannot
open the app. Copy the link from the email (right-click → Copy Link), then run:

```bash
xcrun simctl openurl booted "PASTE-THE-LINK-HERE"
```

Safari in the Simulator opens it, Supabase checks it and asks to open the app: tap **Open**.
On an Android emulator use `adb shell am start -a android.intent.action.VIEW -d "PASTE-THE-LINK-HERE"`.

| # | Requirement | Steps | Expected | Result |
|---|---|---|---|---|
| 17 | FR-008 | Login → "Forgot password?" → the team member's test email → Send | "Check your email": "If an account exists for this email, we have sent a link…" |<img width="180" alt="FR-008 SS 1" src="https://github.com/user-attachments/assets/24d97e05-a3fc-455f-b947-35bc9dc0e6f0" /> <img width="180" alt="FR-008 SS 2" src="https://github.com/user-attachments/assets/95e9e42c-618a-4591-ad18-2fc0775c6d6e" />|
| 18 | FR-008 | Same with `nobody@dsu.edu.pk` | Exactly the same message (no email is sent) |<img width="180" alt="FR-008 SS 3" src="https://github.com/user-attachments/assets/d7b32769-a974-4b38-be5c-4d0d1fa4dd3e" /> <img width="180" alt="FR-008 SS 4" src="https://github.com/user-attachments/assets/9a48c3f2-48f6-4522-8fc5-f97c74188979" />|
| 19 | AC-AUTH-4 | Open the link from check 17 on the Simulator and save a new password | "Choose a new password", nothing else opens. After saving: login screen with "Your password was changed. Sign in with your new password."; signing in with the new one works |<img width="180" alt="AC-AUTH-4 SS 1" src="https://github.com/user-attachments/assets/a30736f3-b3dd-4389-96bc-d6bbf73bf9da" /> <img width="180" alt="AC-AUTH-4 SS 2" src="https://github.com/user-attachments/assets/adf7dd09-b382-4c8a-b176-b0947be2e46e" /> <img width="180" alt="AC-AUTH-4 SS 3" src="https://github.com/user-attachments/assets/acc2890a-b312-466d-91e9-61670e0f4a3a" /> <img width="180" alt="AC-AUTH-4 SS 4" src="https://github.com/user-attachments/assets/94f3ecc8-75eb-4dbc-8933-b2a1e5b1edef" />|
| 20 | AC-AUTH-4 | Open the **same link again** | "This password reset link has expired or was already used. Tap "Forgot password?" to get a new one." |<img width="437" height="729" alt="AC-AUTH-4 SS 5" src="https://github.com/user-attachments/assets/75acb93b-8b55-4977-9366-f4d77873618c" />|

### Staying signed in and signing out (AUTH-12 to AUTH-14)

**How it works.** The Supabase session is kept in the iOS Keychain or the Android Keystore
(`flutter_secure_storage`), not in plain SharedPreferences. On start the app restores it and
loads the profile; Supabase refreshes the access token automatically, and the app refreshes an
expired one before a request. If the backend still refuses the token (`401 unauthenticated`),
the app refreshes it once and repeats the request (AUTH-13); requests refused at the same moment
share one refresh. When the refresh fails (the session was revoked or expired), or the repeated
request is refused again, the app returns to the login screen with "Your session has ended.
Please sign in again." A wrong password at sign-in is never treated this way (no token is sent).
Offline, the user stays signed in and sees "Try again". A session saved by an older app version
is moved to secure storage on first start. A reinstalled app does not sign in as the previous
user: iOS keeps Keychain items after the app is deleted, so the app clears them on its first start.

**Signing out (AUTH-14, FR-010).** Sign out removes the session from the phone (secure storage),
clears the cached profile and tells Supabase to end the session, which deletes it from
`auth.sessions`. The backend checks on every request that the token's session still exists, so
the old access token stops working at once instead of until it expires (SEC-13). Signing out
offline still removes everything from the phone.

"Close the app" means: stop it in VS Code (or press `q` in the `flutter run` terminal), then start
it again with `flutter run`. Swiping it away in the app switcher works too.

| # | Requirement | Steps | Expected | Result |
|---|---|---|---|---|
| 21 | AC-AUTH-5 | Sign in as `test.student@dsu.edu.pk`, close the app, open it again | Student home screen, no login | |
| 22 | FR-009 | Stop the backend (Ctrl+C in the uvicorn terminal), close and open the app; then start the backend and tap **Try again** | First: still signed in, start screen with "Can't reach the server…", **Try again** and **Sign out**. After Try again: student home screen | |
| 23 | AC-AUTH-5 | Sign out, close the app, open it again | Login screen | |
| 24 | AC-AUTH-5 | Sign in as `test.student@dsu.edu.pk`, then in the SQL Editor run `delete from auth.sessions where user_id = (select id from auth.users where email = 'test.student@dsu.edu.pk');` (ends the session, as a logout elsewhere would). In the app, close and reopen it | Login screen: "Your session has ended. Please sign in again." | |
| 25 | AUTH-12 | Sign in, delete the app from the Simulator (long press → Remove App), run it again | Login screen, not the previous user's home | |
| 26 | FR-010 | Sign in, run `select count(*) from auth.sessions where user_id = (select id from auth.users where email = 'test.student@dsu.edu.pk');` (1 or more), tap **Sign out**, run it again | Login screen; the count went down by one (the session was ended in Supabase, not only on the phone) | |

### Profile (AUTH-15)

Run `supabase/migrations/20270101010000_profile_self_update.sql` in the Supabase SQL Editor
first. On a home screen, tap the person icon (**My profile**). Email, role and university are
shown but cannot be edited (AC-AUTH-7); only the display name and the phone number can.

| # | Requirement | Steps | Expected | Result |
|---|---|---|---|---|
| 27 | FR-013 | My profile → change the display name → **Save** | "Your profile was saved."; back on home the greeting shows the new first name; still there after closing and reopening the app |<img width="180" alt="FR-013 SS 3" src="https://github.com/user-attachments/assets/2ce821d3-9348-418d-8734-ec3191cf920e" /> <img width="180" alt="FR-013 SS 4" src="https://github.com/user-attachments/assets/5231a766-c2bd-4cac-a589-e8314632714a" />|
| 28 | FR-013 | Enter phone `+92 300 1234567` → Save; then clear the phone → Save | Saved, then removed (check the `phone` column in `profiles`) |<img width="180" alt="FR-013 SS 1" src="https://github.com/user-attachments/assets/9f7d8ea4-a9bb-4f00-8ec5-bee13b4fee25" /> <img width="180"  alt="FR-013 SS 2" src="https://github.com/user-attachments/assets/eff4cd9d-5211-4773-9d11-19a5052e64a9" />|
| 29 | AC-AUTH-7 | Look for a way to change email, role or university | None: they are plain text, not fields |<img width="180" alt="AC-AUTH-07" src="https://github.com/user-attachments/assets/6f6595d1-9099-448b-b5d2-7a5700fc0494" />|
| 30 | AC-AUTH-7 | Phone `12ab`, or an empty name → Save | Message under the field; nothing is saved |<img width="180" alt="AC-AUTH-07 SS 2" src="https://github.com/user-attachments/assets/8c46795d-af05-4745-9568-d100fe961f87" />|

Take a screenshot of each result for the sprint report.
