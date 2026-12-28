import json
import string
import uuid

import httpx
import pytest
from pydantic import ValidationError

from app.cli import provision_university as cli
from app.core.config import Settings
from app.provisioning.models import ProvisioningError, ProvisionRequest, duplicate
from app.provisioning.service import generate_temporary_password, provision_university
from app.provisioning.supabase_admin import AuthAdminError, SupabaseAuthAdmin

ADMIN_ID = uuid.UUID("bbbbbbbb-0000-4000-8000-000000000001")
UNIVERSITY_ID = uuid.UUID("cccccccc-0000-4000-8000-000000000001")


def make_request(**overrides) -> ProvisionRequest:
    data = {
        "name": "DHA Suffa University",
        "code": "DSU",
        "country": "PK",
        "domains": ["dsu.edu.pk"],
        "admin_email": "admin@dsu.edu.pk",
        "admin_full_name": "Ayesha Khan",
    }
    data.update(overrides)
    return ProvisionRequest(**data)


class FakeAuth:
    def __init__(self, create_error: Exception | None = None, delete_error=None) -> None:
        self.created: list[tuple[str, str]] = []
        self.deleted: list[uuid.UUID] = []
        self._create_error = create_error
        self._delete_error = delete_error

    async def create_user(self, email: str, password: str) -> uuid.UUID:
        if self._create_error:
            raise self._create_error
        self.created.append((email, password))
        return ADMIN_ID

    async def delete_user(self, user_id: uuid.UUID) -> None:
        if self._delete_error:
            raise self._delete_error
        self.deleted.append(user_id)


class FakeStore:
    def __init__(self, conflict: str | None = None, create_error: Exception | None = None):
        self.conflict = conflict
        self.create_error = create_error
        self.created_for: list[uuid.UUID] = []

    async def find_conflict(self, request: ProvisionRequest) -> str | None:
        return self.conflict

    async def create(self, request: ProvisionRequest, admin_user_id: uuid.UUID) -> uuid.UUID:
        if self.create_error:
            raise self.create_error
        self.created_for.append(admin_user_id)
        return UNIVERSITY_ID


# --- Request validation ------------------------------------------------------


def test_request_is_normalised():
    request = make_request(
        name="  DHA Suffa University ",
        code=" dsu ",
        country="pk",
        domains=["DSU.edu.pk", " cs.dsu.edu.pk ", "dsu.edu.pk"],
        admin_email="Admin@CS.dsu.edu.pk",
    )

    assert request.name == "DHA Suffa University"
    assert request.code == "DSU"
    assert request.country == "PK"
    assert request.domains == ["dsu.edu.pk", "cs.dsu.edu.pk"]
    assert request.admin_email == "admin@cs.dsu.edu.pk"


@pytest.mark.parametrize(
    "overrides",
    [
        {"code": "D"},
        {"code": "DSU-1"},
        {"country": "Pakistan"},
        {"domains": []},
        {"domains": ["not a domain"]},
        {"admin_email": "admin@gmail.com"},
        {"admin_email": "admin@notdsu.edu.pk"},
        {"name": "X"},
        {"admin_full_name": ""},
    ],
)
def test_invalid_request_is_rejected(overrides):
    with pytest.raises(ValidationError):
        make_request(**overrides)


def test_admin_email_on_a_subdomain_is_allowed():
    assert make_request(admin_email="admin@cs.dsu.edu.pk").admin_email == "admin@cs.dsu.edu.pk"


def test_unknown_fields_are_rejected():
    with pytest.raises(ValidationError):
        make_request(university_id=str(UNIVERSITY_ID))


# --- Provisioning steps ------------------------------------------------------


async def _provision(auth, store):
    return await provision_university(make_request(), auth, store, lambda: "Temp-Pass-123!")


@pytest.mark.anyio
async def test_creates_login_then_university():
    auth, store = FakeAuth(), FakeStore()

    result = await _provision(auth, store)

    assert auth.created == [("admin@dsu.edu.pk", "Temp-Pass-123!")]
    assert store.created_for == [ADMIN_ID]
    assert result.university_id == UNIVERSITY_ID
    assert result.admin_user_id == ADMIN_ID
    assert result.temporary_password == "Temp-Pass-123!"
    assert auth.deleted == []


@pytest.mark.anyio
@pytest.mark.parametrize("field", ["name", "code", "domains", "admin_email"])
async def test_duplicate_is_rejected_before_anything_is_created(field):
    auth, store = FakeAuth(), FakeStore(conflict=field)

    with pytest.raises(ProvisioningError) as caught:
        await _provision(auth, store)

    assert caught.value.code == "duplicate"
    assert caught.value.field == field
    assert auth.created == []
    assert store.created_for == []


@pytest.mark.anyio
async def test_login_is_removed_if_the_database_step_fails():
    auth, store = FakeAuth(), FakeStore(create_error=duplicate("code"))

    with pytest.raises(ProvisioningError):
        await _provision(auth, store)

    assert auth.deleted == [ADMIN_ID]


@pytest.mark.anyio
async def test_login_is_removed_on_unexpected_database_error():
    auth, store = FakeAuth(), FakeStore(create_error=RuntimeError("connection lost"))

    with pytest.raises(RuntimeError):
        await _provision(auth, store)

    assert auth.deleted == [ADMIN_ID]


@pytest.mark.anyio
async def test_original_error_is_kept_if_cleanup_also_fails(caplog):
    auth = FakeAuth(delete_error=AuthAdminError("down"))
    store = FakeStore(create_error=duplicate("name"))

    with pytest.raises(ProvisioningError):
        await _provision(auth, store)

    assert str(ADMIN_ID) in caplog.text


@pytest.mark.anyio
async def test_taken_email_in_supabase_is_a_duplicate():
    auth = FakeAuth(create_error=duplicate("admin_email"))

    with pytest.raises(ProvisioningError) as caught:
        await _provision(auth, FakeStore())

    assert caught.value.field == "admin_email"


def test_temporary_password_is_strong_and_random():
    passwords = {generate_temporary_password() for _ in range(50)}

    assert len(passwords) == 50
    for password in passwords:
        assert len(password) == 16
        assert any(c in string.ascii_uppercase for c in password)
        assert any(c in string.ascii_lowercase for c in password)
        assert any(c in string.digits for c in password)
        assert any(not c.isalnum() for c in password)


# --- Supabase Auth admin client ---------------------------------------------


def _admin(handler) -> SupabaseAuthAdmin:
    return SupabaseAuthAdmin(
        "https://abc.supabase.co/auth/v1", "service-key", transport=httpx.MockTransport(handler)
    )


@pytest.mark.anyio
async def test_admin_client_creates_confirmed_user():
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["auth"] = request.headers["authorization"]
        seen["apikey"] = request.headers["apikey"]
        seen["body"] = json.loads(request.content)
        return httpx.Response(200, json={"id": str(ADMIN_ID)})

    user_id = await _admin(handler).create_user("admin@dsu.edu.pk", "Temp-Pass-123!")

    assert user_id == ADMIN_ID
    assert seen["url"] == "https://abc.supabase.co/auth/v1/admin/users"
    assert seen["auth"] == "Bearer service-key"
    assert seen["apikey"] == "service-key"
    assert seen["body"] == {
        "email": "admin@dsu.edu.pk",
        "password": "Temp-Pass-123!",
        "email_confirm": True,
    }


@pytest.mark.anyio
@pytest.mark.parametrize(
    "body",
    [
        {"code": 422, "error_code": "email_exists", "msg": "Email address already exists"},
        {"code": 422, "msg": "A user with this email address has already been registered"},
    ],
)
async def test_admin_client_reports_taken_email(body):
    admin = _admin(lambda request: httpx.Response(422, json=body))

    with pytest.raises(ProvisioningError) as caught:
        await admin.create_user("admin@dsu.edu.pk", "x")

    assert caught.value.field == "admin_email"


@pytest.mark.anyio
async def test_admin_client_error_hides_secrets():
    admin = _admin(lambda request: httpx.Response(401, json={"msg": "invalid key"}))

    with pytest.raises(AuthAdminError) as caught:
        await admin.create_user("admin@dsu.edu.pk", "Temp-Pass-123!")

    assert "service-key" not in str(caught.value)
    assert "Temp-Pass-123!" not in str(caught.value)


@pytest.mark.anyio
async def test_admin_client_deletes_user():
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["method"], seen["url"] = request.method, str(request.url)
        return httpx.Response(200, json={})

    await _admin(handler).delete_user(ADMIN_ID)

    assert seen == {
        "method": "DELETE",
        "url": f"https://abc.supabase.co/auth/v1/admin/users/{ADMIN_ID}",
    }


# --- Command line ------------------------------------------------------------

ARGS = [
    "--name", "DHA Suffa University", "--code", "dsu", "--country", "PK",
    "--domain", "dsu.edu.pk", "--domain", "cs.dsu.edu.pk",
    "--admin-email", "admin@dsu.edu.pk", "--admin-name", "Ayesha Khan",
]  # fmt: skip


def test_cli_builds_request_from_arguments():
    request = cli.build_request(cli.parse_args(ARGS))

    assert request.code == "DSU"
    assert request.domains == ["dsu.edu.pk", "cs.dsu.edu.pk"]


def test_cli_rejects_invalid_details(capsys):
    args = [*ARGS[:-4], "--admin-email", "admin@gmail.com", "--admin-name", "Ayesha Khan"]

    assert cli.main(args, settings=Settings(_env_file=None)) == cli.EXIT_REJECTED
    assert "allowed domains" in capsys.readouterr().err


def test_cli_reports_missing_settings(capsys):
    assert cli.main(ARGS, settings=Settings(_env_file=None)) == cli.EXIT_CONFIG

    err = capsys.readouterr().err
    assert "DATABASE_URL" in err
    assert "SUPABASE_URL" in err
    assert "SUPABASE_SERVICE_ROLE_KEY" in err


def test_cli_prints_password_once(monkeypatch, capsys):
    settings = Settings(
        _env_file=None,
        database_url="postgresql://u:p@db/x",
        supabase_url="https://abc.supabase.co",
        supabase_service_role_key="service-key",
    )

    async def fake_run(request, settings):
        from app.provisioning.models import ProvisionedUniversity

        return ProvisionedUniversity(
            UNIVERSITY_ID, request.code, request.name, ADMIN_ID, request.admin_email, "Temp-1!"
        )

    monkeypatch.setattr(cli, "run", fake_run)

    assert cli.main(ARGS, settings=settings) == cli.EXIT_OK
    out = capsys.readouterr().out
    assert out.count("Temp-1!") == 1
    assert "service-key" not in out


def test_cli_reports_duplicate(monkeypatch, capsys):
    settings = Settings(
        _env_file=None,
        database_url="postgresql://u:p@db/x",
        supabase_url="https://abc.supabase.co",
        supabase_service_role_key="service-key",
    )

    async def fake_run(request, settings):
        raise duplicate("code")

    monkeypatch.setattr(cli, "run", fake_run)

    assert cli.main(ARGS, settings=settings) == cli.EXIT_REJECTED
    assert "already exists" in capsys.readouterr().err


@pytest.fixture
def anyio_backend():
    return "asyncio"
