"""QA-03 (NFR-012): sends every request of the Postman collection and checks its answer.

postman/edusync-ai.postman_collection.json is the only place where the cases are written.
Each request carries a Postman test script with the status and values it expects; this file
reads them from that script. A real database is used, because some input (a null character)
only fails there. Skipped unless TEST_SUPABASE_DATABASE_URL is set.
"""

import json
import os
import re
import time
import uuid
from pathlib import Path

import jwt
import pytest
from fastapi.testclient import TestClient

from app.auth.supabase_auth import Session, get_supabase_auth
from app.core.config import Settings
from app.main import create_app
from app.provisioning.service import generate_temporary_password
from tests.auth_fakes import FakeSupabaseAuth
from tests.test_access_matrix_db import JWT_SECRET, api_endpoints, needs_db, sql

COLLECTION = Path(__file__).parents[2] / "postman" / "edusync-ai.postman_collection.json"
FOLDERS = json.loads(COLLECTION.read_text(encoding="utf-8"))["item"]
REQUESTS = [(folder["name"], item) for folder in FOLDERS for item in folder["item"]]

_STATUS = re.compile(r"to\.have\.status\((\d+)\)")
_VALUE = re.compile(r'json\(\)\.(\w+)\)\.to\.eql\("([^"]*)"\)')


def _script(item) -> str:
    return "\n".join(item["event"][0]["script"]["exec"])


def _status(item) -> int:
    return int(_STATUS.search(_script(item))[1])


def _endpoint(item) -> tuple[str, str]:
    return item["request"]["method"], "/" + "/".join(item["request"]["url"]["path"])


def test_every_endpoint_has_valid_requests_and_invalid_ones_where_it_takes_input():
    answers = {}
    for _, item in REQUESTS:
        answers.setdefault(_endpoint(item), set()).add(_status(item))
    without_input = {
        ("GET", "/api/v1/health"),
        ("GET", "/api/v1/dashboard"),
        ("GET", "/api/v1/university/sign-in-policy"),
    }
    for endpoint in api_endpoints():
        statuses = answers.get(endpoint, set())
        assert statuses & {200, 204}, f"Add a valid request to the collection: {endpoint}"
        assert 422 in statuses or endpoint in without_input, f"Add invalid input: {endpoint}"


def test_the_collection_holds_no_secrets():
    variables = json.loads(COLLECTION.read_text(encoding="utf-8"))["variable"]
    for variable in variables:
        if variable["key"].endswith(("password", "token", "email")):
            assert variable["value"] == "", variable["key"]


@pytest.fixture(scope="module")
def postman():
    dsu = sql("select id from public.universities where code = 'DSU'")[0]["id"]
    policy_before = sql(
        "select max_failed_attempts, lock_minutes from public.university_sign_in_policies "
        "where university_id = $1",
        dsu,
    )
    users = {"student": uuid.uuid4(), "admin": uuid.uuid4()}
    variables = {"baseUrl": "", "university_code": "DSU"}
    variables["student_new_password"] = generate_temporary_password()
    for name, user_id in users.items():
        variables[f"{name}_email"] = f"postman-{user_id.hex[:10]}@dsu.edu.pk"
        variables[f"{name}_password"] = generate_temporary_password()
    logins = {
        variables[f"{name}_email"]: (user_id, variables[f"{name}_password"])
        for name, user_id in users.items()
    }

    class Supabase(FakeSupabaseAuth):
        async def sign_in(self, email, password):
            await super().sign_in(email, password)
            claims = {
                "sub": str(self.logins[email][0]),
                "aud": "authenticated",
                "exp": int(time.time()) + 3600,
            }
            return Session(jwt.encode(claims, JWT_SECRET, algorithm="HS256"), "refresh", 3600)

    supabase = Supabase(logins)
    app = create_app(
        Settings(
            _env_file=None,
            database_url=os.environ["TEST_SUPABASE_DATABASE_URL"],
            supabase_jwt_secret=JWT_SECRET,
            rate_limit_login_per_minute=10_000,
        )
    )
    app.dependency_overrides[get_supabase_auth] = lambda: supabase
    try:
        for name, user_id in users.items():
            sql("insert into auth.users (id) values ($1)", user_id)
            sql(
                "insert into public.profiles (id, university_id, email, full_name, role, "
                "must_change_password) values ($1, $2, $3, 'Postman', $4, false)",
                user_id,
                dsu,
                variables[f"{name}_email"],
                {"student": "student", "admin": "university_admin"}[name],
            )
        # Like a real server: an unexpected error is answered with 500, not raised.
        with TestClient(app, raise_server_exceptions=False) as client:
            for name in users:
                session = client.post(
                    "/api/v1/auth/sign-in",
                    json={
                        "email": variables[f"{name}_email"],
                        "password": variables[f"{name}_password"],
                    },
                )
                variables[f"{name}_token"] = session.json()["access_token"]
            yield client, variables
    finally:
        ids = list(users.values())
        sql("delete from public.profiles where id = any($1)", ids)
        sql("delete from auth.users where id = any($1)", ids)
        sql("delete from auth_guard.sign_in_failures where email = 'nobody@dsu.edu.pk'")
        sql("delete from public.university_sign_in_policies where university_id = $1", dsu)
        for row in policy_before:
            sql(
                "insert into public.university_sign_in_policies "
                "(university_id, max_failed_attempts, lock_minutes) values ($1, $2, $3)",
                dsu,
                *row,
            )


@needs_db
@pytest.mark.parametrize(
    "item", [item for _, item in REQUESTS], ids=[f"{f[:2]}{i['name']}" for f, i in REQUESTS]
)
def test_the_answer_is_what_the_collection_says(postman, item):
    client, variables = postman
    request = item["request"]

    def fill(text):
        text = text.replace("{{$guid}}", str(uuid.uuid4()))
        return re.sub(r"\{\{(\w+)\}\}", lambda match: variables[match[1]], text)

    response = client.request(
        request["method"],
        fill(request["url"]["raw"]),
        headers={header["key"]: fill(header["value"]) for header in request["header"]},
        content=fill(request["body"]["raw"]) if "body" in request else None,
    )

    assert response.status_code == _status(item), response.text
    for field, value in _VALUE.findall(_script(item)):
        assert response.json()[field] == value
    if response.status_code >= 400:
        assert set(response.json()) == {"code", "message", "details", "request_id"}
