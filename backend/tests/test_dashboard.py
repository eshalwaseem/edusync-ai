from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.tenant import CurrentTenant, get_tenant_session
from app.db.accounts import get_account_repository
from app.main import create_app
from tests.test_auth import SECRET, SUPABASE_URL, FakeAccounts, _account, auth, make_token

STUDENT = _account(role="student")
TEACHER = _account(role="teacher")
ADMIN = _account(role="university_admin")
NEWCOMER = _account(role="teacher", must_change=True)


class CountingSession:
    """Stands in for TenantDb: answers the people count and records the query."""

    def __init__(self, tenant):
        self.tenant = tenant
        self.queries = []

    async def execute(self, statement, params=None):
        self.queries.append((str(statement), self.tenant.university_id))

        class Result:
            @staticmethod
            def one():
                return SimpleNamespace(students=120, teachers=14)

        return Result()


@pytest.fixture
def sessions():
    return []


@pytest.fixture
def client(sessions):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    app.dependency_overrides[get_account_repository] = lambda: FakeAccounts(
        [STUDENT, TEACHER, ADMIN, NEWCOMER]
    )

    async def session(tenant: CurrentTenant):
        recording = CountingSession(tenant)
        sessions.append(recording)
        return recording

    app.dependency_overrides[get_tenant_session] = session
    return TestClient(app)


def dashboard(client, who):
    return client.get("/api/v1/dashboard", headers=auth(make_token(who.id)))


def test_student_dashboard(client):
    response = dashboard(client, STUDENT)
    assert response.status_code == 200
    assert response.json() == {
        "role": "student",
        "university": {"code": "DSU", "name": "DHA Suffa University"},
        "enrolled_courses": [],  # CRS-01, DASH-05 (Sprint 3)
        "recent_materials": [],
        "ai_assistant_available": True,  # FR-051 shortcut; students may ask (Table 4)
    }


def test_teacher_dashboard(client):
    response = dashboard(client, TEACHER)
    assert response.status_code == 200
    body = response.json()
    assert body["role"] == "teacher"
    assert body["assigned_courses"] == [] and body["recent_materials"] == []
    assert "ai_assistant_available" not in body  # teachers do not use the assistant


def test_admin_dashboard_counts_people_of_the_own_university(client, sessions):
    response = dashboard(client, ADMIN)
    assert response.status_code == 200
    body = response.json()
    assert body["role"] == "university_admin"
    assert body["totals"] == {"students": 120, "teachers": 14, "courses": 0}
    assert body["faculties"] == []  # UNI-01/02 (Sprint 3)
    sql, university = sessions[-1].queries[-1]
    assert "university_id = :university_id" in sql
    assert university == ADMIN.university.id  # the caller's university, from the DB


def test_each_role_gets_only_its_own_dashboard(client):
    roles = {who.role: dashboard(client, who).json()["role"] for who in (STUDENT, TEACHER, ADMIN)}
    assert roles == {
        "student": "student",
        "teacher": "teacher",
        "university_admin": "university_admin",
    }


def test_students_and_teachers_do_not_query_other_people(client, sessions):
    dashboard(client, STUDENT)
    dashboard(client, TEACHER)
    assert all(not s.queries for s in sessions)


def test_not_before_the_temporary_password_is_changed(client):
    response = dashboard(client, NEWCOMER)
    assert response.status_code == 403
    assert response.json()["code"] == "password_change_required"


def test_not_signed_in(client):
    assert client.get("/api/v1/dashboard").status_code == 401
