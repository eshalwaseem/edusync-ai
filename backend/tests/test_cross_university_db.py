"""QA-01 (NFR-014, AC-TEN-1): every endpoint, called by users of another university.

Nothing of the other university may be returned, changed, counted or inferred. The endpoints
come from the application itself, so a new one is included as soon as it is in ENDPOINTS
(test_access_matrix_db.py), and the tables from the database. Skipped unless
TEST_SUPABASE_DATABASE_URL is set. Everything created is removed afterwards.
"""

import asyncio
import os
import time
import uuid

import asyncpg
import jwt
import pytest
from fastapi.testclient import TestClient

from app.auth.supabase_auth import get_supabase_auth
from app.core.config import Settings
from app.main import create_app
from app.provisioning.service import generate_temporary_password
from tests.auth_fakes import FakeSupabaseAuth
from tests.test_access_matrix_db import ENDPOINTS, JWT_SECRET, api_endpoints

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL")

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")

ROLES = ["student", "teacher", "university_admin"]
ALL_ENDPOINTS = sorted(api_endpoints(), key=lambda endpoint: (endpoint[1], endpoint[0]))


def in_database(work):
    async def run():
        conn = await asyncpg.connect(DB_URL, timeout=20)
        try:
            async with conn.transaction():
                return await work(conn)
        finally:
            await conn.close()

    return asyncio.run(run())


async def _add_user(conn, university, role, email, name):
    user = uuid.uuid4()
    await conn.execute("insert into auth.users (id) values ($1)", user)
    await conn.execute(
        "insert into public.profiles (id, university_id, email, full_name, role, "
        "must_change_password) values ($1, $2, $3, $4, $5, false)",
        user,
        university,
        email,
        name,
        role,
    )
    return user


async def _tables(conn):
    rows = await conn.fetch(
        "select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace "
        "join pg_attribute a on a.attrelid = c.oid and a.attname = 'university_id' "
        "and not a.attisdropped where n.nspname = 'public' and c.relkind in ('r', 'p')"
    )
    return [row["relname"] for row in rows]


def records_of(university):
    """Every row that belongs to a university, in every table."""

    async def work(conn):
        found = {
            "universities": await conn.fetch(
                "select * from public.universities where id = $1", university
            )
        }
        for table in await _tables(conn):
            found[table] = await conn.fetch(
                f"select t::text from public.{table} t where university_id = $1 order by 1",
                university,
            )
        return found

    return in_database(work)


class TwoUniversities:
    def __init__(self, client, supabase, ids, users, marks):
        self.client, self.supabase = client, supabase
        self.ids, self.users, self.marks = ids, users, marks

    def call(self, method, path, own, role, other=None):
        """A valid request; with `other`, one that also asks for the other university."""
        endpoint = ENDPOINTS[method, path]
        user, email = self.users[own, role]
        password = self.supabase.logins[email][1]
        token = jwt.encode(
            {"sub": str(user), "aud": "authenticated", "exp": int(time.time()) + 600},
            JWT_SECRET,
            algorithm="HS256",
        )
        headers = {"Authorization": f"Bearer {token}", "X-Device-Id": uuid.uuid4().hex}
        params = dict(endpoint.params or {})
        if "code" in params:
            params["code"] = own
        body = endpoint.body
        if path == "/api/v1/auth/sign-in":
            body = {"email": email, "password": password}
        elif path == "/api/v1/me/password":
            body = {"current_password": password, "new_password": generate_temporary_password()}
        if other:
            claim = {"university_id": str(self.ids[other]), "university_code": other}
            params |= claim
            headers |= {"X-University-Id": claim["university_id"], "X-University-Code": other}
            if body is not None:
                body = body | claim
        return self.client.request(method, path, params=params, json=body, headers=headers)


@pytest.fixture(scope="module")
def world():
    """Two new universities, so the seeded ones are left alone."""
    codes = [f"{letter}{uuid.uuid4().hex[:7].upper()}" for letter in "XY"]
    ids, users, marks, logins = {}, {}, {}, {}

    async def create(conn):
        for code in codes:
            ids[code] = await conn.fetchval(
                "insert into public.universities (name, code, country, domain) "
                "values ($1, $2, 'PK', $3) returning id",
                f"University {code}",
                code,
                f"{code.lower()}.edusync.test",
            )
            await conn.execute(
                "insert into public.university_sign_in_policies values ($1, 7, 77)", ids[code]
            )
            await conn.execute(
                "insert into public.university_domains values ($1, $2)",
                f"{code.lower()}.edusync.test",
                ids[code],
            )
            marks[code] = {code.lower(), str(ids[code])}
            for role in ROLES:
                email = f"{role}@{code.lower()}.edusync.test"
                user = await _add_user(conn, ids[code], role, email, f"{role} of {code}")
                users[code, role] = (user, email)
                logins[email] = (user, generate_temporary_password())
                marks[code].add(str(user))

    async def remove(conn):
        university_ids = list(ids.values())
        people = await conn.fetch(
            "delete from public.profiles where university_id = any($1) returning id",
            university_ids,
        )
        await conn.execute(
            "delete from auth.users where id = any($1)", [person["id"] for person in people]
        )
        await conn.execute("delete from public.universities where id = any($1)", university_ids)

    in_database(create)
    try:
        supabase = FakeSupabaseAuth(logins)
        app = create_app(
            Settings(
                _env_file=None,
                database_url=DB_URL,
                supabase_jwt_secret=JWT_SECRET,
                rate_limit_login_per_minute=10_000,
            )
        )
        app.dependency_overrides[get_supabase_auth] = lambda: supabase
        with TestClient(app) as client:
            yield TwoUniversities(client, supabase, ids, users, marks)
    finally:
        in_database(remove)


@pytest.fixture(params=["X to Y", "Y to X"])
def sides(world, request):
    first, second = world.ids
    return (first, second) if request.param == "X to Y" else (second, first)


@pytest.mark.parametrize(("method", "path"), ALL_ENDPOINTS, ids=lambda value: value)
def test_nothing_is_returned_or_changed(world, sides, method, path):
    own, other = sides
    before = records_of(world.ids[other])
    assert all(before.values())  # every table has something to find

    for role in ROLES:
        for target in (None, other):
            response = world.call(method, path, own, role, target)
            assert response.status_code < 500
            answer = response.text.lower()
            assert [mark for mark in world.marks[other] if mark.lower() in answer] == []

    assert records_of(world.ids[other]) == before


@pytest.mark.parametrize("role", ROLES)
def test_nothing_is_counted_or_inferred(world, sides, role):
    """The answers stay the same when the other university grows or is suspended."""
    own, other = sides

    def answers():
        found = {}
        for method, path in ALL_ENDPOINTS:
            if method == "GET":
                response = world.call(method, path, own, role)
                body = response.json()
                body.pop("request_id", None)  # different for every request
                found[path] = (response.status_code, body)
        return found

    async def grow(conn):
        for number in range(3):
            for new_role in ROLES:
                email = f"new{number}.{new_role}@{other.lower()}.edusync.test"
                added.append(await _add_user(conn, world.ids[other], new_role, email, "New"))
        await conn.execute(
            "update public.university_sign_in_policies set max_failed_attempts = 9 "
            "where university_id = $1",
            world.ids[other],
        )
        await conn.execute(
            "update public.universities set status = 'inactive' where id = $1", world.ids[other]
        )

    async def undo(conn):
        await conn.execute("delete from public.profiles where id = any($1)", added)
        await conn.execute("delete from auth.users where id = any($1)", added)
        await conn.execute(
            "update public.university_sign_in_policies set max_failed_attempts = 7 "
            "where university_id = $1",
            world.ids[other],
        )
        await conn.execute(
            "update public.universities set status = 'active' where id = $1", world.ids[other]
        )

    added = []
    before = answers()
    try:
        in_database(grow)
        assert answers() == before
    finally:
        in_database(undo)


def test_the_check_would_notice_a_change(world, sides):
    """An administrator of the other university does change those records."""
    own, other = sides
    before = records_of(world.ids[other])
    path = "/api/v1/university/sign-in-policy"

    assert world.call("PUT", path, other, "university_admin").status_code == 200

    after = records_of(world.ids[other])
    assert after["university_sign_in_policies"] != before["university_sign_in_policies"]
