# eduSync AI – mobile app (Flutter)

## Run

```bash
flutter pub get
flutter run --dart-define-from-file=env/dev.json
```

`env/dev.json` holds `API_BASE_URL` and the Supabase URL and anon key; it is not in Git. See
`docs/sign-in-checks.md` for test accounts and manual checks.

```bash
flutter analyze
flutter test
```

## Dashboards (DASH-02 to DASH-04)

Each home screen loads `GET /api/v1/dashboard` (DASH-01): data of the user's own role and
university only. `lib/features/dashboard/`:

- `models/dashboard_data.dart`: the three shapes (student, teacher, administrator);
- `data/dashboard_repository.dart`: the API call;
- `cubit/`: loading, ready, empty and error states (NFR-026), pull-to-refresh and retry.

**Design.** The home screens follow `docs/edusync_ui_screens.pdf` (pages 2, 5 and 11): a header
card with the university code, a lavender top card, white outlined cards, and the dark bottom
bar. The shared pieces are in `widgets/home_widgets.dart` and `widgets/dashboard_section.dart`
(a titled list of cards with its own empty message). Parts of the designs that need data the API
does not have yet (student ID and programme, material file type and size, "AI Indexed",
notifications, recent activity, societies) are left out until that data exists.

**Student (DASH-02, FR-051):** "Welcome back", the **AI Course Assistant** card with
**Ask AI Assistant**, **Enrolled courses** ("N active") and **Recent materials**. Each list shows
its own empty message until courses and materials exist (Sprint 3, DASH-05). A server error
shows the message with **Try again**.

**Teacher (DASH-03, FR-053):** the teacher's name, **Upload material** and **Mark attendance**,
**Assigned courses** with the number of enrolled students per course, and **Recently uploaded**.
Same states: loading, an empty message per list, error with **Try again**.

**University administrator (DASH-04, FR-055):** the university with an **Isolated** badge
(its data is kept apart from other universities), totals of **Students**, **Teachers**,
**Courses** and **Faculties**, **Add user** and **CSV import**, and **Faculties and departments**.
Courses and faculties show 0 and an empty message until University structure exists (Sprint 3).

## Role-based navigation (RBAC-07, FR-050)

Each screen has a **bottom bar** with four tabs, and the home screen lists the role's other
items under **More**. Both are built from the user's **role and responsibilities**, as returned
by `GET /me`. The rules are in `lib/core/navigation/role_navigation.dart`:

| Who | Bottom bar | More |
|---|---|---|
| Student | Home, Courses, AI Chat, Profile | Course materials, Attendance and portfolio, Events |
| + society president or organizer | | Society events |
| Teacher | Home, Courses, Attendance, Profile | Course materials, Events |
| + department head | | Department events |
| + Events Supervisor | | Review events |
| + event staff (student or teacher) | | Ticket check-in |
| University administrator | Overview, Users, Structure, Profile | Department heads and Events Supervisor, Courses, Reports, Sign-in settings, Events |

**Sign out** is on the Profile tab; the theme button is in the header. Features that are not
built yet open a short "Coming in …" page.

**The menu is never the security.** Every tab and item is tied to a row of the permission matrix
(SRS Table 4) that the backend enforces on every request; `test/core/navigation/role_navigation_test.dart`
fails if one would be shown to someone the matrix refuses. Opening a hidden item's address
directly shows "not found", another role's area sends the user to their own home, and the API
refuses the call anyway (AC-RBAC-5, `backend/tests/test_permissions.py`).
