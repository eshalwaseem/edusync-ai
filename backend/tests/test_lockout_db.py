"""The lockout table and its SQL against a real database (AUTH-08)."""

import asyncio
import datetime as dt
import os

import pytest

from app.auth.lockout import LockoutPolicy, SqlLockoutStore, next_failure

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL") or os.getenv("TEST_DATABASE_URL")

pytestmark = pytest.mark.skipif(
    not DB_URL,
    reason="set TEST_SUPABASE_DATABASE_URL to run against a database with the migrations",
)

POLICY = LockoutPolicy(
    max_failures=3, lock=dt.timedelta(minutes=15), window=dt.timedelta(minutes=15)
)
START = dt.datetime(2027, 1, 4, 9, 0, tzinfo=dt.UTC)
EMAIL = "lockout@lock.edusync-ci.test"


def _async_url():
    url = DB_URL
    for prefix in ("postgresql://", "postgres://"):
        if url.startswith(prefix):
            return "postgresql+asyncpg://" + url[len(prefix) :]
    return url


async def _with_store(work):
    from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

    engine = create_async_engine(_async_url())
    try:
        sessions = async_sessionmaker(engine, expire_on_commit=False)
        async with sessions() as session:
            store = SqlLockoutStore(session)
            await store.clear(EMAIL)
            try:
                return await work(store, sessions)
            finally:
                await store.clear(EMAIL)
    finally:
        await engine.dispose()


def run(work):
    return asyncio.run(_with_store(work))


def test_third_failure_within_the_window_locks_for_15_minutes():
    async def work(store, _):
        first = await store.record_failure(EMAIL, START, POLICY)
        second = await store.record_failure(EMAIL, START + dt.timedelta(minutes=1), POLICY)
        third = await store.record_failure(EMAIL, START + dt.timedelta(minutes=2), POLICY)
        return first, second, third, await store.get(EMAIL)

    first, second, third, stored = run(work)
    assert (first.failures, second.failures, third.failures) == (1, 2, 3)
    assert first.locked_until is None and second.locked_until is None
    assert third.locked_until == START + dt.timedelta(minutes=17)
    assert stored == third


def test_sql_and_python_rules_agree():
    times = [0, 1, 2, 20, 21, 40, 56]  # minutes: lock, expiry, stale window, new lock

    async def work(store, _):
        rows = []
        for minute in times:
            rows.append(
                await store.record_failure(EMAIL, START + dt.timedelta(minutes=minute), POLICY)
            )
        return rows

    sql_rows = run(work)
    expected, previous = [], None
    for minute in times:
        previous = next_failure(previous, START + dt.timedelta(minutes=minute), POLICY)
        expected.append(previous)
    assert sql_rows == expected


def test_failures_at_the_same_moment_are_all_counted():
    async def work(store, sessions):
        async def one_failure():
            async with sessions() as session:
                return await SqlLockoutStore(session).record_failure(EMAIL, START, POLICY)

        await asyncio.gather(one_failure(), one_failure(), one_failure())
        return await store.get(EMAIL)

    record = run(work)
    assert record.failures == 3
    assert record.locked_until is not None


def test_clear_removes_the_record():
    async def work(store, _):
        await store.record_failure(EMAIL, START, POLICY)
        await store.clear(EMAIL)
        return await store.get(EMAIL)

    assert run(work) is None


def test_the_table_is_not_reachable_by_app_users():
    async def work(store, sessions):
        from sqlalchemy import text

        async with sessions() as session:
            rows = await session.execute(
                text(
                    "select grantee, privilege_type from information_schema.role_table_grants "
                    "where table_schema = 'auth_guard' and table_name = 'sign_in_failures' "
                    "and grantee in ('anon', 'authenticated', 'public')"
                )
            )
            return rows.all()

    assert run(work) == []
