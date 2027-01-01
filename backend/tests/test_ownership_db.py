import asyncio
import os

import pytest
from sqlalchemy import text

from app.rbac.ownership import _ENROLLED, _TEACHES

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL") or os.getenv("TEST_DATABASE_URL")


def _async_url(url: str) -> str:
    for prefix in ("postgresql://", "postgres://"):
        if url.startswith(prefix):
            return "postgresql+asyncpg://" + url[len(prefix) :]
    return url


async def _run(work):
    from sqlalchemy.ext.asyncio import create_async_engine

    engine = create_async_engine(_async_url(DB_URL))
    try:
        async with engine.connect() as conn:
            return await work(conn)
    finally:
        await engine.dispose()


def _tables_exist() -> bool:
    if not DB_URL:
        return False

    async def work(conn):
        return await conn.scalar(
            text(
                "select to_regclass('public.course_teachers') is not null "
                "and to_regclass('public.enrollments') is not null"
            )
        )

    return bool(asyncio.run(_run(work)))


pytestmark = pytest.mark.skipif(
    not _tables_exist(), reason="course tables arrive with CRS-01 (Sprint 3)"
)


@pytest.mark.parametrize("query", [_TEACHES, _ENROLLED], ids=["course_teachers", "enrollments"])
def test_ownership_queries_match_the_schema(query):
    params = {
        "course_id": "00000000-0000-4000-8000-000000000001",
        "user_id": "00000000-0000-4000-8000-000000000002",
        "university_id": "00000000-0000-4000-8000-000000000003",
    }

    async def work(conn):
        await conn.execute(text("explain " + str(query)), params)

    asyncio.run(_run(work))
