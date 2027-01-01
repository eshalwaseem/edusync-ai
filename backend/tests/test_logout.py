import uuid

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.db.accounts import get_account_repository
from app.main import create_app
from tests.test_auth import SECRET, SUPABASE_URL, FakeAccounts, _account, auth, make_token

STUDENT = _account(role="student")
SESSION = uuid.uuid4()


@pytest.fixture
def accounts():
    return FakeAccounts([STUDENT])


@pytest.fixture
def client(accounts):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    app.dependency_overrides[get_account_repository] = lambda: accounts
    return TestClient(app)


def me(client, token):
    return client.get("/api/v1/me", headers=auth(token))


def test_a_token_of_a_live_session_works(client):
    assert me(client, make_token(STUDENT.id, session_id=SESSION)).status_code == 200


def test_after_logout_the_same_token_is_refused(client, accounts):
    token = make_token(STUDENT.id, session_id=SESSION)
    assert me(client, token).status_code == 200

    accounts.ended_sessions.add(SESSION)  # Supabase deletes the session on logout
    response = me(client, token)

    assert response.status_code == 401
    assert response.json()["code"] == "unauthenticated"
    assert response.json()["message"] == "Please sign in again."


def test_ending_one_session_leaves_the_others(client, accounts):
    phone, laptop = uuid.uuid4(), uuid.uuid4()
    accounts.ended_sessions.add(phone)
    assert me(client, make_token(STUDENT.id, session_id=phone)).status_code == 401
    assert me(client, make_token(STUDENT.id, session_id=laptop)).status_code == 200


def test_every_protected_endpoint_refuses_an_ended_session(client, accounts):
    accounts.ended_sessions.add(SESSION)
    token = make_token(STUDENT.id, session_id=SESSION)
    response = client.post(
        "/api/v1/me/password",
        json={"current_password": "x", "new_password": "y"},
        headers=auth(token),
    )
    assert response.status_code == 401
