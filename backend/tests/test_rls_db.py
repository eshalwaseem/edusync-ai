"""RBAC-T2 (AC-RBAC-3): queries with the credentials of a user of another university.

Goes straight to the tables, as a client of Supabase's own API could. Adds to
supabase/tests/isolation_rbac_04.sql: teachers, inserts, moving rows between universities,
refused accounts, other users of the same university and the privileged functions.

Everything runs in one transaction that is rolled back, so nothing is ever saved. Skipped
unless TEST_SUPABASE_DATABASE_URL is set.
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
OTHER = {DSU: ETU, ETU: DSU}
ROLES = ["student", "teacher", "university_admin"]
REFUSED = "42501"  # insufficient_privilege: no grant, or a row-level security policy

# Who may read which rows. None: no access at all. A new table fails
# test_every_table_is_listed_here until it is added.
OWN_ROW, UNIVERSITY, NOTHING = "own row", "own university", "nothing"
READABLE = {
    "universities": dict.fromkeys(ROLES, UNIVERSITY),
    "profiles": {"student": OWN_ROW, "teacher": OWN_ROW, "university_admin": UNIVERSITY},
    "university_domains": dict.fromkeys(ROLES, NOTHING),
    "university_sign_in_policies": {
        "student": NOTHING,
        "teacher": NOTHING,
        "university_admin": UNIVERSITY,
    },
}
# A change to a column of each table that leaves every constraint satisfied.
CHANGE = {
    "universities": "name = name || ' changed'",
    "profiles": "full_name = 'Changed'",
    "university_domains": "domain = 'x' || domain",
    "university_sign_in_policies": "lock_minutes = 99",
}


def university_column(table):
    return "id" if table == "universities" else "university_id"


class Database:
    def __init__(self, runner, conn):
        self._runner, self._conn = runner, conn

    def sql(self, statement, *args):
        """As the owner of the tables."""
        return self._runner.run(self._conn.fetch(statement, *args))

    def as_user(self, user_id, statement, *args, role="authenticated"):
        """As a signed-in user. Returns (rows, None) or (None, SQLSTATE)."""

        async def run():
            try:
                async with self._conn.transaction():
                    await self._conn.execute(
                        "select set_config('request.jwt.claim.sub', $1, true)", str(user_id or "")
                    )
                    await self._conn.execute(f"set local role {role}")
                    rows = await self._conn.fetch(statement, *args)
                    await self._conn.execute("reset role")
                    return rows, None
            except asyncpg.PostgresError as error:
                return None, error.sqlstate

        return self._runner.run(run())

    def add_user(self, university, role="student", status="active"):
        user_id = uuid.uuid4()
        self.sql("insert into auth.users (id) values ($1)", user_id)
        self.sql(
            "insert into public.profiles (id, university_id, email, full_name, role, status) "
            "values ($1, $2, $3, 'RLS Test', $4, $5)",
            user_id,
            university,
            f"rls-{user_id.hex[:10]}@example.test",
            role,
            status,
        )
        return user_id


@pytest.fixture(scope="module")
def session():
    """One connection and one transaction for this file. Never committed."""
    with asyncio.Runner() as runner:
        conn = runner.run(asyncpg.connect(DB_URL, timeout=20))
        transaction = conn.transaction()
        runner.run(transaction.start())
        try:
            yield runner, conn
        finally:
            runner.run(transaction.rollback())
            runner.run(conn.close())


@pytest.fixture(scope="module")
def people(session):
    """A user of every role at both universities, and a row for both in every table."""
    db = Database(*session)
    for university in (DSU, ETU):
        db.sql(
            "insert into public.university_sign_in_policies (university_id) values ($1) "
            "on conflict do nothing",
            university,
        )
    return {(uni, role): db.add_user(uni, role) for uni in (DSU, ETU) for role in ROLES}


@pytest.fixture
def db(session, people):
    """Undoes what the test did, so each test starts with the same rows."""
    runner, conn = session
    savepoint = conn.transaction()
    runner.run(savepoint.start())
    try:
        yield Database(runner, conn)
    finally:
        runner.run(savepoint.rollback())


def snapshot(db, table, university):
    column = university_column(table)
    return db.sql(f"select * from public.{table} where {column} = $1 order by 1", university)


each_table = pytest.mark.parametrize("table", READABLE)
each_role = pytest.mark.parametrize("role", ROLES)
each_university = pytest.mark.parametrize("own", [DSU, ETU], ids=["DSU", "ETU"])


def test_every_table_is_listed_here_and_has_row_level_security(db):
    tables = db.sql(
        "select c.relname, c.relrowsecurity from pg_class c "
        "join pg_namespace n on n.oid = c.relnamespace "
        "where n.nspname in ('public', 'auth_guard') and c.relkind in ('r', 'p')"
    )
    assert [t["relname"] for t in tables if not t["relrowsecurity"]] == []
    assert {t["relname"] for t in tables} == set(READABLE) | {"sign_in_failures"}


@each_university
@each_role
@each_table
def test_read_gives_exactly_the_rows_of_the_role(db, people, table, role, own):
    user, column = people[own, role], university_column(table)
    rows, refused = db.as_user(user, f"select * from public.{table}")
    may_read = READABLE[table][role]

    if may_read == NOTHING:
        assert refused == REFUSED or rows == []
    elif may_read == OWN_ROW:
        assert [row["id"] for row in rows] == [user]
    else:
        assert {row[column] for row in rows} == {own}
        assert len(rows) == len(snapshot(db, table, own))


@each_university
@each_role
@each_table
def test_asking_for_the_other_university_gives_nothing(db, people, table, role, own):
    assert snapshot(db, table, OTHER[own]) != []  # there is something to find
    rows, refused = db.as_user(
        people[own, role],
        f"select * from public.{table} where {university_column(table)} = $1",
        OTHER[own],
    )
    assert refused == REFUSED or rows == []


@each_university
@each_role
@each_table
def test_update_and_delete_never_reach_the_other_university(db, people, table, role, own):
    """Without a WHERE clause, so only the policies protect the other rows."""
    before = snapshot(db, table, OTHER[own])
    for statement in (
        f"update public.{table} set {CHANGE[table]}",
        f"delete from public.{table}",
        f"truncate public.{table} cascade",
    ):
        db.as_user(people[own, role], statement)
        assert snapshot(db, table, OTHER[own]) == before, statement


@each_role
def test_delete_is_refused_even_in_the_own_university(db, people, role):
    for table in READABLE:
        assert db.as_user(people[DSU, role], f"delete from public.{table}") == (None, REFUSED)


@each_role
def test_no_row_can_be_added_to_another_university(db, people, role):
    user = people[DSU, role]
    new_login = uuid.uuid4()
    db.sql("insert into auth.users (id) values ($1)", new_login)
    db.sql("delete from public.university_sign_in_policies where university_id = $1", ETU)
    attempts = {
        "universities": "insert into public.universities (name, code, country, domain) "
        "values ('Added', 'ADDED', 'PK', 'added.test')",
        "profiles": "insert into public.profiles (id, university_id, email, full_name, role) "
        f"values ('{new_login}', '{ETU}', 'added@example.test', 'Added', 'university_admin')",
        "university_domains": "insert into public.university_domains (domain, university_id) "
        f"values ('added.test', '{ETU}')",
        "university_sign_in_policies": "insert into public.university_sign_in_policies "
        f"(university_id) values ('{ETU}')",
    }
    assert set(attempts) == set(READABLE)
    for table, statement in attempts.items():
        assert db.as_user(user, statement) == (None, REFUSED), table


@each_role
def test_a_user_cannot_move_themselves_or_their_data_to_another_university(db, people, role):
    user = people[DSU, role]
    for change in (f"university_id = '{ETU}'", "role = 'university_admin'", "status = 'active'"):
        result = db.as_user(user, f"update public.profiles set {change} where id = $1", user)
        assert result == (None, REFUSED), change

    db.sql("delete from public.university_sign_in_policies where university_id = $1", ETU)
    db.as_user(user, f"update public.university_sign_in_policies set university_id = '{ETU}'")
    assert snapshot(db, "university_sign_in_policies", ETU) == []


@pytest.mark.parametrize("role", ["teacher", "university_admin"])
def test_users_cannot_change_colleagues_directly(db, people, role):
    """Administrators manage users through the backend, not with their own credentials."""
    student = people[DSU, "student"]
    rows, refused = db.as_user(
        people[DSU, role],
        "update public.profiles set full_name = 'Changed' where id = $1 returning id",
        student,
    )
    assert refused == REFUSED or rows == []
    assert db.sql("select full_name from public.profiles where id = $1", student)[0][0] == (
        "RLS Test"
    )


@pytest.mark.parametrize("who", ["deactivated", "suspended university", "no profile", "no user"])
def test_a_refused_account_reads_and_changes_nothing(db, people, who):
    user = people[ETU, "university_admin"]
    if who == "deactivated":
        db.sql("update public.profiles set status = 'inactive' where id = $1", user)
    elif who == "suspended university":
        db.sql("update public.universities set status = 'inactive' where id = $1", ETU)
    else:
        user = uuid.uuid4() if who == "no profile" else None

    for table in READABLE:
        rows, refused = db.as_user(user, f"select * from public.{table}")
        assert refused == REFUSED or rows == [], table
        before = [snapshot(db, table, uni) for uni in (DSU, ETU)]
        db.as_user(user, f"update public.{table} set {CHANGE[table]}")
        assert [snapshot(db, table, uni) for uni in (DSU, ETU)] == before, table


def test_anon_has_no_access_to_any_table(db, people):
    for table in READABLE:
        for statement in (
            f"select * from public.{table}",
            f"update public.{table} set {CHANGE[table]}",
            f"delete from public.{table}",
        ):
            assert db.as_user(None, statement, role="anon") == (None, REFUSED), statement


@pytest.mark.parametrize("db_role", ["anon", "authenticated"])
def test_privileged_functions_and_the_lockout_table_are_closed(db, people, db_role):
    admin = people[DSU, "university_admin"]
    for statement in (
        "select * from public.set_university_status('ETU', 'inactive')",
        "select public.provision_university('Added', 'ADDED', 'PK', array['added.test'], "
        f"'{uuid.uuid4()}', 'a@added.test', 'Added')",
        "select * from public.tenant_schema_violations()",
        "select * from auth_guard.sign_in_failures",
    ):
        assert db.as_user(admin, statement, role=db_role) == (None, REFUSED), statement


def test_records_of_two_universities_cannot_be_linked(db):
    """The schema rule for future tables (courses, enrolments): a foreign key that leaves out
    university_id is reported, and one that includes it refuses a link across universities."""
    db.sql(
        "create table public.t_parent (id uuid primary key, university_id uuid not null "
        "references public.universities (id), unique (university_id, id))"
    )
    db.sql(
        "create table public.t_loose (id uuid primary key, university_id uuid not null "
        "references public.universities (id), parent_id uuid references public.t_parent (id))"
    )
    db.sql(
        "create table public.t_strict (id uuid primary key, university_id uuid not null "
        "references public.universities (id), parent_id uuid, "
        "foreign key (university_id, parent_id) references public.t_parent (university_id, id))"
    )
    found = {
        (row["table_name"], row["rule"])
        for row in db.sql("select * from public.tenant_schema_violations()")
    }
    assert ("t_loose", "composite_foreign_key") in found
    assert ("t_strict", "composite_foreign_key") not in found
    assert {(t, "rls_enabled") for t in ("t_parent", "t_loose", "t_strict")} <= found

    parent = uuid.uuid4()
    db.sql("insert into public.t_parent values ($1, $2)", parent, DSU)
    db.sql("insert into public.t_strict values ($1, $2, $3)", uuid.uuid4(), DSU, parent)
    with pytest.raises(asyncpg.ForeignKeyViolationError):
        db.sql("insert into public.t_strict values ($1, $2, $3)", uuid.uuid4(), ETU, parent)
