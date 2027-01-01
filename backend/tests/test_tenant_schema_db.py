"""QA-02 (NFR-015, FR-047): the schema itself keeps universities apart.

The rules for every table are in public.tenant_schema_violations() (TEN-01). Here: the real
tables follow them, the function finds each kind of mistake, and the constraints refuse wrong
rows. Everything runs in a transaction that is rolled back. Skipped unless
TEST_SUPABASE_DATABASE_URL is set. Row-level security itself: test_rls_db.py.
"""

import asyncio
import os
import uuid

import asyncpg
import pytest

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL")

pytestmark = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")

DSU = uuid.UUID("11111111-1111-4111-8111-111111111111")
ETU = uuid.UUID("22222222-2222-4222-8222-222222222222")
UNIVERSITY = "university_id uuid not null references public.universities (id)"
RLS = "alter table public.t_new enable row level security"


@pytest.fixture
def sql():
    with asyncio.Runner() as runner:
        conn = runner.run(asyncpg.connect(DB_URL, timeout=20))
        transaction = conn.transaction()
        runner.run(transaction.start())

        async def run(statement, *args):
            async with conn.transaction():  # a refused statement undoes only itself
                return await conn.fetch(statement, *args)

        try:
            yield lambda statement, *args: runner.run(run(statement, *args))
        finally:
            runner.run(transaction.rollback())
            runner.run(conn.close())


def add_user(sql, university):
    user = uuid.uuid4()
    sql("insert into auth.users (id) values ($1)", user)
    sql(
        "insert into public.profiles (id, university_id, email, full_name, role) "
        "values ($1, $2, $3, 'Schema Test', 'student')",
        user,
        university,
        f"schema-{user.hex[:10]}@example.test",
    )
    return user


# --- the real tables -------------------------------------------------------------------


def tenant_tables(sql):
    rows = sql(
        "select c.relname, a.attnotnull, c.relrowsecurity, c.oid "
        "from pg_class c join pg_namespace n on n.oid = c.relnamespace "
        "left join pg_attribute a on a.attrelid = c.oid and a.attname = 'university_id' "
        "and not a.attisdropped "
        "where n.nspname = 'public' and c.relkind in ('r', 'p') and c.relname <> 'universities'"
    )
    assert len(rows) >= 3
    return rows


def test_every_table_has_a_required_university_and_row_level_security(sql):
    for table in tenant_tables(sql):
        assert table["attnotnull"] is True, table["relname"]
        assert table["relrowsecurity"] is True, table["relname"]
    assert sql("select * from public.tenant_schema_violations()") == []


def test_every_table_refuses_a_row_without_or_with_an_unknown_university(sql):
    add_user(sql, DSU)
    sql(
        "insert into public.university_sign_in_policies (university_id) values ($1) "
        "on conflict do nothing",
        DSU,
    )
    for name in (table["relname"] for table in tenant_tables(sql)):
        change = (
            f"update public.{name} set university_id = $1 where ctid = "
            f"(select ctid from public.{name} limit 1)"
        )
        with pytest.raises(asyncpg.NotNullViolationError):
            sql(change, None)
        with pytest.raises(asyncpg.ForeignKeyViolationError):
            sql(change, uuid.uuid4())


def test_every_table_with_an_id_can_be_linked_together_with_its_university(sql):
    """Later tables need a unique (id, university_id) to point at."""
    for table in tenant_tables(sql):
        columns = {
            frozenset(row["columns"])
            for row in sql(
                "select array(select attname::text from pg_attribute where attrelid = $1 "
                "and attnum = any (i.indkey::int2[])) as columns "
                "from pg_index i where i.indrelid = $1 and i.indisunique",
                table["oid"],
            )
        }
        if frozenset({"id"}) in columns:
            assert frozenset({"id", "university_id"}) in columns, table["relname"]


def test_an_email_domain_belongs_to_one_university(sql):
    with pytest.raises(asyncpg.UniqueViolationError):
        sql("insert into public.university_domains values ('dsu.edu.pk', $1)", ETU)


def test_a_university_with_accounts_cannot_be_deleted(sql):
    add_user(sql, ETU)
    with pytest.raises(asyncpg.ForeignKeyViolationError):
        sql("delete from public.universities where id = $1", ETU)


# --- links between two universities ----------------------------------------------------


def test_a_record_cannot_point_at_a_user_of_another_university(sql):
    sql(
        f"create table public.t_new (user_id uuid, {UNIVERSITY}, foreign key "
        "(user_id, university_id) references public.profiles (id, university_id))"
    )
    student = add_user(sql, ETU)
    sql("insert into public.t_new values ($1, $2)", student, ETU)

    with pytest.raises(asyncpg.ForeignKeyViolationError):
        sql("insert into public.t_new values ($1, $2)", student, DSU)
    with pytest.raises(asyncpg.ForeignKeyViolationError):
        sql("update public.t_new set university_id = $1", DSU)
    # Moving the user would leave the record pointing into another university.
    with pytest.raises(asyncpg.ForeignKeyViolationError):
        sql("update public.profiles set university_id = $1 where id = $2", DSU, student)


def test_a_scoped_unique_rule_counts_per_university(sql):
    """As for course codes (AC-CRS-1): unique in one university, free in another."""
    sql(f"create table public.t_new (code text, {UNIVERSITY}, unique (university_id, code))")
    sql(RLS)
    assert sql("select * from public.tenant_schema_violations()") == []

    sql("insert into public.t_new values ('SE-101', $1), ('SE-101', $2)", DSU, ETU)
    with pytest.raises(asyncpg.UniqueViolationError):
        sql("insert into public.t_new values ('SE-101', $1)", DSU)


# --- the function CI relies on finds each mistake --------------------------------------


@pytest.mark.parametrize(
    ("columns", "rls", "rule"),
    [
        ("id uuid primary key", True, "has_university_id"),
        (
            "id uuid primary key, university_id uuid references public.universities (id)",
            True,
            "university_id_not_null",
        ),
        ("id uuid primary key, university_id uuid not null", True, "references_university"),
        (f"id uuid primary key, {UNIVERSITY}", False, "rls_enabled"),
        (
            f"id uuid primary key, {UNIVERSITY}, user_id uuid references public.profiles (id)",
            True,
            "composite_foreign_key",
        ),
        (f"id uuid primary key, {UNIVERSITY}, code text unique", True, "university_scoped_unique"),
    ],
    ids=lambda value: value if isinstance(value, str) and " " not in value else "",
)
def test_a_table_that_breaks_a_rule_is_found(sql, columns, rls, rule):
    sql(f"create table public.t_new ({columns})")
    if rls:
        sql(RLS)
    found = sql("select table_name, rule from public.tenant_schema_violations()")
    assert [(row["table_name"], row["rule"]) for row in found] == [("t_new", rule)]
