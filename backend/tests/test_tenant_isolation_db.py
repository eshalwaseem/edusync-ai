import asyncio
import os
import time
import uuid

import jwt
import pytest
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine

from app.core.config import Settings
from app.main import create_app

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL")
JWT_SECRET = "tenant-isolation-test-secret-at-least-32-chars"

DSU_ID = uuid.UUID("11111111-1111-4111-8111-111111111111")
ETU_ID = uuid.UUID("22222222-2222-4222-8222-222222222222")

ENDPOINT_ISOLATION = {
    ("GET", "/api/v1/health"): "public, returns no university data",
    ("GET", "/api/v1/universities/lookup"): "public, returns only code and name (FR-002)",
    ("GET", "/api/v1/me"): "test_me_returns_only_own_university, "
    "test_me_refuses_other_university_code",
    ("POST", "/api/v1/auth/sign-in"): "public, returns only the caller's own Supabase session "
    "and no university data (tests/test_sign_in.py)",
    ("POST", "/api/v1/me/password"): "changes only the caller's own login, taken from the token "
    "(test_password_change_touches_only_the_callers_account)",
    ("PATCH", "/api/v1/me"): "test_profile_update_db.py: "
    "test_the_api_saves_the_callers_name_and_phone_only, "
    "test_the_database_refuses_another_users_row",
    ("GET", "/api/v1/dashboard"): "test_dashboard_db.py: "
    "test_admin_totals_are_of_the_own_university_only",
    ("GET", "/api/v1/university/sign-in-policy"): "test_sign_in_policy_db.py: "
    "test_saving_changes_only_the_callers_university, "
    "test_row_level_security_hides_other_universities",
    ("PUT", "/api/v1/university/sign-in-policy"): "test_sign_in_policy_db.py: "
    "test_saving_changes_only_the_callers_university",
}

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")


def _sql(statements: list[tuple[str, dict]]) -> list:
    """Run statements in one transaction (test setup only); rows of the last one."""

    async def run() -> list:
        engine = create_async_engine(
            Settings(_env_file=None, database_url=DB_URL).async_database_url
        )
        try:
            async with engine.begin() as conn:
                result = None
                for sql, params in statements:
                    result = await conn.execute(text(sql), params)
                return list(result) if result is not None and result.returns_rows else []
        finally:
            await engine.dispose()

    return asyncio.run(run())


@pytest.fixture(scope="module")
def users():
    """One student at DSU and one at ETU (universities from seed.sql)."""
    created = {"DSU": uuid.uuid4(), "ETU": uuid.uuid4()}
    statements = []
    for code, university_id, domain in (
        ("DSU", DSU_ID, "dsu.edu.pk"),
        ("ETU", ETU_ID, "etu.edusync.test"),
    ):
        user_id = created[code]
        statements += [
            ("insert into auth.users (id) values (:id)", {"id": user_id}),
            (
                "insert into public.profiles (id, university_id, email, full_name, role) "
                "values (:id, :uni, :email, 'Isolation Test', 'student')",
                {"id": user_id, "uni": university_id, "email": f"iso-{user_id.hex[:8]}@{domain}"},
            ),
        ]
    _sql(statements)
    yield created
    _sql([("delete from auth.users where id = any(:ids)", {"ids": list(created.values())})])


@pytest.fixture(scope="module")
def client():
    settings = Settings(
        _env_file=None,
        database_url=DB_URL,
        supabase_jwt_secret=JWT_SECRET,
    )
    with TestClient(create_app(settings)) as test_client:
        yield test_client


def _token(user_id: uuid.UUID) -> dict[str, str]:
    claims = {"sub": str(user_id), "aud": "authenticated", "exp": int(time.time()) + 300}
    return {"Authorization": f"Bearer {jwt.encode(claims, JWT_SECRET, algorithm='HS256')}"}


def test_schema_follows_tenant_rules():
    assert _sql([("select * from public.tenant_schema_violations()", {})]) == []


def test_every_endpoint_has_an_isolation_test(client):
    routes = {
        (method, route.path)
        for route in client.app.routes
        if isinstance(route, APIRoute) and route.path.startswith("/api/v1/")
        for method in route.methods
    }
    missing = routes - set(ENDPOINT_ISOLATION)
    assert not missing, f"Add an isolation test and list these in ENDPOINT_ISOLATION: {missing}"


@pytest.mark.parametrize(("own", "other"), [("DSU", "ETU"), ("ETU", "DSU")])
def test_me_returns_only_own_university(client, users, own, other):
    response = client.get("/api/v1/me", headers=_token(users[own]))

    assert response.status_code == 200
    body = response.json()
    assert body["id"] == str(users[own])
    assert body["university"]["code"] == own
    assert str(users[other]) not in response.text
    assert other not in (body["university"]["code"], body["university"]["name"])


def test_me_refuses_other_university_code(client, users):
    response = client.get(
        "/api/v1/me", params={"university_code": "DSU"}, headers=_token(users["ETU"])
    )

    assert response.status_code == 403
    assert response.json()["code"] == "access_denied"
