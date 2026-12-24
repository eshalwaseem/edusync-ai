"""PLT-03 (NFR-012, SEC-05): server-side validation by type, length, format and
allowed values, with one safe error format and a request size limit."""

import pytest
from fastapi import APIRouter
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.validation import (
    EmailAddress,
    LongText,
    Password,
    PersonName,
    PhoneNumber,
    RequestModel,
    Role,
    SearchQuery,
    UniversityCode,
)
from app.main import create_app

SECRET_LOOKING = "Sup3rSecretValue!xyz"


class ExampleRequest(RequestModel):
    email: EmailAddress
    full_name: PersonName
    role: Role
    university_code: UniversityCode
    phone: PhoneNumber | None = None
    bio: LongText | None = None
    password: Password | None = None


VALID = {
    "email": "  Se231028@DSU.edu.pk ",
    "full_name": "  Eshaal Waseem ",
    "role": "student",
    "university_code": "dsu",
    "phone": "+92 300 1234567",
    "bio": "Line one\nLine two",
}


def make_client(max_body_bytes: int = 1_048_576) -> TestClient:
    # Small endpoints used only by these tests.
    router = APIRouter()

    @router.post("/api/v1/test-validation")
    async def create(body: ExampleRequest) -> dict:
        return body.model_dump()

    @router.get("/api/v1/test-search")
    async def search(q: SearchQuery = "") -> dict:
        return {"q": q}

    app = create_app(Settings(_env_file=None, max_request_body_bytes=max_body_bytes))
    app.include_router(router)
    return TestClient(app)


@pytest.fixture
def client():
    return make_client()


@pytest.fixture
def small_limit_client():
    return make_client(max_body_bytes=2048)


def _invalid(client, body, field):
    response = client.post("/api/v1/test-validation", json=body)
    assert response.status_code == 422, response.text
    payload = response.json()
    assert payload["code"] == "validation_failed"
    assert payload["request_id"]
    assert field in [f["field"] for f in payload["details"]["fields"]]
    return response


def test_valid_input_is_accepted_and_normalised(client):
    response = client.post("/api/v1/test-validation", json=VALID)

    assert response.status_code == 200
    body = response.json()
    assert body["email"] == "se231028@dsu.edu.pk"  # trimmed, lower case
    assert body["full_name"] == "Eshaal Waseem"  # trimmed
    assert body["university_code"] == "DSU"  # upper case
    assert body["bio"] == "Line one\nLine two"  # new lines kept in long text


# --- type ----------------------------------------------------------------------


@pytest.mark.parametrize(
    ("field", "value"),
    [("role", 5), ("full_name", ["a"]), ("email", None), ("university_code", {"x": 1})],
)
def test_wrong_type_is_refused(client, field, value):
    _invalid(client, {**VALID, field: value}, field)


def test_missing_required_field_is_refused(client):
    body = {k: v for k, v in VALID.items() if k != "email"}
    _invalid(client, body, "email")


# --- length --------------------------------------------------------------------


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("full_name", "a" * 101),
        ("full_name", "   "),  # empty after trimming
        ("email", "a" * 250 + "@dsu.edu.pk"),
        ("bio", "x" * 5001),
        ("password", "short"),
        ("password", "p" * 73),
    ],
)
def test_too_long_or_too_short_is_refused(client, field, value):
    _invalid(client, {**VALID, field: value}, field)


# --- format --------------------------------------------------------------------


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("email", "not-an-email"),
        ("email", "two@@dsu.edu.pk"),
        ("email", "no-domain@localhost"),
        ("university_code", "DS"[:1]),  # too short
        ("university_code", "DSU-01"),  # not letters or digits
        ("phone", "call me"),
        ("full_name", "Eshaal\x00Waseem"),  # control character
        ("full_name", "Eshaal\nWaseem"),  # names are one line
        ("bio", "hello\x1b[31m"),  # escape code
    ],
)
def test_wrong_format_is_refused(client, field, value):
    _invalid(client, {**VALID, field: value}, field)


# --- allowed values ------------------------------------------------------------


@pytest.mark.parametrize("role", ["admin", "superuser", "Student", ""])
def test_values_outside_the_allowed_list_are_refused(client, role):
    _invalid(client, {**VALID, "role": role}, "role")


def test_unknown_fields_are_refused(client):
    # A client must never be able to set fields such as university_id or status.
    _invalid(client, {**VALID, "university_id": "anything"}, "university_id")


def test_query_parameters_are_validated_too(client):
    assert client.get("/api/v1/test-search", params={"q": " maths "}).json() == {"q": "maths"}
    response = client.get("/api/v1/test-search", params={"q": "x" * 101})
    assert response.status_code == 422


# --- safe errors ---------------------------------------------------------------


def test_errors_never_echo_the_submitted_values(client):
    response = _invalid(client, {**VALID, "role": SECRET_LOOKING}, "role")

    assert SECRET_LOOKING not in response.text
    assert "Traceback" not in response.text


def test_broken_json_gets_the_standard_422(client):
    response = client.post(
        "/api/v1/test-validation",
        content=b'{"email": "a@dsu.edu.pk", ',
        headers={"Content-Type": "application/json"},
    )

    assert response.status_code == 422
    assert response.json()["code"] == "validation_failed"


# --- size ------------------------------------------------------------------------


def test_oversized_body_gets_the_standard_413(small_limit_client):
    response = small_limit_client.post("/api/v1/test-validation", json={**VALID, "bio": "x" * 4000})

    assert response.status_code == 413
    body = response.json()
    assert body["code"] == "payload_too_large"
    assert body["request_id"] == response.headers["X-Request-ID"]


def test_oversized_body_without_a_declared_size_is_refused(small_limit_client):
    def chunks():
        yield b'{"bio": "'
        yield b"x" * 3000
        yield b'"}'

    response = small_limit_client.post(
        "/api/v1/test-validation",
        content=chunks(),
        headers={"Content-Type": "application/json"},
    )

    assert response.status_code == 413
    assert response.json()["code"] == "payload_too_large"
