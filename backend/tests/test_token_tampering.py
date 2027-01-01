"""AUTH-T2 (AC-AUTH-6): altered tokens, and role or university values sent by the client."""

import base64
import json
import re
import time
import uuid

import jwt
import pytest
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from app.auth.lockout import get_lockout_store
from app.auth.supabase_auth import get_supabase_auth
from app.core.config import Settings
from app.core.tenant import CurrentTenant, get_tenant_session
from app.db.accounts import get_account_repository
from app.main import create_app
from tests.auth_fakes import FakeSupabaseAuth, MemoryLockoutStore
from tests.test_access import PUBLIC_ROUTES
from tests.test_auth import (
    DSU,
    ETU,
    ISSUER,
    SECRET,
    SUPABASE_URL,
    FakeAccounts,
    _account,
    auth,
    make_token,
)
from tests.test_profile_update import RecordingSession

STUDENT = _account(role="student")
ADMIN = _account(role="university_admin")


@pytest.fixture
def supabase():
    return FakeSupabaseAuth()


@pytest.fixture
def sessions():
    return []


@pytest.fixture
def client(supabase, sessions):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )

    async def session(tenant: CurrentTenant):
        sessions.append(RecordingSession(tenant))
        return sessions[-1]

    app.dependency_overrides[get_account_repository] = lambda: FakeAccounts([STUDENT, ADMIN])
    app.dependency_overrides[get_supabase_auth] = lambda: supabase
    app.dependency_overrides[get_lockout_store] = lambda: MemoryLockoutStore()
    app.dependency_overrides[get_tenant_session] = session
    return TestClient(app)


def _encode(part: dict) -> str:
    return base64.urlsafe_b64encode(json.dumps(part).encode()).rstrip(b"=").decode()


def _decode(part: str) -> dict:
    return json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))


def with_claims(token: str, **changes) -> str:
    """The same token with other claims and its original, now wrong, signature."""
    header, payload, signature = token.split(".")
    return ".".join([header, _encode(_decode(payload) | changes), signature])


def unsigned(user_id, alg="none") -> str:
    payload = make_token(user_id).split(".")[1]
    return f"{_encode({'alg': alg, 'typ': 'JWT'})}.{payload}."


def without_claim(name: str) -> str:
    claims = {
        "sub": str(STUDENT.id),
        "aud": "authenticated",
        "iss": ISSUER,
        "exp": int(time.time()) + 600,
    }
    del claims[name]
    return jwt.encode(claims, SECRET, algorithm="HS256")


def refused_fields(response) -> list[str]:
    assert response.status_code == 422
    return [item["field"] for item in response.json()["details"]["fields"]]


def assert_generic_401(response):
    assert response.status_code == 401
    body = response.json()
    assert (body["code"], body["message"], body["details"]) == (
        "unauthenticated",
        "Please sign in again.",
        None,
    )


@pytest.mark.parametrize(
    "token",
    [
        with_claims(make_token(STUDENT.id), sub=str(ADMIN.id)),
        with_claims(make_token(STUDENT.id, expires_in=-3600), exp=int(time.time()) + 3600),
        unsigned(ADMIN.id),
        unsigned(ADMIN.id, alg="None"),
        unsigned(ADMIN.id, alg="HS256"),
        without_claim("exp"),
        without_claim("sub"),
        without_claim("aud"),
    ],
    ids=[
        "another user",
        "later expiry",
        "alg none",
        "alg None",
        "signature removed",
        "no expiry",
        "no subject",
        "no audience",
    ],
)
def test_an_altered_token_is_refused(client, token):
    assert_generic_401(client.get("/api/v1/me", headers=auth(token)))


def _protected_routes():
    app = create_app(Settings(_env_file=None))
    return sorted(
        (method, route.path)
        for route in app.routes
        if isinstance(route, APIRoute) and route.path not in PUBLIC_ROUTES
        for method in route.methods
    )


@pytest.mark.parametrize("token", ["missing", "expired", "altered"])
@pytest.mark.parametrize(("method", "path"), _protected_routes())
def test_every_protected_endpoint_refuses_a_bad_token(client, sessions, method, path, token):
    headers = {
        "missing": {},
        "expired": auth(make_token(ADMIN.id, expires_in=-3600)),
        "altered": auth(with_claims(make_token(STUDENT.id), sub=str(ADMIN.id))),
    }[token]
    url = re.sub(r"\{[^}]+\}", str(uuid.uuid4()), path)

    assert_generic_401(client.request(method, url, headers=headers))
    assert sessions == []  # no university data was opened


# --- role and university come from the database ---------------------------------------------

CLAIMED = {"role": "university_admin", "university_id": str(ETU.id), "university_code": "ETU"}


def test_a_university_written_into_a_valid_token_is_ignored(client):
    claims = {
        "sub": str(STUDENT.id),
        "aud": "authenticated",
        "iss": ISSUER,
        "exp": int(time.time()) + 600,
        **CLAIMED,
        "app_metadata": CLAIMED,
        "user_metadata": CLAIMED,
    }
    body = client.get(
        "/api/v1/me", headers=auth(jwt.encode(claims, SECRET, algorithm="HS256"))
    ).json()

    assert body["role"] == "student"
    assert body["university"] == {"id": str(DSU.id), "code": "DSU", "name": DSU.name}


@pytest.mark.parametrize("field", CLAIMED)
def test_sign_in_refuses_a_role_or_university_in_the_body(client, supabase, field):
    response = client.post(
        "/api/v1/auth/sign-in",
        json={"email": STUDENT.email, "password": "any", field: CLAIMED[field]},
    )
    assert refused_fields(response) == [field]
    assert supabase.sign_in_calls == []


@pytest.mark.parametrize("field", CLAIMED)
def test_password_change_refuses_a_role_or_university_in_the_body(client, supabase, field):
    response = client.post(
        "/api/v1/me/password",
        json={"current_password": "any", "new_password": "Any-Password-1", field: CLAIMED[field]},
        headers=auth(make_token(STUDENT.id)),
    )
    assert refused_fields(response) == [field]
    assert supabase.sign_in_calls == supabase.password_sets == []


def test_headers_cannot_move_a_write_to_another_university(client, sessions):
    response = client.patch(
        "/api/v1/me",
        json={"full_name": "New Name"},
        headers=auth(make_token(STUDENT.id))
        | {
            "X-Role": "university_admin",
            "X-University-Id": str(ETU.id),
            "X-University-Code": "ETU",
        },
    )
    assert response.status_code == 200
    assert response.json()["role"] == "student"
    assert sessions[-1].tenant.university_id == DSU.id


def test_a_role_header_does_not_open_an_administrator_endpoint(client):
    response = client.get(
        "/api/v1/university/sign-in-policy",
        params={"role": "university_admin"},
        headers=auth(make_token(STUDENT.id)) | {"X-Role": "university_admin"},
    )
    assert response.status_code == 403
    assert response.json()["code"] == "forbidden"
