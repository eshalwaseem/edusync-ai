"""AUTH-T1 and AUTH-T3 (AC-AUTH-1 to 3, AC-TEN-2, AC-TEN-3): signing in the way the app does.

Uses the two universities of supabase/seed.sql on a real database. Only Supabase Auth is
replaced. Skipped unless TEST_SUPABASE_DATABASE_URL is set. Each test removes what it created.
"""

import asyncio
import os
import time
import uuid

import asyncpg
import jwt
import pytest
from fastapi.testclient import TestClient

from app.auth.supabase_auth import Session, get_supabase_auth
from app.cli import university_status
from app.core.config import Settings
from app.db.database import Database
from app.main import create_app
from app.provisioning.models import ProvisioningError
from app.provisioning.service import generate_temporary_password, provision_university
from app.provisioning.store import SqlProvisioningStore
from tests.auth_fakes import FakeSupabaseAuth
from tests.test_provisioning_db import AuthUsersTable, _provision_and_cleanup, make_request

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL")
JWT_SECRET = "university-sign-in-test-secret-at-least-32"
DOMAINS = {"DSU": "dsu.edu.pk", "ETU": "etu.edusync.test"}

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")


def sql(statement, *args):
    async def run():
        conn = await asyncpg.connect(DB_URL, timeout=5)
        try:
            return await conn.fetch(statement, *args)
        finally:
            await conn.close()

    return asyncio.run(run())


class SignedSessions(FakeSupabaseAuth):
    """Supabase Auth that stores a session and signs a real access token for it."""

    async def sign_in(self, email, password):
        await super().sign_in(email, password)
        user_id, session_id = self.logins[email][0], uuid.uuid4()
        conn = await asyncpg.connect(DB_URL, timeout=5)
        try:
            await conn.execute(
                "insert into auth.sessions (id, user_id) values ($1, $2)", session_id, user_id
            )
        finally:
            await conn.close()
        claims = {
            "sub": str(user_id),
            "aud": "authenticated",
            "exp": int(time.time()) + 300,
            "session_id": str(session_id),
        }
        token = jwt.encode(claims, JWT_SECRET, algorithm="HS256")
        return Session(access_token=token, refresh_token="unused", expires_in=300)


@pytest.fixture
def supabase():
    return SignedSessions()


@pytest.fixture
def settings():
    return Settings(_env_file=None, database_url=DB_URL, supabase_jwt_secret=JWT_SECRET)


@pytest.fixture
def client(supabase, settings):
    app = create_app(settings)
    app.dependency_overrides[get_supabase_auth] = lambda: supabase
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture
def new_user(supabase):
    """Creates an account at a seeded university; returns its email and password."""
    created, emails = [], []

    def create(code, role="student", status="active"):
        user_id, password = uuid.uuid4(), generate_temporary_password()
        email = f"auth-t-{user_id.hex[:10]}@{DOMAINS[code]}"
        created.append(user_id)
        emails.append(email)
        sql("insert into auth.users (id) values ($1)", user_id)
        sql(
            "insert into public.profiles "
            "(id, university_id, email, full_name, role, status, must_change_password) "
            "select $1, id, $2, 'Sign-in Test', $3, $4, false "
            "from public.universities where code = $5",
            user_id,
            email,
            role,
            status,
            code,
        )
        supabase.logins[email] = (user_id, password)
        return email, password

    yield create
    sql("delete from auth_guard.sign_in_failures where email = any($1)", emails)
    sql("delete from public.profiles where id = any($1)", created)
    sql("delete from auth.users where id = any($1)", created)


@pytest.fixture
def suspend_etu(settings):
    """Suspends the seeded ETU, and always reactivates it."""

    def change(action):
        assert university_status.main([action, "--code", "ETU"], settings) == 0

    yield change
    change("reactivate")


def bearer(token):
    return {"Authorization": f"Bearer {token}"}


def get_session(client, email, password):
    return client.post(
        "/api/v1/auth/sign-in",
        json={"email": email, "password": password},
        headers={"X-Device-Id": uuid.uuid4().hex},
    )


def app_sign_in(client, email, password, code=None):
    """The app's three steps. Returns the answer that decides, and the token if there is one."""
    if code is None:
        lookup = client.get("/api/v1/universities/lookup", params={"email": email})
        if lookup.status_code != 200:
            return lookup, None
        code = lookup.json()["code"]
    session = get_session(client, email, password)
    if session.status_code != 200:
        return session, None
    token = session.json()["access_token"]
    return client.get("/api/v1/me", params={"university_code": code}, headers=bearer(token)), token


def content(response):
    return {k: v for k, v in response.json().items() if k != "request_id"}


def assert_reveals_no_university(response):
    for name in ("DSU", "ETU", "DHA Suffa", "eduSync Test", "inactive", "suspend"):
        assert name.lower() not in response.text.lower()


# --- AC-AUTH-1, AC-AUTH-2 -------------------------------------------------------------------


@pytest.mark.parametrize("code", ["DSU", "ETU"])
@pytest.mark.parametrize("typed", [True, False], ids=["typed code", "from the email domain"])
@pytest.mark.parametrize("role", ["student", "teacher", "university_admin"])
def test_sign_in_under_the_right_university(client, new_user, code, typed, role):
    email, password = new_user(code, role=role)

    response, token = app_sign_in(client, email, password, code if typed else None)

    assert response.status_code == 200
    assert response.json()["role"] == role
    assert response.json()["university"]["code"] == code
    assert client.get("/api/v1/dashboard", headers=bearer(token)).status_code == 200


def test_every_refusal_is_the_same_and_reveals_no_university(client, new_user, suspend_etu):
    dsu_user, etu_user = new_user("DSU"), new_user("ETU")
    inactive = new_user("DSU", status="inactive")

    refusals = [
        app_sign_in(client, *dsu_user, code="ETU")[0],
        app_sign_in(client, *etu_user, code="DSU")[0],
        app_sign_in(client, *dsu_user, code="NOPE")[0],
        app_sign_in(client, *inactive)[0],
    ]
    suspend_etu("suspend")
    refusals.append(app_sign_in(client, *etu_user, code="ETU")[0])

    for refusal in refusals:
        assert refusal.status_code == 403
        assert refusal.json()["code"] == "access_denied"
        assert content(refusal) == content(refusals[0])
        assert_reveals_no_university(refusal)


def test_the_domain_of_another_university_does_not_sign_in(client, supabase, new_user):
    """A DSU password with the same name at ETU: the answer is that of any wrong password."""
    email, password = new_user("DSU")
    wrong_domain = email.replace(DOMAINS["DSU"], DOMAINS["ETU"])

    try:
        refused, token = app_sign_in(client, wrong_domain, password)
        wrong_password, _ = app_sign_in(client, email, generate_temporary_password())
    finally:
        sql("delete from auth_guard.sign_in_failures where email = $1", wrong_domain)

    assert token is None
    assert refused.status_code == 401
    assert content(refused) == content(wrong_password)
    assert_reveals_no_university(refused)


@pytest.mark.parametrize("who", ["inactive", "suspended"])
def test_a_refused_account_gets_nothing_with_its_session(client, new_user, suspend_etu, who):
    """The password is right, so Supabase opens a session. It must be worth nothing."""
    user = new_user("ETU", role="university_admin", status="active")
    if who == "suspended":
        suspend_etu("suspend")
    else:
        sql("update public.profiles set status = 'inactive' where email = $1", user[0])

    token = get_session(client, *user).json()["access_token"]

    for method, path, body in (
        ("GET", "/api/v1/me", None),
        ("PATCH", "/api/v1/me", {"full_name": "Changed"}),
        ("GET", "/api/v1/dashboard", None),
        ("GET", "/api/v1/university/sign-in-policy", None),
        ("PUT", "/api/v1/university/sign-in-policy", {"max_failed_attempts": 9, "lock_minutes": 9}),
    ):
        response = client.request(method, path, json=body, headers=bearer(token))
        assert response.status_code == 403, (method, path)
        assert response.json()["code"] == "access_denied"
    assert sql("select full_name from public.profiles where email = $1", user[0])[0][0] != "Changed"


# --- AC-TEN-3 -------------------------------------------------------------------------------


def test_suspending_stops_only_that_university_until_it_is_reactivated(
    client, new_user, suspend_etu
):
    etu_user, dsu_user = new_user("ETU"), new_user("DSU")
    _, old_token = app_sign_in(client, *etu_user)
    assert old_token is not None

    suspend_etu("suspend")
    by_domain, _ = app_sign_in(client, *etu_user)
    unknown = client.get("/api/v1/universities/lookup", params={"code": "NOPE"})
    assert by_domain.status_code == 404
    assert content(by_domain) == content(unknown)
    assert client.get("/api/v1/dashboard", headers=bearer(old_token)).status_code == 403
    assert app_sign_in(client, *dsu_user)[0].status_code == 200

    suspend_etu("reactivate")
    assert client.get("/api/v1/dashboard", headers=bearer(old_token)).status_code == 200
    assert app_sign_in(client, *etu_user)[0].status_code == 200


# --- AC-AUTH-5, AC-AUTH-6 -------------------------------------------------------------------


def test_after_logout_the_token_is_refused_and_a_new_sign_in_works(client, new_user):
    user = new_user("DSU")
    _, token = app_sign_in(client, *user)
    session_id = jwt.decode(token, options={"verify_signature": False})["session_id"]

    sql("delete from auth.sessions where id = $1", uuid.UUID(session_id))

    assert client.get("/api/v1/me", headers=bearer(token)).status_code == 401
    assert app_sign_in(client, *user)[0].status_code == 200


def test_an_administrator_cannot_write_to_another_university(client, new_user):
    _, token = app_sign_in(client, *new_user("DSU", role="university_admin"))
    etu = "(select id from public.universities where code = 'ETU')"
    dsu = "(select id from public.universities where code = 'DSU')"
    read = "select max_failed_attempts, lock_minutes from public.university_sign_in_policies "
    etu_before = sql(read + f"where university_id = {etu}")
    dsu_before = sql(read + f"where university_id = {dsu}")
    etu_id = str(sql(f"select {etu}")[0][0])
    policy = {"max_failed_attempts": 7, "lock_minutes": 21}
    path = "/api/v1/university/sign-in-policy"

    try:
        in_body = client.put(path, json=policy | {"university_id": etu_id}, headers=bearer(token))
        in_headers = client.put(
            path,
            params={"university_id": etu_id},
            json=policy,
            headers=bearer(token) | {"X-University-Id": etu_id, "X-University-Code": "ETU"},
        )
        etu_after = sql(read + f"where university_id = {etu}")
        dsu_after = sql(read + f"where university_id = {dsu}")
    finally:
        sql(f"delete from public.university_sign_in_policies where university_id = {dsu}")
        for row in dsu_before:
            sql(
                "insert into public.university_sign_in_policies "
                f"(university_id, max_failed_attempts, lock_minutes) values ({dsu}, $1, $2)",
                *row,
            )

    assert in_body.status_code == 422
    assert in_headers.status_code == 200
    assert etu_after == etu_before
    assert [tuple(row) for row in dsu_after] == [(7, 21)]


# --- AC-AUTH-3, AC-TEN-2 --------------------------------------------------------------------


def test_a_new_university_s_administrator_signs_in_and_replaces_the_password(client, supabase):
    def check(result):
        email = result.admin_email
        supabase.logins[email] = (result.admin_user_id, result.temporary_password)
        new_password = generate_temporary_password()

        first, token = app_sign_in(client, email, result.temporary_password)
        assert first.status_code == 200
        assert first.json()["university"]["code"] == "TSTU"
        assert first.json()["role"] == "university_admin"
        assert first.json()["must_change_password"] is True
        blocked = client.get("/api/v1/dashboard", headers=bearer(token))
        assert blocked.status_code == 403
        assert blocked.json()["code"] == "password_change_required"

        changed = client.post(
            "/api/v1/me/password",
            json={"current_password": result.temporary_password, "new_password": new_password},
            headers=bearer(token),
        )
        assert changed.status_code == 204

        assert get_session(client, email, result.temporary_password).status_code == 401
        again, token = app_sign_in(client, email, new_password)
        assert again.json()["must_change_password"] is False
        assert client.get("/api/v1/dashboard", headers=bearer(token)).status_code == 200

    try:
        asyncio.run(_provision_and_cleanup(make_request(), check))
    finally:
        sql("delete from auth_guard.sign_in_failures where email = $1", make_request().admin_email)


@pytest.mark.parametrize(
    ("clash", "field"),
    [({"name": "EDUSYNC test university"}, "name"), ({"code": "etu"}, "code")],
    ids=["name", "code"],
)
def test_a_duplicate_university_creates_no_login(settings, clash, field):
    async def run():
        db = Database(settings.async_database_url)
        auth = AuthUsersTable(db)
        try:
            async with db.sessionmaker() as session:
                with pytest.raises(ProvisioningError) as refused:
                    await provision_university(
                        make_request(**clash), auth, SqlProvisioningStore(session)
                    )
            return refused.value, auth.created
        finally:
            await db.dispose()

    error, created = asyncio.run(run())
    assert (error.code, error.field) == ("duplicate", field)
    assert created == []
    assert sql("select count(*) from public.universities where code = 'TSTU'")[0][0] == 0
