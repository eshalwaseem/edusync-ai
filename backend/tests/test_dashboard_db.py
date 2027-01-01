import uuid

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app
from tests.test_tenant_isolation_db import DB_URL, DSU_ID, ETU_ID, JWT_SECRET, _sql, _token

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")
ADDED = {DSU_ID: (3, 2), ETU_ID: (5, 1)}


@pytest.fixture(scope="module")
def admins():
    made, statements = {}, []
    for university_id, (students, teachers) in ADDED.items():
        domain = "dsu.edu.pk" if university_id == DSU_ID else "etu.edusync.test"
        roles = ["university_admin"] + ["student"] * students + ["teacher"] * teachers
        for role in roles:
            user_id = uuid.uuid4()
            made.setdefault(university_id, []).append((user_id, role))
            statements += [
                ("insert into auth.users (id) values (:id)", {"id": user_id}),
                (
                    "insert into public.profiles "
                    "(id, university_id, email, full_name, role, must_change_password) "
                    "values (:id, :uni, :email, 'Dashboard Test', :role, false)",
                    {
                        "id": user_id,
                        "uni": university_id,
                        "role": role,
                        "email": f"dash-{user_id.hex[:10]}@{domain}",
                    },
                ),
            ]
    _sql(statements)
    yield {uni: people[0][0] for uni, people in made.items()}
    ids = [user_id for people in made.values() for user_id, _ in people]
    _sql([("delete from auth.users where id = any(:ids)", {"ids": ids})])


@pytest.fixture(scope="module")
def client():
    settings = Settings(_env_file=None, database_url=DB_URL, supabase_jwt_secret=JWT_SECRET)
    with TestClient(create_app(settings)) as test_client:
        yield test_client


def _expected(university_id):
    rows = _sql(
        [
            (
                "select count(*) filter (where role = 'student'), "
                "count(*) filter (where role = 'teacher') "
                "from public.profiles where university_id = :uni",
                {"uni": university_id},
            )
        ]
    )
    return {"students": rows[0][0], "teachers": rows[0][1], "courses": 0}


@pytest.mark.parametrize("university_id", [DSU_ID, ETU_ID], ids=["DSU", "ETU"])
def test_admin_totals_are_of_the_own_university_only(client, admins, university_id):
    response = client.get("/api/v1/dashboard", headers=_token(admins[university_id]))

    assert response.status_code == 200
    assert response.json()["totals"] == _expected(university_id)


def test_the_two_universities_get_different_totals(client, admins):
    dsu = client.get("/api/v1/dashboard", headers=_token(admins[DSU_ID])).json()["totals"]
    etu = client.get("/api/v1/dashboard", headers=_token(admins[ETU_ID])).json()["totals"]
    assert dsu != etu
    assert dsu["students"] >= ADDED[DSU_ID][0] and etu["students"] >= ADDED[ETU_ID][0]
