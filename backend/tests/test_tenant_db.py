import uuid

import pytest
from fastapi import APIRouter
from fastapi.testclient import TestClient
from sqlalchemy import text

from app.core.config import Settings
from app.core.tenant import TenantDb
from app.main import create_app
from tests.test_tenant_isolation_db import DB_URL, DSU_ID, ETU_ID, JWT_SECRET, _sql, _token

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")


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
                "insert into public.profiles "
                "(id, university_id, email, full_name, role, must_change_password) "
                "values (:id, :uni, :email, 'Tenant Test', 'student', false)",
                {"id": user_id, "uni": university_id, "email": f"ten-{user_id.hex[:8]}@{domain}"},
            ),
        ]
    _sql(statements)
    yield created
    _sql([("delete from auth.users where id = any(:ids)", {"ids": list(created.values())})])


@pytest.fixture(scope="module")
def client():
    app = create_app(Settings(_env_file=None, database_url=DB_URL, supabase_jwt_secret=JWT_SECRET))
    router = APIRouter()

    # Stands in for future endpoints. The queries have NO university filter on
    # purpose: row-level security must still keep other universities out.
    @router.get("/api/v1/test-tenant")
    async def everything(db: TenantDb):
        universities = (await db.execute(text("select code from public.universities"))).scalars()
        profiles = (await db.execute(text("select id from public.profiles"))).scalars()
        user = await db.scalar(text("select current_user"))
        return {
            "universities": sorted(universities.all()),
            "profiles": [str(p) for p in profiles.all()],
            "user": user,
        }

    @router.get("/api/v1/test-tenant/explicit")
    async def explicit(db: TenantDb, university_id: uuid.UUID | None = None):
        params = {} if university_id is None else {"university_id": university_id}
        count = await db.scalar(
            text("select count(*) from public.universities where id = :university_id"), params
        )
        return {"count": count}

    app.include_router(router)
    with TestClient(app) as test_client:
        yield test_client


@pytest.mark.parametrize(("own", "other"), [("DSU", "ETU"), ("ETU", "DSU")])
def test_queries_without_a_filter_still_see_only_their_university(client, users, own, other):
    body = client.get("/api/v1/test-tenant", headers=_token(users[own])).json()

    assert body["universities"] == [own]
    assert body["profiles"] == [str(users[own])]
    assert str(users[other]) not in body["profiles"]
    assert body["user"] == "authenticated"


def test_university_id_parameter_is_the_callers(client, users):
    response = client.get("/api/v1/test-tenant/explicit", headers=_token(users["DSU"]))
    assert response.json() == {"count": 1}


def test_asking_for_another_university_is_refused(client, users):
    response = client.get(
        "/api/v1/test-tenant/explicit",
        params={"university_id": str(ETU_ID)},
        headers=_token(users["DSU"]),
    )
    assert response.status_code == 404


def test_the_users_identity_does_not_outlive_the_request(client, users):
    # Many tenant requests on pooled connections, then a public lookup that needs
    # the owner's access: it must still find every university.
    for _ in range(5):
        client.get("/api/v1/test-tenant", headers=_token(users["DSU"]))
    for code in ("DSU", "ETU"):
        response = client.get("/api/v1/universities/lookup", params={"code": code})
        assert response.status_code == 200, response.text
        assert response.json()["code"] == code


def test_signed_out_callers_get_nothing(client):
    assert client.get("/api/v1/test-tenant").status_code == 401
