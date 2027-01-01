import asyncio
import os
import time
import uuid

import jwt
import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app

DB_URL = os.getenv("TEST_DATABASE_URL")
SECRET = "test-jwt-secret-that-is-long-enough-for-hs256"
SUPABASE_URL = "https://test-project.supabase.co"

pytestmark = pytest.mark.skipif(
    not DB_URL, reason="set TEST_DATABASE_URL to run against a real PostgreSQL"
)

UNI_A = uuid.uuid4()
UNI_B = uuid.uuid4()
ACTIVE_USER = uuid.uuid4()
INACTIVE_USER = uuid.uuid4()
SUSPENDED_UNI_USER = uuid.uuid4()


async def _run(statements):
    import asyncpg

    conn = await asyncpg.connect(DB_URL)
    try:
        has_schema = await conn.fetchval("select to_regclass('public.profiles') is not null")
        if not has_schema:
            return False
        for sql, *args in statements:
            await conn.execute(sql, *args)
        return True
    finally:
        await conn.close()


SETUP = [
    (
        "insert into public.universities (id, name, code, country, domain, status) values "
        "($1, 'CI University A', 'ZTA', 'PK', 'a.edusync-ci.test', 'active'), "
        "($2, 'CI University B', 'ZTB', 'PK', 'b.edusync-ci.test', 'inactive')",
        UNI_A,
        UNI_B,
    ),
    (
        "insert into public.university_domains (domain, university_id) values "
        "('a.edusync-ci.test', $1), ('b.edusync-ci.test', $2)",
        UNI_A,
        UNI_B,
    ),
    (
        "insert into auth.users (id) values ($1), ($2), ($3)",
        ACTIVE_USER,
        INACTIVE_USER,
        SUSPENDED_UNI_USER,
    ),
    (
        "insert into public.profiles (id, university_id, email, full_name, role, status, "
        "must_change_password) values "
        "($1, $4, 'active@a.edusync-ci.test', 'Active Student', 'student', 'active', false), "
        "($2, $4, 'inactive@a.edusync-ci.test', 'Inactive Student', 'student', 'inactive', false), "
        "($3, $5, 'user@b.edusync-ci.test', 'Suspended Uni User', 'teacher', 'active', true)",
        ACTIVE_USER,
        INACTIVE_USER,
        SUSPENDED_UNI_USER,
        UNI_A,
        UNI_B,
    ),
]

TEARDOWN = [
    (
        "delete from auth.users where id in "
        "(select id from public.profiles where email like '%.edusync-ci.test')",
    ),
    ("delete from public.universities where code in ('ZTA', 'ZTB')",),
]


@pytest.fixture(scope="module")
def client():
    asyncio.run(_run(TEARDOWN))
    if not asyncio.run(_run(SETUP)):
        pytest.skip("TEST_DATABASE_URL has no S1-10 schema (public.profiles)")
    settings = Settings(
        _env_file=None,
        database_url=DB_URL,
        supabase_url=SUPABASE_URL,
        supabase_jwt_secret=SECRET,
    )
    with TestClient(create_app(settings)) as test_client:
        yield test_client
    asyncio.run(_run(TEARDOWN))


def _token(user_id, session_id=None):
    now = int(time.time())
    claims = {
        "sub": str(user_id),
        "aud": "authenticated",
        "iss": f"{SUPABASE_URL}/auth/v1",
        "exp": now + 600,
    }
    if session_id is not None:
        claims["session_id"] = str(session_id)
    return {"Authorization": "Bearer " + jwt.encode(claims, SECRET, algorithm="HS256")}


def test_active_user_gets_profile_from_database(client):
    response = client.get(
        "/api/v1/me", params={"university_code": "zta"}, headers=_token(ACTIVE_USER)
    )

    assert response.status_code == 200
    body = response.json()
    assert body["role"] == "student"
    assert body["university"]["code"] == "ZTA"


@pytest.mark.parametrize(
    ("user_id", "params"),
    [
        (ACTIVE_USER, {"university_code": "ZTB"}),
        (INACTIVE_USER, {}),
        (SUSPENDED_UNI_USER, {}),
        (uuid.uuid4(), {}),
    ],
    ids=["wrong-university", "inactive-account", "suspended-university", "no-profile"],
)
def test_refusals_from_database(client, user_id, params):
    response = client.get("/api/v1/me", params=params, headers=_token(user_id))

    assert response.status_code == 403
    assert response.json()["code"] == "access_denied"


def test_lookup_from_database(client):
    by_code = client.get("/api/v1/universities/lookup", params={"code": "ZTA"})
    by_email = client.get("/api/v1/universities/lookup", params={"email": "x@cs.a.edusync-ci.test"})
    suspended = client.get("/api/v1/universities/lookup", params={"code": "ZTB"})

    assert by_code.json() == {"code": "ZTA", "name": "CI University A"}
    assert by_email.json() == {"code": "ZTA", "name": "CI University A"}
    assert suspended.status_code == 404


def test_token_stops_working_when_its_session_is_deleted(client):
    session = uuid.uuid4()
    asyncio.run(
        _run([("insert into auth.sessions (id, user_id) values ($1, $2)", session, ACTIVE_USER)])
    )
    assert client.get("/api/v1/me", headers=_token(ACTIVE_USER, session)).status_code == 200

    asyncio.run(_run([("delete from auth.sessions where id = $1", session)]))
    response = client.get("/api/v1/me", headers=_token(ACTIVE_USER, session))
    assert response.status_code == 401
    assert response.json()["code"] == "unauthenticated"


def test_a_session_past_its_end_time_is_refused(client):
    session = uuid.uuid4()
    asyncio.run(
        _run(
            [
                (
                    "insert into auth.sessions (id, user_id, not_after) "
                    "values ($1, $2, now() - interval '1 minute')",
                    session,
                    ACTIVE_USER,
                )
            ]
        )
    )
    assert client.get("/api/v1/me", headers=_token(ACTIVE_USER, session)).status_code == 401


def test_a_session_of_another_user_does_not_count(client):
    session = uuid.uuid4()
    asyncio.run(
        _run([("insert into auth.sessions (id, user_id) values ($1, $2)", session, INACTIVE_USER)])
    )
    assert client.get("/api/v1/me", headers=_token(ACTIVE_USER, session)).status_code == 401


def test_role_and_status_changes_apply_on_the_next_request(client):
    token = _token(ACTIVE_USER)
    assert client.get("/api/v1/me", headers=token).json()["role"] == "student"

    asyncio.run(_run([("update public.profiles set role = 'teacher' where id = $1", ACTIVE_USER)]))
    assert client.get("/api/v1/me", headers=token).json()["role"] == "teacher"

    asyncio.run(
        _run([("update public.profiles set status = 'inactive' where id = $1", ACTIVE_USER)])
    )
    assert client.get("/api/v1/me", headers=token).status_code == 403

    asyncio.run(
        _run(
            [
                (
                    "update public.profiles set status = 'active', role = 'student' where id = $1",
                    ACTIVE_USER,
                )
            ]
        )
    )
    assert client.get("/api/v1/me", headers=token).json()["role"] == "student"
