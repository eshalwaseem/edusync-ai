import json
import uuid

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.exc import DBAPIError

from app.core.config import Settings
from app.main import create_app
from tests.test_tenant_isolation_db import DB_URL, DSU_ID, ETU_ID, JWT_SECRET, _sql, _token

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")


@pytest.fixture(scope="module")
def people():
    made = {
        "me": (uuid.uuid4(), DSU_ID, "dsu.edu.pk"),
        "other": (uuid.uuid4(), ETU_ID, "etu.edusync.test"),
    }
    statements = []
    for user_id, university_id, domain in made.values():
        statements += [
            ("insert into auth.users (id) values (:id)", {"id": user_id}),
            (
                "insert into public.profiles "
                "(id, university_id, email, full_name, role, must_change_password) "
                "values (:id, :uni, :email, 'Before', 'student', false)",
                {"id": user_id, "uni": university_id, "email": f"prof-{user_id.hex[:8]}@{domain}"},
            ),
        ]
    _sql(statements)
    yield {name: values[0] for name, values in made.items()}
    _sql([("delete from auth.users where id = any(:ids)", {"ids": [v[0] for v in made.values()]})])


@pytest.fixture(scope="module")
def client():
    settings = Settings(_env_file=None, database_url=DB_URL, supabase_jwt_secret=JWT_SECRET)
    with TestClient(create_app(settings)) as test_client:
        yield test_client


def _row(user_id):
    return _sql(
        [
            (
                "select full_name, phone, role, email from public.profiles where id = :id",
                {"id": user_id},
            )
        ]
    )[0]


def _as_user(user_id, sql, params=None):
    """Runs `sql` as the signed-in user, with row-level security, like TenantDb."""
    claims = json.dumps({"sub": str(user_id), "role": "authenticated"})
    return _sql(
        [
            ("select set_config('request.jwt.claims', :c, true)", {"c": claims}),
            ("select set_config('request.jwt.claim.sub', :s, true)", {"s": str(user_id)}),
            ("set local role authenticated", {}),
            (sql, params or {}),
        ]
    )


def test_the_api_saves_the_callers_name_and_phone_only(client, people):
    response = client.patch(
        "/api/v1/me",
        json={"full_name": "After", "phone": "+92 300 1234567"},
        headers=_token(people["me"]),
    )
    assert response.status_code == 200
    assert _row(people["me"])[:2] == ("After", "+92 300 1234567")
    assert _row(people["other"])[0] == "Before"  # another university's user untouched


@pytest.mark.parametrize(
    ("column", "value"),
    [
        ("role", "'university_admin'"),
        ("email", "'new@dsu.edu.pk'"),
        ("university_id", f"'{ETU_ID}'"),
        ("status", "'inactive'"),
        ("must_change_password", "true"),
    ],
)
def test_the_database_refuses_other_columns(people, column, value):
    with pytest.raises(DBAPIError, match="permission denied"):
        _as_user(
            people["me"],
            f"update public.profiles set {column} = {value} where id = :id",
            {"id": people["me"]},
        )


def test_the_database_refuses_another_users_row(people):
    _as_user(
        people["me"],
        "update public.profiles set full_name = 'Hacked' where id = :id",
        {"id": people["other"]},
    )
    assert _row(people["other"])[0] == "Before"  # row-level security: 0 rows matched


def test_the_table_still_follows_the_tenant_rules():
    assert _sql([("select * from public.tenant_schema_violations()", {})]) == []
