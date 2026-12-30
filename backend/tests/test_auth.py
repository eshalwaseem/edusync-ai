import dataclasses
import time
import uuid

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.security import TokenVerifier
from app.db.accounts import AccountRecord, UniversityRecord, get_account_repository
from app.main import create_app
from app.rbac.roles import NO_ASSIGNMENTS

SUPABASE_URL = "https://test-project.supabase.co"
ISSUER = f"{SUPABASE_URL}/auth/v1"
SECRET = "test-jwt-secret-that-is-long-enough-for-hs256"

DSU = UniversityRecord(uuid.uuid4(), "DSU", "DHA Suffa University", "active")
ETU = UniversityRecord(uuid.uuid4(), "ETU", "eduSync Test University", "active")
SUSPENDED = UniversityRecord(uuid.uuid4(), "SUS", "Suspended University", "inactive")
DOMAINS = {"dsu.edu.pk": DSU, "etu.edusync.test": ETU, "sus.edu.pk": SUSPENDED}


def _account(role="student", status="active", university=DSU, must_change=False):
    user_id = uuid.uuid4()
    return AccountRecord(
        id=user_id,
        email=f"{role}-{user_id.hex[:6]}@dsu.edu.pk",
        full_name="Test User",
        phone=None,
        role=role,
        status=status,
        must_change_password=must_change,
        university=university,
    )


STUDENT = _account()
TEACHER = _account(role="teacher", must_change=True)
ADMIN = _account(role="university_admin")
INACTIVE = _account(status="inactive")
IN_SUSPENDED = _account(university=SUSPENDED)
ETU_STUDENT = _account(university=ETU)


class FakeAccounts:
    def __init__(self, accounts, assignments=None):
        self._accounts = {a.id: a for a in accounts}
        self._assignments = assignments or {}

    async def get_assignments(self, user_id, university_id):
        return self._assignments.get(user_id, NO_ASSIGNMENTS)

    async def get_account(self, user_id):
        return self._accounts.get(user_id)

    async def complete_password_change(self, user_id, set_password):
        # Same contract as the SQL repository: the flag clears only if set_password works.
        await set_password()
        account = self._accounts[user_id]
        self._accounts[user_id] = dataclasses.replace(account, must_change_password=False)

    async def find_active_university_by_code(self, code):
        for u in (DSU, ETU, SUSPENDED):
            if u.code == code and u.status == "active":
                return u
        return None

    async def find_active_university_by_domains(self, domains):
        for domain in domains:
            u = DOMAINS.get(domain)
            if u is not None and u.status == "active":
                return u
        return None


def make_token(sub, *, secret=SECRET, audience="authenticated", issuer=ISSUER, expires_in=3600):
    now = int(time.time())
    claims = {
        "sub": str(sub),
        "aud": audience,
        "iss": issuer,
        "iat": now,
        "exp": now + expires_in,
        "email": "someone@dsu.edu.pk",
        "role": "authenticated",
    }
    return jwt.encode(claims, secret, algorithm="HS256")


def auth(token):
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture
def client():
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    app = create_app(settings)
    fake = FakeAccounts([STUDENT, TEACHER, ADMIN, INACTIVE, IN_SUSPENDED, ETU_STUDENT])
    app.dependency_overrides[get_account_repository] = lambda: fake
    return TestClient(app)


# --- AC-AUTH-1: active user of an active university --------------------------------


@pytest.mark.parametrize(
    ("account", "role"),
    [(STUDENT, "student"), (TEACHER, "teacher"), (ADMIN, "university_admin")],
)
def test_me_returns_role_and_university(client, account, role):
    response = client.get("/api/v1/me", headers=auth(make_token(account.id)))

    assert response.status_code == 200
    body = response.json()
    assert body["id"] == str(account.id)
    assert body["role"] == role
    assert body["university"] == {"id": str(DSU.id), "code": "DSU", "name": DSU.name}
    assert body["responsibilities"] == {
        "department_head_of": [],
        "events_supervisor": False,
        "societies": [],
        "event_staff_for": [],
    }


def test_role_and_university_sent_by_the_client_are_ignored(client):
    other_university = "22222222-2222-4222-8222-222222222222"
    headers = auth(make_token(STUDENT.id)) | {
        "X-Role": "university_admin",
        "X-University-Id": other_university,
        "X-University-Code": "ETU",
    }

    response = client.get(
        "/api/v1/me",
        params={"role": "university_admin", "university_id": other_university},
        headers=headers,
    )

    assert response.status_code == 200
    body = response.json()
    assert body["role"] == "student"
    assert body["university"]["id"] == str(DSU.id)


def test_me_reports_first_login_password_change(client):
    response = client.get("/api/v1/me", headers=auth(make_token(TEACHER.id)))
    assert response.json()["must_change_password"] is True


def test_me_accepts_the_right_university_code_in_any_case(client):
    response = client.get(
        "/api/v1/me", params={"university_code": " dsu "}, headers=auth(make_token(STUDENT.id))
    )
    assert response.status_code == 200


# --- AC-AUTH-2: refused with one generic answer -------------------------------------


def _refusal(client, account_id, **params):
    response = client.get("/api/v1/me", params=params, headers=auth(make_token(account_id)))
    assert response.status_code == 403
    body = response.json()
    assert body["code"] == "access_denied"
    return {k: v for k, v in body.items() if k != "request_id"}


def test_every_refusal_looks_the_same_and_reveals_nothing(client):
    refusals = [
        _refusal(client, STUDENT.id, university_code="ETU"),  # wrong university code
        _refusal(client, ETU_STUDENT.id, university_code="DSU"),  # the other way round
        _refusal(client, INACTIVE.id),  # inactive account
        _refusal(client, IN_SUSPENDED.id),  # suspended university
        _refusal(client, uuid.uuid4()),  # signed in to Supabase but no profile
    ]
    assert all(r == refusals[0] for r in refusals)
    text = str(refusals[0])
    for secret in ("DSU", "ETU", "DHA Suffa", "eduSync Test", "inactive", "suspend"):
        assert secret not in text


def test_unknown_university_code_is_refused(client):
    _refusal(client, STUDENT.id, university_code="NOPE")


# --- AUTH-04: token verification ---------------------------------------------------


@pytest.mark.parametrize(
    "headers",
    [
        {},
        {"Authorization": "Bearer"},
        {"Authorization": "Basic abc"},
        {"Authorization": "Bearer not-a-jwt"},
        auth(make_token(STUDENT.id, secret="some-other-secret-that-is-long-enough!!")),
        auth(make_token(STUDENT.id, expires_in=-120)),
        auth(make_token(STUDENT.id, audience="anon")),
        auth(make_token(STUDENT.id, issuer="https://evil.example.com/auth/v1")),
        auth(make_token("not-a-uuid")),
    ],
    ids=[
        "missing",
        "empty",
        "not-bearer",
        "garbage",
        "wrong-signature",
        "expired",
        "wrong-audience",
        "wrong-issuer",
        "bad-subject",
    ],
)
def test_invalid_tokens_get_one_generic_401(client, headers):
    response = client.get("/api/v1/me", headers=headers)

    assert response.status_code == 401
    body = response.json()
    assert body["code"] == "unauthenticated"
    assert body["message"] == "Please sign in again."
    assert response.headers["WWW-Authenticate"] == "Bearer"


def test_tokens_signed_with_the_project_public_key_are_accepted():
    private_key = ec.generate_private_key(ec.SECP256R1())

    class StubJwks:
        def get_signing_key_from_jwt(self, token):
            return type("Key", (), {"key": private_key.public_key()})()

    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL)
    app = create_app(settings)
    app.state.token_verifier = TokenVerifier(
        audience="authenticated", issuer=ISSUER, jwks_client=StubJwks()
    )
    app.dependency_overrides[get_account_repository] = lambda: FakeAccounts([STUDENT])
    now = int(time.time())
    token = jwt.encode(
        {"sub": str(STUDENT.id), "aud": "authenticated", "iss": ISSUER, "exp": now + 600},
        private_key,
        algorithm="ES256",
        headers={"kid": "test-key"},
    )

    response = TestClient(app).get("/api/v1/me", headers=auth(token))

    assert response.status_code == 200
    assert response.json()["role"] == "student"


def test_hs256_token_is_refused_when_only_public_keys_are_configured():
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL)
    app = create_app(settings)
    app.dependency_overrides[get_account_repository] = lambda: FakeAccounts([STUDENT])

    response = TestClient(app).get("/api/v1/me", headers=auth(make_token(STUDENT.id)))

    assert response.status_code == 401


def test_protected_endpoints_answer_503_when_supabase_is_not_configured():
    app = create_app(Settings(_env_file=None))
    response = TestClient(app).get("/api/v1/me", headers=auth(make_token(STUDENT.id)))

    assert response.status_code == 503
    assert response.json()["code"] == "service_unavailable"


# --- AUTH-03: university lookup ------------------------------------------------------


@pytest.mark.parametrize(
    "params",
    [
        {"code": "DSU"},
        {"code": " dsu "},
        {"email": "se231028@dsu.edu.pk"},
        {"email": "Teacher@DSU.EDU.PK"},
        {"email": "someone@cs.dsu.edu.pk"},  # parent domain
    ],
)
def test_lookup_finds_the_university(client, params):
    response = client.get("/api/v1/universities/lookup", params=params)

    assert response.status_code == 200
    assert response.json() == {"code": "DSU", "name": "DHA Suffa University"}


def test_lookup_needs_no_token(client):
    response = client.get(
        "/api/v1/universities/lookup", params={"code": "ETU"}, headers={"Authorization": ""}
    )
    assert response.status_code == 200


def test_unknown_and_suspended_universities_look_the_same(client):
    answers = []
    for params in (
        {"code": "NOPE"},
        {"code": "SUS"},
        {"email": "a@gmail.com"},
        {"email": "a@sus.edu.pk"},
    ):
        response = client.get("/api/v1/universities/lookup", params=params)
        assert response.status_code == 404
        answers.append({k: v for k, v in response.json().items() if k != "request_id"})
    assert all(a == answers[0] for a in answers)


@pytest.mark.parametrize(
    "params",
    [{}, {"code": "DSU", "email": "a@dsu.edu.pk"}, {"email": "not-an-email"}, {"code": "  "}],
    ids=["neither", "both", "bad-email", "blank-code"],
)
def test_lookup_validates_its_input(client, params):
    response = client.get("/api/v1/universities/lookup", params=params)

    assert response.status_code == 422
    assert response.json()["code"] == "validation_failed"
