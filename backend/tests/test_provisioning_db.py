"""SqlProvisioningStore against a real database with the supabase/ migrations applied.

Skipped unless TEST_SUPABASE_DATABASE_URL points at such a database (with an
auth.users table, e.g. a local copy of the dev database). Each test removes
what it created.
"""

import asyncio
import os
import uuid

import jwt
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import text

from app.cli import university_status
from app.core.config import Settings
from app.db.database import Database
from app.main import create_app
from app.provisioning.models import ProvisioningError, ProvisionRequest
from app.provisioning.service import provision_university
from app.provisioning.store import SqlProvisioningStore

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL")

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")


@pytest.fixture
def anyio_backend():
    return "asyncio"


@pytest.fixture
async def database():
    settings = Settings(_env_file=None, database_url=DB_URL)
    db = Database(settings.async_database_url)
    yield db
    await db.dispose()


@pytest.fixture
async def admin_id(database):
    """An auth.users row, as Supabase Auth would create it; removed afterwards."""
    user_id = uuid.uuid4()
    async with database.sessionmaker() as session:
        await session.execute(text("insert into auth.users (id) values (:id)"), {"id": user_id})
        await session.commit()
    yield user_id
    async with database.sessionmaker() as session:
        await session.execute(text("delete from public.profiles where id = :id"), {"id": user_id})
        await session.execute(
            text("delete from public.universities where code = 'TSTU'"),
        )
        await session.execute(text("delete from auth.users where id = :id"), {"id": user_id})
        await session.commit()


def make_request(**overrides) -> ProvisionRequest:
    data = {
        "name": "Provisioning Test University",
        "code": "TSTU",
        "country": "PK",
        "domains": ["tstu.edusync.test", "cs.tstu.edusync.test"],
        "admin_email": "admin@tstu.edusync.test",
        "admin_full_name": "Test Admin",
    }
    data.update(overrides)
    return ProvisionRequest(**data)


@pytest.mark.anyio
async def test_creates_university_domains_and_admin(database, admin_id):
    async with database.sessionmaker() as session:
        store = SqlProvisioningStore(session)
        assert await store.find_conflict(make_request()) is None
        university_id = await store.create(make_request(), admin_id)

    async with database.sessionmaker() as session:
        row = (
            (
                await session.execute(
                    text(
                        "select u.code, u.country, u.domain, p.role, p.must_change_password, "
                        "(select array_agg(domain order by domain) from public.university_domains "
                        " where university_id = u.id) as domains "
                        "from public.universities u "
                        "join public.profiles p on p.university_id = u.id "
                        "where u.id = :id"
                    ),
                    {"id": university_id},
                )
            )
            .mappings()
            .one()
        )

    assert row["code"] == "TSTU"
    assert row["country"] == "PK"
    assert row["domain"] == "tstu.edusync.test"
    assert row["domains"] == ["cs.tstu.edusync.test", "tstu.edusync.test"]
    assert row["role"] == "university_admin"
    assert row["must_change_password"] is True


@pytest.mark.anyio
@pytest.mark.parametrize(
    ("overrides", "field"),
    [
        ({"name": "dha suffa university"}, "name"),
        ({"code": "DSU"}, "code"),
        ({"domains": ["tstu.edusync.test", "dsu.edu.pk"]}, "domains"),
    ],
)
async def test_duplicates_are_found_and_rejected(database, admin_id, overrides, field):
    """DSU is in seed.sql. The early check and the database both refuse a clash."""
    request = make_request(**overrides)
    async with database.sessionmaker() as session:
        store = SqlProvisioningStore(session)
        assert await store.find_conflict(request) == field

        with pytest.raises(ProvisioningError) as caught:
            await store.create(request, admin_id)

    assert caught.value.field == field
    async with database.sessionmaker() as session:
        left = await session.execute(
            text("select count(*) from public.universities where code = 'TSTU'")
        )
        assert left.scalar() == 0


# --- End to end: provision, then sign in (AC-TEN-2) ---------------------------

JWT_SECRET = "provisioning-test-secret-at-least-32-characters"


class AuthUsersTable:
    """Stands in for Supabase Auth: creates and deletes rows in auth.users."""

    def __init__(self, database: Database) -> None:
        self._database = database
        self.created: list[uuid.UUID] = []

    async def create_user(self, email: str, password: str) -> uuid.UUID:
        user_id = uuid.uuid4()
        async with self._database.sessionmaker() as session:
            await session.execute(text("insert into auth.users (id) values (:id)"), {"id": user_id})
            await session.commit()
        self.created.append(user_id)
        return user_id

    async def delete_user(self, user_id: uuid.UUID) -> None:
        async with self._database.sessionmaker() as session:
            await session.execute(text("delete from auth.users where id = :id"), {"id": user_id})
            await session.commit()


async def _provision_and_cleanup(request: ProvisionRequest, check) -> None:
    db = Database(Settings(_env_file=None, database_url=DB_URL).async_database_url)
    auth = AuthUsersTable(db)
    try:
        async with db.sessionmaker() as session:
            result = await provision_university(request, auth, SqlProvisioningStore(session))
        await asyncio.to_thread(check, result)
    finally:
        async with db.sessionmaker() as session:
            await session.execute(
                text("delete from public.profiles where id = any(:ids)"), {"ids": auth.created}
            )
            await session.execute(text("delete from public.universities where code = 'TSTU'"))
            await session.execute(
                text("delete from auth.users where id = any(:ids)"), {"ids": auth.created}
            )
            await session.commit()
        await db.dispose()


def test_new_administrator_can_sign_in():
    def check(result):
        settings = Settings(_env_file=None, database_url=DB_URL, supabase_jwt_secret=JWT_SECRET)
        claims = {"sub": str(result.admin_user_id), "aud": "authenticated", "exp": 2_000_000_000}
        token = jwt.encode(claims, JWT_SECRET, algorithm="HS256")
        with TestClient(create_app(settings)) as client:
            # The login screen finds the university from the admin's email domain...
            lookup = client.get(
                "/api/v1/universities/lookup", params={"email": "someone@cs.tstu.edusync.test"}
            )
            # ...and the sign-in check accepts the new administrator.
            me = client.get(
                "/api/v1/me",
                params={"university_code": "TSTU"},
                headers={"Authorization": f"Bearer {token}"},
            )

        assert lookup.status_code == 200
        assert lookup.json() == {"code": "TSTU", "name": "Provisioning Test University"}
        assert me.status_code == 200
        body = me.json()
        assert body["email"] == "admin@tstu.edusync.test"
        assert body["role"] == "university_admin"
        assert body["must_change_password"] is True
        assert body["university"]["code"] == "TSTU"

    asyncio.run(_provision_and_cleanup(make_request(), check))


# --- TEN-03: suspend and reactivate (AC-TEN-3) ----------------------------------


def _visible_to(user_id: uuid.UUID) -> tuple[int, int]:
    """Universities and profiles the user can read directly from Supabase (RLS)."""

    async def run():
        db = Database(Settings(_env_file=None, database_url=DB_URL).async_database_url)
        try:
            async with db.sessionmaker() as session:
                await session.execute(
                    text("select set_config('request.jwt.claim.sub', :id, true)"),
                    {"id": str(user_id)},
                )
                await session.execute(text("set local role authenticated"))
                result = await session.execute(
                    text(
                        "select (select count(*) from public.universities), "
                        "(select count(*) from public.profiles)"
                    )
                )
                return tuple(result.one())
        finally:
            await db.dispose()

    return asyncio.run(run())


def test_suspended_university_is_refused_until_reactivated(capsys):
    settings = Settings(_env_file=None, database_url=DB_URL, supabase_jwt_secret=JWT_SECRET)

    def check(result):
        claims = {"sub": str(result.admin_user_id), "aud": "authenticated", "exp": 2_000_000_000}
        token = jwt.encode(claims, JWT_SECRET, algorithm="HS256")

        with TestClient(create_app(settings)) as client:

            def statuses():
                me = client.get("/api/v1/me", headers={"Authorization": f"Bearer {token}"})
                lookup = client.get("/api/v1/universities/lookup", params={"code": "TSTU"})
                return me.status_code, lookup.status_code

            assert statuses() == (200, 200)
            assert _visible_to(result.admin_user_id) == (1, 1)

            # The same token stops working at the next request.
            assert university_status.main(["suspend", "--code", "TSTU"], settings) == 0
            assert statuses() == (403, 404)
            assert _visible_to(result.admin_user_id) == (0, 0)

            assert university_status.main(["suspend", "--code", "TSTU"], settings) == 0
            assert "already suspended" in capsys.readouterr().out

            assert university_status.main(["reactivate", "--code", "TSTU"], settings) == 0
            assert statuses() == (200, 200)
            assert _visible_to(result.admin_user_id) == (1, 1)

    asyncio.run(_provision_and_cleanup(make_request(), check))


def test_status_of_an_unknown_university_cannot_be_changed(capsys):
    settings = Settings(_env_file=None, database_url=DB_URL)

    assert university_status.main(["suspend", "--code", "NOPE"], settings) == 1
    assert "No university has this code" in capsys.readouterr().err
