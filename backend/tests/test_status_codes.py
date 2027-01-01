import dataclasses
import uuid
from typing import Annotated

import pytest
from fastapi import APIRouter, Depends
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.tenant import CurrentTenant, not_found
from app.db.accounts import get_account_repository
from app.main import create_app
from app.rbac.permissions import Capability, Permission, require
from tests.test_auth import DSU, ETU, SECRET, SUPABASE_URL, FakeAccounts, _account, auth, make_token

STUDENT = _account(role="student", university=DSU)
ADMIN = _account(role="university_admin", university=DSU)
INACTIVE = dataclasses.replace(_account(role="student", university=DSU), status="inactive")
NEWCOMER = _account(role="teacher", university=DSU, must_change=True)
ENDED_SESSION = uuid.uuid4()

DSU_RECORD, ETU_RECORD = uuid.uuid4(), uuid.uuid4()
RECORDS = {DSU_RECORD: DSU.id, ETU_RECORD: ETU.id}


def _stand_in_router() -> APIRouter:
    router = APIRouter()

    @router.get("/api/v1/test-status/records/{record_id}")
    async def read_record(
        record_id: uuid.UUID,
        permission: Annotated[Permission, Depends(require(Capability.VIEW_COURSES))],
        tenant: CurrentTenant,
    ):
        owner = RECORDS.get(record_id)
        if owner is None:
            raise not_found()
        tenant.ensure_same_university(owner)
        return {"id": str(record_id)}

    return router


@pytest.fixture
def accounts():
    fake = FakeAccounts([STUDENT, ADMIN, INACTIVE, NEWCOMER])
    fake.ended_sessions.add(ENDED_SESSION)
    return fake


@pytest.fixture
def client(accounts):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    app.include_router(_stand_in_router())
    app.dependency_overrides[get_account_repository] = lambda: accounts
    return TestClient(app)


def bearer(account, **claims):
    return auth(make_token(account.id, **claims))


@pytest.mark.parametrize(
    "headers",
    [
        {},
        {"Authorization": "Bearer "},
        {"Authorization": "Basic dXNlcjpwYXNz"},
        {"Authorization": "Bearer not.a.token"},
        "expired",
        "forged",
        "ended_session",
    ],
    ids=["missing", "empty", "wrong scheme", "malformed", "expired", "forged", "after logout"],
)
def test_401_when_the_credentials_do_not_prove_who_is_calling(client, headers):
    if headers == "expired":
        headers = bearer(STUDENT, expires_in=-3600)
    elif headers == "forged":
        headers = bearer(STUDENT, secret="someone-else-s-secret-that-is-long-enough")
    elif headers == "ended_session":
        headers = bearer(STUDENT, session_id=ENDED_SESSION)

    response = client.get("/api/v1/me", headers=headers)

    assert response.status_code == 401
    assert response.json()["code"] == "unauthenticated"
    assert response.headers["WWW-Authenticate"] == "Bearer"


def test_all_401s_look_the_same(client):
    """Never says which check failed."""
    bodies = [
        client.get("/api/v1/me").json(),
        client.get("/api/v1/me", headers=bearer(STUDENT, expires_in=-3600)).json(),
        client.get("/api/v1/me", headers={"Authorization": "Bearer x.y.z"}).json(),
    ]
    assert len({(b["code"], b["message"]) for b in bodies}) == 1


@pytest.mark.parametrize(
    ("who", "path", "code"),
    [
        (_account(role="student"), "/api/v1/me", "access_denied"),  # no profile in the DB
        (INACTIVE, "/api/v1/me", "access_denied"),
        (NEWCOMER, "/api/v1/university/sign-in-policy", "password_change_required"),
        (STUDENT, "/api/v1/university/sign-in-policy", "forbidden"),  # role not permitted
    ],
    ids=["no profile", "deactivated", "temporary password", "role not permitted"],
)
def test_403_when_signed_in_but_not_allowed(client, who, path, code):
    response = client.get(path, headers=bearer(who))
    assert response.status_code == 403
    assert response.json()["code"] == code


def test_a_deactivated_user_is_refused_on_the_next_request(client, accounts):
    token = bearer(STUDENT)
    assert client.get("/api/v1/me", headers=token).status_code == 200

    accounts._accounts[STUDENT.id] = dataclasses.replace(STUDENT, status="inactive")

    response = client.get("/api/v1/me", headers=token)  # same, still valid token
    assert response.status_code == 403
    assert response.json()["code"] == "access_denied"


def test_a_suspended_university_is_refused_on_the_next_request(client, accounts):
    token = bearer(ADMIN)
    assert client.get("/api/v1/me", headers=token).status_code == 200

    suspended = dataclasses.replace(ADMIN.university, status="inactive")
    accounts._accounts[ADMIN.id] = dataclasses.replace(ADMIN, university=suspended)

    assert client.get("/api/v1/me", headers=token).status_code == 403


def test_own_universitys_record_is_returned(client):
    response = client.get(f"/api/v1/test-status/records/{DSU_RECORD}", headers=bearer(STUDENT))
    assert response.status_code == 200


def test_another_universitys_record_looks_exactly_like_a_missing_one(client):
    other = client.get(f"/api/v1/test-status/records/{ETU_RECORD}", headers=bearer(STUDENT))
    missing = client.get(f"/api/v1/test-status/records/{uuid.uuid4()}", headers=bearer(STUDENT))

    assert other.status_code == missing.status_code == 404

    def strip(body):
        return {k: v for k, v in body.items() if k != "request_id"}

    assert strip(other.json()) == strip(missing.json())  # identical answers
    assert other.json()["code"] == "not_found"


@pytest.mark.parametrize(
    "path",
    ["/api/v1/no-such-endpoint", "/api/v1/universities/lookup?code=NOPE"],
    ids=["unknown route", "unknown university"],
)
def test_404_for_what_does_not_exist(client, path):
    response = client.get(path, headers=bearer(STUDENT))
    assert response.status_code == 404
    assert response.json()["code"] == "not_found"


def test_a_suspended_university_at_lookup_looks_like_an_unknown_one(client):
    suspended = client.get("/api/v1/universities/lookup?code=SUS")
    unknown = client.get("/api/v1/universities/lookup?code=NOPE")
    assert suspended.status_code == unknown.status_code == 404
    assert suspended.json()["message"] == unknown.json()["message"]


def test_not_signed_in_comes_before_everything_else(client):
    assert client.get(f"/api/v1/test-status/records/{ETU_RECORD}").status_code == 401


def test_a_refused_role_gets_403_before_the_record_is_looked_up(client):
    response = client.get("/api/v1/university/sign-in-policy", headers=bearer(STUDENT))
    assert response.status_code == 403
