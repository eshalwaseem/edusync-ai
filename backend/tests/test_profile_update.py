import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.tenant import CurrentTenant, get_tenant_session
from app.db.accounts import get_account_repository
from app.main import create_app
from tests.test_auth import SECRET, SUPABASE_URL, FakeAccounts, _account, auth, make_token

STUDENT = _account(role="student")
NEWCOMER = _account(role="teacher", must_change=True)


class RecordingSession:
    """Stands in for TenantDb and records the statements it is given."""

    def __init__(self, tenant):
        self.tenant = tenant
        self.statements = []

    async def execute(self, statement, params=None):
        self.statements.append((str(statement), dict(params or {})))


@pytest.fixture
def sessions():
    return []


@pytest.fixture
def client(sessions):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    app.dependency_overrides[get_account_repository] = lambda: FakeAccounts([STUDENT, NEWCOMER])

    async def session(tenant: CurrentTenant):
        recording = RecordingSession(tenant)
        sessions.append(recording)
        return recording

    app.dependency_overrides[get_tenant_session] = session
    return TestClient(app)


def patch(client, body, who=STUDENT):
    return client.patch("/api/v1/me", json=body, headers=auth(make_token(who.id)))


def test_changing_the_name_saves_and_returns_it(client, sessions):
    response = patch(client, {"full_name": "  Ayesha Khan  "})

    assert response.status_code == 200
    assert response.json()["full_name"] == "Ayesha Khan"  # trimmed
    assert response.json()["email"] == STUDENT.email  # unchanged
    sql, params = sessions[-1].statements[-1]
    assert "set full_name = :full_name where" in sql
    assert "phone" not in sql  # only what was sent
    assert params == {"full_name": "Ayesha Khan", "user_id": STUDENT.id}


def test_changing_the_phone(client, sessions):
    response = patch(client, {"phone": "+92 300 1234567"})
    assert response.status_code == 200
    assert response.json()["phone"] == "+92 300 1234567"
    assert sessions[-1].statements[-1][1]["phone"] == "+92 300 1234567"


@pytest.mark.parametrize("empty", ["", "   ", None])
def test_an_empty_phone_removes_it(client, sessions, empty):
    response = patch(client, {"phone": empty})
    assert response.status_code == 200
    assert response.json()["phone"] is None
    assert sessions[-1].statements[-1][1]["phone"] is None


@pytest.mark.parametrize(
    "field",
    [
        {"role": "university_admin"},
        {"email": "x@dsu.edu.pk"},
        {"university": {"code": "ETU"}},
        {"university_id": "x"},
        {"status": "active"},
        {"must_change_password": False},
    ],
)
def test_role_email_university_and_other_fields_cannot_change(client, sessions, field):
    response = patch(client, {"full_name": "Someone", **field})
    assert response.status_code == 422
    assert response.json()["code"] == "validation_failed"
    assert all(not s.statements for s in sessions)  # nothing written


@pytest.mark.parametrize("name", ["", "   ", None, "x" * 101])
def test_the_name_cannot_be_empty_or_too_long(client, name):
    assert patch(client, {"full_name": name}).status_code == 422


@pytest.mark.parametrize("phone", ["abc", "12345", "+92 300 12345678901234", "0300-12a4567"])
def test_invalid_phone_numbers_are_refused(client, phone):
    assert patch(client, {"phone": phone}).status_code == 422


def test_an_empty_request_changes_nothing(client, sessions):
    response = patch(client, {})
    assert response.status_code == 200
    assert response.json()["full_name"] == STUDENT.full_name
    assert all(not s.statements for s in sessions)


def test_not_before_the_temporary_password_is_changed(client):
    response = patch(client, {"full_name": "New Name"}, who=NEWCOMER)
    assert response.status_code == 403
    assert response.json()["code"] == "password_change_required"
