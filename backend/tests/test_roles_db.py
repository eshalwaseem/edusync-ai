import asyncio
import os
import uuid

import pytest

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL") or os.getenv("TEST_DATABASE_URL")

pytestmark = pytest.mark.skipif(
    not DB_URL,
    reason="set TEST_SUPABASE_DATABASE_URL to run against a database with the migrations",
)

UNIVERSITY = uuid.uuid4()
USER = uuid.uuid4()
CODE = "ZRL"


async def _profile_insert(role, user_id=USER):
    import asyncpg

    conn = await asyncpg.connect(DB_URL)
    try:
        await conn.execute(
            "insert into public.profiles (id, university_id, email, full_name, role) "
            "values ($1, $2, $3, 'Role Test', $4)",
            user_id,
            UNIVERSITY,
            f"{uuid.uuid4().hex[:8]}@roles.edusync-ci.test",
            role,
        )
    finally:
        await conn.close()


async def _sql(*statements):
    import asyncpg

    conn = await asyncpg.connect(DB_URL)
    try:
        for sql, *args in statements:
            await conn.execute(sql, *args)
    finally:
        await conn.close()


CLEANUP = (
    (
        "delete from auth.users where id in "
        "(select id from public.profiles where email like '%@roles.edusync-ci.test')",
    ),
    ("delete from auth.users where id = $1", USER),
    ("delete from public.universities where code = $1", CODE),
)


@pytest.fixture(autouse=True, scope="module")
def university():
    asyncio.run(_sql(*CLEANUP))
    asyncio.run(
        _sql(
            (
                "insert into public.universities (id, name, code, country, domain) "
                "values ($1, 'CI Role University', $2, 'PK', 'roles.edusync-ci.test')",
                UNIVERSITY,
                CODE,
            ),
            ("insert into auth.users (id) values ($1)", USER),
        )
    )
    yield
    asyncio.run(_sql(*CLEANUP))


def test_an_account_needs_a_role():
    import asyncpg

    with pytest.raises(asyncpg.NotNullViolationError):
        asyncio.run(_profile_insert(None))


@pytest.mark.parametrize("role", ["department_head", "events_supervisor", "president", "admin"])
def test_only_the_three_roles_are_accepted(role):
    import asyncpg

    with pytest.raises(asyncpg.CheckViolationError):
        asyncio.run(_profile_insert(role))


def test_an_account_has_only_one_role():
    import asyncpg

    asyncio.run(_profile_insert("teacher"))
    # A second profile row would give the same login a second role.
    with pytest.raises(asyncpg.UniqueViolationError):
        asyncio.run(_profile_insert("student"))
