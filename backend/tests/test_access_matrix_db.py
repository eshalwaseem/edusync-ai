"""RBAC-T1, RBAC-T3 (AC-RBAC-2, AC-RBAC-4): every endpoint, called by every kind of caller.

Real requests on a real database: an allowed call must succeed, not only avoid a 403. What is
allowed comes from SRS Table 4 through ENDPOINTS below, not from what the endpoint declares.
A new endpoint fails test_every_endpoint_is_in_this_test until it is added here.

Set ACCESS_REPORT to a file name to write the results as a Markdown report. Skipped unless
TEST_SUPABASE_DATABASE_URL is set. Everything created is removed afterwards.
"""

import asyncio
import dataclasses
import os
import time
import uuid
from pathlib import Path

import asyncpg
import jwt
import pytest
from fastapi import Depends
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from app.auth.supabase_auth import get_supabase_auth
from app.core.config import Settings
from app.db.accounts import SqlAccountRepository, get_account_repository
from app.db.database import get_session
from app.main import create_app
from app.provisioning.service import generate_temporary_password
from app.rbac.roles import NO_ASSIGNMENTS, Assignments, SocietyAssignment
from tests.auth_fakes import FakeSupabaseAuth
from tests.test_permissions import PERSONAS as MATRIX_PERSONAS
from tests.test_permissions import TABLE_4

DB_URL = os.getenv("TEST_SUPABASE_DATABASE_URL")
JWT_SECRET = "access-matrix-test-secret-at-least-32-chars"
PREFIX = "access-matrix-"

needs_db = pytest.mark.skipif(not DB_URL, reason="set TEST_SUPABASE_DATABASE_URL to run")

PUBLIC = "public"
OWN_ACCOUNT = "own account"  # every signed-in user, on their own data (FR-006, FR-012, FR-013)


@dataclasses.dataclass(frozen=True)
class Endpoint:
    rule: str  # PUBLIC, OWN_ACCOUNT or a row of Table 4
    success: int = 200
    params: dict | None = None
    body: dict | None = None
    # Works before the temporary password is changed (FR-006).
    with_temporary_password: bool = False


ENDPOINTS = {
    ("GET", "/api/v1/health"): Endpoint(PUBLIC),
    ("GET", "/api/v1/universities/lookup"): Endpoint(PUBLIC, params={"code": "DSU"}),
    ("POST", "/api/v1/auth/sign-in"): Endpoint(PUBLIC),
    ("GET", "/api/v1/me"): Endpoint(OWN_ACCOUNT, with_temporary_password=True),
    ("PATCH", "/api/v1/me"): Endpoint(OWN_ACCOUNT, body={"full_name": "Changed Name"}),
    ("POST", "/api/v1/me/password"): Endpoint(
        OWN_ACCOUNT, success=204, with_temporary_password=True
    ),
    ("GET", "/api/v1/dashboard"): Endpoint(OWN_ACCOUNT),
    ("GET", "/api/v1/university/sign-in-policy"): Endpoint(
        "Manage university structure and profile"
    ),
    ("PUT", "/api/v1/university/sign-in-policy"): Endpoint(
        "Manage university structure and profile",
        body={"max_failed_attempts": 4, "lock_minutes": 20},
    ),
}

# "SP/SO" is two roles: president (already in MATRIX_PERSONAS) and organizer.
ORGANIZER = SocietyAssignment(uuid.uuid4(), "Debate Society", "organizer")
PERSONAS = MATRIX_PERSONAS | {
    "society organizer": ("student", Assignments(societies=(ORGANIZER,))),
}
# The Table 4 columns of each persona: role + responsibility.
TABLE_COLUMNS = ["UA", "ES", "DH", "T", "S", "SP/SO", "EST"]
PERSONA_COLUMNS = {
    "admin": {"UA"},
    "teacher": {"T"},
    "student": {"S"},
    "department head": {"T", "DH"},
    "events supervisor": {"T", "ES"},
    "society president": {"S", "SP/SO"},
    "society organizer": {"S", "SP/SO"},
    "student event staff": {"S", "EST"},
    "teacher event staff": {"T", "EST"},
}
# Callers that are refused whatever their role: (status, error code).
REFUSED = {
    "no token": (401, "unauthenticated"),
    "invalid token": (401, "unauthenticated"),
    "expired token": (401, "unauthenticated"),
    "no profile": (403, "access_denied"),
    "deactivated admin": (403, "access_denied"),
    "admin of a suspended university": (403, "access_denied"),
    "admin with a temporary password": (403, "password_change_required"),
}
CALLERS = [*PERSONAS, *REFUSED]


def expected(endpoint: Endpoint, caller: str) -> tuple[int, str | None]:
    """(status, error code) according to Table 4 and the status code rules (RBAC-05)."""
    allowed = (endpoint.success, None)
    if endpoint.rule == PUBLIC:
        return allowed
    if caller in REFUSED:
        if caller == "admin with a temporary password" and endpoint.with_temporary_password:
            return allowed
        return REFUSED[caller]
    if endpoint.rule == OWN_ACCOUNT:
        return allowed
    cells = dict(zip(TABLE_COLUMNS, TABLE_4[endpoint.rule].split(), strict=True))
    if any(cells[column] != "-" for column in PERSONA_COLUMNS[caller]):
        return allowed
    return 403, "forbidden"


def api_endpoints() -> set[tuple[str, str]]:
    return {
        (method, route.path)
        for route in create_app(Settings(_env_file=None)).routes
        if isinstance(route, APIRoute)
        for method in route.methods
    }


def sql(statement, *args):
    async def run():
        conn = await asyncpg.connect(DB_URL, timeout=5)
        try:
            return await conn.fetch(statement, *args)
        finally:
            await conn.close()

    return asyncio.run(run())


@dataclasses.dataclass
class World:
    client: TestClient
    users: dict[str, uuid.UUID]
    emails: dict[str, str]
    supabase: FakeSupabaseAuth

    def headers(self, caller: str) -> dict[str, str]:
        device = {"X-Device-Id": uuid.uuid4().hex}
        if caller == "no token":
            return device
        secret, expires_in = JWT_SECRET, 600
        if caller == "invalid token":
            secret = "signed-by-someone-else-with-another-secret"
        if caller == "expired token":
            expires_in = -3600
        claims = {
            "sub": str(self.users.get(caller, self.users["admin"])),
            "aud": "authenticated",
            "exp": int(time.time()) + expires_in,
        }
        token = jwt.encode(claims, secret, algorithm="HS256")
        return device | {"Authorization": f"Bearer {token}"}

    def call(self, method: str, path: str, caller: str):
        endpoint = ENDPOINTS[method, path]
        body = endpoint.body
        email = self.emails.get(caller, self.emails["admin"])
        password = self.supabase.logins[email][1]
        if path == "/api/v1/auth/sign-in":
            body = {"email": email, "password": password}
        elif path == "/api/v1/me/password":
            body = {"current_password": password, "new_password": generate_temporary_password()}
        return self.client.request(
            method, path, params=endpoint.params, json=body, headers=self.headers(caller)
        )


@pytest.fixture(scope="module")
def world():
    suspended = uuid.uuid4()
    code = f"Z{suspended.hex[:6].upper()}"
    dsu = sql("select id from public.universities where code = 'DSU'")[0]["id"]
    policy_before = sql(
        "select max_failed_attempts, lock_minutes from public.university_sign_in_policies "
        "where university_id = $1",
        dsu,
    )
    accounts = {name: (role, "active", False, dsu) for name, (role, _) in PERSONAS.items()} | {
        "deactivated admin": ("university_admin", "inactive", False, dsu),
        "admin of a suspended university": ("university_admin", "active", False, suspended),
        "admin with a temporary password": ("university_admin", "active", True, dsu),
    }
    users = {name: uuid.uuid4() for name in [*accounts, "no profile"]}
    emails = {name: f"{PREFIX}{users[name].hex[:10]}@dsu.edu.pk" for name in accounts}
    supabase = FakeSupabaseAuth(
        {emails[name]: (users[name], generate_temporary_password()) for name in accounts}
    )
    assignments = {users[name]: held for name, (_, held) in PERSONAS.items()}

    class Accounts(SqlAccountRepository):
        # The assignment tables do not exist yet, so only the assignments are test data.
        async def get_assignments(self, user_id, university_id):
            return assignments.get(user_id, NO_ASSIGNMENTS)

    app = create_app(
        Settings(
            _env_file=None,
            database_url=DB_URL,
            supabase_jwt_secret=JWT_SECRET,
            rate_limit_login_per_minute=10_000,
        )
    )
    app.dependency_overrides[get_supabase_auth] = lambda: supabase
    app.dependency_overrides[get_account_repository] = lambda session=Depends(  # noqa: B008
        get_session
    ): Accounts(session)

    try:
        sql(
            "insert into public.universities (id, name, code, country, domain, status) "
            "values ($1, $2, $3, 'PK', $4, 'inactive')",
            suspended,
            f"Access Matrix {code}",
            code,
            f"{code.lower()}.edusync.test",
        )
        for name, (role, status, temporary, university) in accounts.items():
            sql("insert into auth.users (id) values ($1)", users[name])
            sql(
                "insert into public.profiles (id, university_id, email, full_name, role, status, "
                "must_change_password) values ($1, $2, $3, 'Access Matrix', $4, $5, $6)",
                users[name],
                university,
                emails[name],
                role,
                status,
                temporary,
            )
        with TestClient(app) as client:
            yield World(client, users, emails, supabase)
    finally:
        sql("delete from public.profiles where id = any($1)", list(users.values()))
        sql("delete from auth.users where id = any($1)", list(users.values()))
        sql("delete from public.universities where id = $1", suspended)
        sql("delete from public.university_sign_in_policies where university_id = $1", dsu)
        for row in policy_before:
            sql(
                "insert into public.university_sign_in_policies "
                "(university_id, max_failed_attempts, lock_minutes) values ($1, $2, $3)",
                dsu,
                *row,
            )


@pytest.fixture(scope="module")
def results():
    """(method, path) -> caller -> (status, as expected). Written as a report at the end."""
    collected: dict[tuple[str, str], dict[str, tuple[int, bool]]] = {}
    yield collected
    if target := os.getenv("ACCESS_REPORT"):
        Path(target).write_text(report(collected), encoding="utf-8")


def report(results) -> str:
    endpoints = sorted(api_endpoints(), key=lambda e: (e[1], e[0]))
    tested = [e for e in endpoints if set(results.get(e, {})) == set(CALLERS)]
    wrong = [
        f"{e[0]} {e[1]} as {caller}: {status}"
        for e, answers in results.items()
        for caller, (status, ok) in answers.items()
        if not ok
    ]
    untested = [f"{m} {p}" for m, p in endpoints if (m, p) not in tested]
    used = {e.rule for e in ENDPOINTS.values()}
    waiting = [row for row in TABLE_4 if row not in used]

    def bullets(items):
        return [f"- {item}" for item in items] or ["- none"]

    lines = [
        "# Endpoint access report (RBAC-T1)",
        "",
        "Written by `backend/tests/test_access_matrix_db.py` from the answers of the API.",
        "",
        f"- Endpoints called by all {len(CALLERS)} kinds of caller: **{len(tested)} of "
        f"{len(endpoints)} ({100 * len(tested) // len(endpoints)}%)**",
        f"- Calls: {sum(map(len, results.values()))}, not as expected: {len(wrong)}",
        f"- Rows of SRS Table 4 with an endpoint: {len(TABLE_4) - len(waiting)} of {len(TABLE_4)}",
        "",
        "| Caller | " + " | ".join(f"`{m} {p.removeprefix('/api/v1')}`" for m, p in endpoints),
        "|---" * (len(endpoints) + 1),
    ]
    for caller in CALLERS:
        cells = []
        for endpoint in endpoints:
            status, ok = results.get(endpoint, {}).get(caller, ("not tested", True))
            cells.append(f"{status}" if ok else f"**{status} WRONG**")
        lines.append(f"| {caller} | " + " | ".join(cells))
    lines = [line + " |" if line.startswith("|") else line for line in lines]
    lines += ["", "## Untested endpoints", "", *bullets(untested)]
    lines += ["", "## Answers that do not match", "", *bullets(wrong)]
    lines += ["", "## Table 4 rows without an endpoint yet", "", *bullets(waiting)]
    return "\n".join(lines) + "\n"


def test_every_endpoint_is_in_this_test():
    assert set(ENDPOINTS) == api_endpoints()


@needs_db
@pytest.mark.parametrize("caller", CALLERS)
@pytest.mark.parametrize(("method", "path"), ENDPOINTS, ids=lambda value: value)
def test_the_answer_follows_table_4(world, results, method, path, caller):
    if caller == "admin with a temporary password":
        # An earlier call may have changed that password; each call starts with it again.
        sql(
            "update public.profiles set must_change_password = true where id = $1",
            world.users[caller],
        )
    response = world.call(method, path, caller)

    code = response.json()["code"] if response.status_code >= 400 else None
    want = expected(ENDPOINTS[method, path], caller)
    results.setdefault((method, path), {})[caller] = (
        response.status_code,
        (response.status_code, code) == want,
    )
    assert (response.status_code, code) == want


def _protected():
    return [key for key, endpoint in ENDPOINTS.items() if endpoint.rule != PUBLIC]


@needs_db
def test_deactivation_stops_every_endpoint_from_the_next_request(world):
    user = world.users["admin"]
    for method, path in _protected():
        response = world.call(method, path, "admin")
        assert response.status_code == ENDPOINTS[method, path].success, (method, path)
    try:
        sql("update public.profiles set status = 'inactive' where id = $1", user)
        for method, path in _protected():
            response = world.call(method, path, "admin")
            assert response.status_code == 403, (method, path)
            assert response.json()["code"] == "access_denied"
    finally:
        sql("update public.profiles set status = 'active' where id = $1", user)
    assert world.call("GET", "/api/v1/dashboard", "admin").status_code == 200


@needs_db
def test_a_role_change_moves_a_user_to_the_new_row_from_the_next_request(world):
    user, path = world.users["teacher"], "/api/v1/university/sign-in-policy"
    headers = world.headers("teacher")  # one token for all requests
    body = {"max_failed_attempts": 8, "lock_minutes": 33}
    saved = (
        "select max_failed_attempts from public.university_sign_in_policies "
        "where university_id = (select university_id from public.profiles where id = $1)"
    )

    def put(attempts):
        return world.client.put(
            path, json=body | {"max_failed_attempts": attempts}, headers=headers
        ).status_code

    try:
        assert put(8) == 403
        sql("update public.profiles set role = 'university_admin' where id = $1", user)
        assert put(8) == 200
        dashboard = world.client.get("/api/v1/dashboard", headers=headers).json()
        assert dashboard["role"] == "university_admin"

        sql("update public.profiles set role = 'student' where id = $1", user)
        assert put(9) == 403
        assert world.client.get("/api/v1/dashboard", headers=headers).json()["role"] == "student"
        assert sql(saved, user)[0][0] == 8  # the refused change was not written
    finally:
        sql("update public.profiles set role = 'teacher' where id = $1", user)
