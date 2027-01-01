import asyncio
import json
import uuid

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.exc import DBAPIError

from app.auth.lockout import LockoutPolicy, SqlLockoutStore
from app.core.config import Settings
from app.main import create_app
from tests.test_tenant_isolation_db import DB_URL, DSU_ID, ETU_ID, JWT_SECRET, _sql, _token

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")

PATH = "/api/v1/university/sign-in-policy"
DEFAULT = LockoutPolicy.of(3, 15)


@pytest.fixture(scope="module")
def people():
    """An administrator at DSU and at ETU, and a DSU student."""
    made = {
        "dsu_admin": (uuid.uuid4(), DSU_ID, "dsu.edu.pk", "university_admin"),
        "etu_admin": (uuid.uuid4(), ETU_ID, "etu.edusync.test", "university_admin"),
        "dsu_student": (uuid.uuid4(), DSU_ID, "dsu.edu.pk", "student"),
    }
    statements = [
        (
            "delete from public.university_sign_in_policies where university_id = any(:ids)",
            {"ids": [DSU_ID, ETU_ID]},
        ),
    ]
    for user_id, university_id, domain, role in made.values():
        statements += [
            ("insert into auth.users (id) values (:id)", {"id": user_id}),
            (
                "insert into public.profiles "
                "(id, university_id, email, full_name, role, must_change_password) "
                "values (:id, :uni, :email, 'Policy Test', :role, false)",
                {
                    "id": user_id,
                    "uni": university_id,
                    "role": role,
                    "email": f"policy-{user_id.hex[:8]}@{domain}",
                },
            ),
        ]
    _sql(statements)
    yield {name: values[0] for name, values in made.items()}
    _sql(
        [
            (
                "delete from public.university_sign_in_policies where university_id = any(:ids)",
                {"ids": [DSU_ID, ETU_ID]},
            ),
            (
                "delete from auth.users where id = any(:ids)",
                {"ids": [values[0] for values in made.values()]},
            ),
        ]
    )


@pytest.fixture(scope="module")
def client():
    settings = Settings(_env_file=None, database_url=DB_URL, supabase_jwt_secret=JWT_SECRET)
    with TestClient(create_app(settings)) as test_client:
        yield test_client


def _policy_for(email: str) -> LockoutPolicy:
    async def run():
        from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

        engine = create_async_engine(
            Settings(_env_file=None, database_url=DB_URL).async_database_url
        )
        try:
            async with async_sessionmaker(engine)() as session:
                return await SqlLockoutStore(session).policy_for(email, DEFAULT)
        finally:
            await engine.dispose()

    return asyncio.run(run())


def test_without_a_saved_value_the_default_applies(client, people):
    response = client.get(PATH, headers=_token(people["dsu_admin"]))
    assert response.status_code == 200
    assert response.json() == {"max_failed_attempts": 3, "lock_minutes": 15, "is_default": True}


def test_saving_changes_only_the_callers_university(client, people):
    saved = client.put(
        PATH,
        json={"max_failed_attempts": 5, "lock_minutes": 30},
        headers=_token(people["dsu_admin"]),
    )
    assert saved.status_code == 200

    dsu = client.get(PATH, headers=_token(people["dsu_admin"])).json()
    etu = client.get(PATH, headers=_token(people["etu_admin"])).json()
    assert dsu == {"max_failed_attempts": 5, "lock_minutes": 30, "is_default": False}
    assert etu["is_default"] is True


def test_sign_in_uses_the_university_of_the_address(people):
    _sql(
        [
            (
                "insert into public.university_sign_in_policies "
                "(university_id, max_failed_attempts, lock_minutes) values (:uni, 5, 30) "
                "on conflict (university_id) do update "
                "set max_failed_attempts = 5, lock_minutes = 30",
                {"uni": DSU_ID},
            ),
        ]
    )
    student_email = _sql(
        [("select email from public.profiles where id = :id", {"id": people["dsu_student"]})]
    )[0][0]

    assert _policy_for(student_email) == LockoutPolicy.of(5, 30)
    assert _policy_for("nobody@dsu.edu.pk") == LockoutPolicy.of(5, 30)
    assert _policy_for("nobody@etu.edusync.test") == DEFAULT
    assert _policy_for("someone@unknown.test") == DEFAULT


def test_students_cannot_read_or_change_it(client, people):
    token = _token(people["dsu_student"])
    assert client.get(PATH, headers=token).status_code == 403
    assert (
        client.put(
            PATH, json={"max_failed_attempts": 10, "lock_minutes": 1}, headers=token
        ).status_code
        == 403
    )


@pytest.mark.parametrize(
    "body",
    [
        {"max_failed_attempts": 0, "lock_minutes": 15},
        {"max_failed_attempts": 11, "lock_minutes": 15},
        {"max_failed_attempts": 3, "lock_minutes": 0},
        {"max_failed_attempts": 3, "lock_minutes": 1441},
    ],
)
def test_values_outside_the_allowed_range_are_refused(client, people, body):
    response = client.put(PATH, json=body, headers=_token(people["dsu_admin"]))
    assert response.status_code == 422


def test_row_level_security_hides_other_universities(people):
    """Straight SQL as an ETU administrator: DSU's row is invisible and cannot be written."""
    claims = json.dumps({"sub": str(people["etu_admin"]), "role": "authenticated"})
    _sql(
        [
            (
                "insert into public.university_sign_in_policies (university_id) values (:uni) "
                "on conflict (university_id) do nothing",
                {"uni": DSU_ID},
            ),
        ]
    )
    rows = _sql(
        [
            ("select set_config('request.jwt.claims', :claims, true)", {"claims": claims}),
            (
                "select set_config('request.jwt.claim.sub', :sub, true)",
                {"sub": str(people["etu_admin"])},
            ),
            ("set local role authenticated", {}),
            ("select university_id from public.university_sign_in_policies", {}),
        ]
    )
    assert DSU_ID not in [row[0] for row in rows]

    with pytest.raises(DBAPIError):
        _sql(
            [
                ("select set_config('request.jwt.claims', :claims, true)", {"claims": claims}),
                (
                    "select set_config('request.jwt.claim.sub', :sub, true)",
                    {"sub": str(people["etu_admin"])},
                ),
                ("set local role authenticated", {}),
                (
                    "insert into public.university_sign_in_policies (university_id) values (:uni)",
                    {"uni": DSU_ID},
                ),
            ]
        )


def test_the_table_follows_the_tenant_rules():
    assert _sql([("select * from public.tenant_schema_violations()", {})]) == []
