import re
import uuid
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.db.accounts import get_account_repository
from app.main import create_app
from app.rbac.roles import (
    NO_ASSIGNMENTS,
    ROLES,
    Assignments,
    DepartmentAssignment,
    EventStaffAssignment,
    SocietyAssignment,
    derive_responsibilities,
)
from tests.test_auth import (
    ADMIN,
    SECRET,
    STUDENT,
    SUPABASE_URL,
    FakeAccounts,
    _account,
    auth,
    make_token,
)

REPO = Path(__file__).resolve().parents[2]

DEPT = DepartmentAssignment(uuid.uuid4(), "SE", "Software Engineering")
SOCIETY = SocietyAssignment(uuid.uuid4(), "Coding Society", "president")
EVENT = EventStaffAssignment(uuid.uuid4(), "Tech Week")
EVERYTHING = Assignments(
    department_head_of=(DEPT,),
    events_supervisor=True,
    societies=(SOCIETY,),
    event_staff_for=(EVENT,),
)


# --- AC-RBAC-1: exactly one role -------------------------------------------------------


def test_the_three_roles_match_the_database_and_the_app():
    migration = (
        REPO / "supabase/migrations/20261220000000_init_universities_profiles.sql"
    ).read_text()
    check = re.search(r"profiles_role_check\s+check \(role in \(([^)]*)\)\)", migration)
    assert check, "profiles_role_check not found"
    assert tuple(re.findall(r"'([a-z_]+)'", check.group(1))) == ROLES

    app_roles = (REPO / "edusync_ai/lib/features/auth/models/user_role.dart").read_text()
    assert tuple(re.findall(r"'([a-z_]+)' =>", app_roles)) == ROLES


def test_responsibility_names_are_not_roles():
    for name in ("department_head", "events_supervisor", "president", "organizer", "staff"):
        assert name not in ROLES


# --- AC-RBAC-1: responsibilities only where an assignment exists ------------------------


@pytest.mark.parametrize("role", ROLES)
def test_no_assignment_means_no_responsibility(role):
    assert derive_responsibilities(role, NO_ASSIGNMENTS) == NO_ASSIGNMENTS


def test_teacher_can_be_department_head_events_supervisor_and_event_staff():
    held = derive_responsibilities("teacher", EVERYTHING)
    assert held.department_head_of == (DEPT,)
    assert held.events_supervisor is True
    assert held.event_staff_for == (EVENT,)
    assert held.societies == ()


def test_student_can_lead_a_society_and_be_event_staff():
    held = derive_responsibilities("student", EVERYTHING)
    assert held.societies == (SOCIETY,)
    assert held.event_staff_for == (EVENT,)
    assert held.department_head_of == ()
    assert held.events_supervisor is False


def test_administrator_holds_no_responsibility():
    assert derive_responsibilities("university_admin", EVERYTHING) == NO_ASSIGNMENTS


def test_only_the_assigned_items_appear():
    other = DepartmentAssignment(uuid.uuid4(), "CS", "Computer Science")
    held = derive_responsibilities("teacher", Assignments(department_head_of=(other,)))
    assert held.department_head_of == (other,)
    assert held.events_supervisor is False
    assert held.event_staff_for == ()


# --- GET /me returns the role and the derived responsibilities --------------------------


def _client(accounts, assignments):
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    app = create_app(settings)
    fake = FakeAccounts(accounts, assignments)
    app.dependency_overrides[get_account_repository] = lambda: fake
    return TestClient(app)


def test_me_shows_a_teachers_department_headship():
    teacher = _account(role="teacher")
    client = _client([teacher], {teacher.id: Assignments(department_head_of=(DEPT,))})

    body = client.get("/api/v1/me", headers=auth(make_token(teacher.id))).json()

    assert body["role"] == "teacher"
    assert body["responsibilities"] == {
        "department_head_of": [{"id": str(DEPT.id), "code": "SE", "name": DEPT.name}],
        "events_supervisor": False,
        "societies": [],
        "event_staff_for": [],
    }


def test_me_shows_a_students_society_role():
    client = _client([STUDENT], {STUDENT.id: Assignments(societies=(SOCIETY,))})

    body = client.get("/api/v1/me", headers=auth(make_token(STUDENT.id))).json()

    assert body["responsibilities"]["societies"] == [
        {"id": str(SOCIETY.id), "name": SOCIETY.name, "role": "president"}
    ]
    assert body["responsibilities"]["department_head_of"] == []


def test_me_never_shows_responsibilities_an_administrator_cannot_hold():
    client = _client([ADMIN], {ADMIN.id: EVERYTHING})

    body = client.get("/api/v1/me", headers=auth(make_token(ADMIN.id))).json()

    assert body["role"] == "university_admin"
    assert body["responsibilities"] == {
        "department_head_of": [],
        "events_supervisor": False,
        "societies": [],
        "event_staff_for": [],
    }
