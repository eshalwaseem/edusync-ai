import pytest
from fastapi import APIRouter
from fastapi.testclient import TestClient

from app.auth.lockout import get_lockout_store
from app.auth.password_rules import RULE
from app.auth.supabase_auth import get_supabase_auth
from app.core.access import CurrentAccount
from app.core.config import Settings
from app.db.accounts import get_account_repository
from app.main import create_app
from tests.auth_fakes import Clock, FakeSupabaseAuth, MemoryLockoutStore
from tests.test_auth import (
    ETU,
    SECRET,
    STUDENT,
    SUPABASE_URL,
    FakeAccounts,
    _account,
    auth,
    make_token,
)

TEMPORARY = "Temp-Pass-9x!Q"
NEW = "My-Own-Password-2027"


@pytest.fixture(autouse=True)
def clock(monkeypatch):
    clock = Clock()
    monkeypatch.setattr("app.auth.guard.utc_now", clock)
    return clock


@pytest.fixture
def newcomer():
    return _account(role="teacher", must_change=True)


@pytest.fixture
def supabase(newcomer):
    return FakeSupabaseAuth(
        {newcomer.email: (newcomer.id, TEMPORARY), STUDENT.email: (STUDENT.id, "Student-Pass-1")}
    )


@pytest.fixture
def accounts(newcomer):
    return FakeAccounts([newcomer, STUDENT])


@pytest.fixture
def store(newcomer):
    return MemoryLockoutStore({newcomer.email: newcomer.id})


@pytest.fixture
def client(supabase, accounts, store):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )

    router = APIRouter()

    @router.get("/api/v1/test-protected")
    async def protected(account: CurrentAccount):
        return {"ok": True}

    app.include_router(router)
    app.dependency_overrides[get_account_repository] = lambda: accounts
    app.dependency_overrides[get_supabase_auth] = lambda: supabase
    app.dependency_overrides[get_lockout_store] = lambda: store
    return TestClient(app)


def change(client, account, current, new):
    return client.post(
        "/api/v1/me/password",
        json={"current_password": current, "new_password": new},
        headers=auth(make_token(account.id)),
    )


def test_temporary_password_blocks_every_other_endpoint(client, newcomer):
    response = client.get("/api/v1/test-protected", headers=auth(make_token(newcomer.id)))
    assert response.status_code == 403
    assert response.json()["code"] == "password_change_required"


def test_profile_still_loads_so_the_app_can_show_the_change_screen(client, newcomer):
    response = client.get("/api/v1/me", headers=auth(make_token(newcomer.id)))
    assert response.status_code == 200
    assert response.json()["must_change_password"] is True


def test_after_the_change_everything_works(client, newcomer, supabase):
    assert change(client, newcomer, TEMPORARY, NEW).status_code == 204

    assert supabase.password_sets == [(newcomer.id, NEW)]
    me = client.get("/api/v1/me", headers=auth(make_token(newcomer.id))).json()
    assert me["must_change_password"] is False
    response = client.get("/api/v1/test-protected", headers=auth(make_token(newcomer.id)))
    assert response.status_code == 200


def test_new_password_equal_to_the_temporary_one_is_refused(client, newcomer, supabase):
    response = change(client, newcomer, TEMPORARY, TEMPORARY)

    assert response.status_code == 422
    assert response.json()["code"] == "same_password"
    assert response.json()["message"] == (
        "Your new password must be different from your temporary password."
    )
    assert supabase.password_sets == []
    still_blocked = client.get("/api/v1/test-protected", headers=auth(make_token(newcomer.id)))
    assert still_blocked.status_code == 403


def test_supabase_same_password_answer_is_also_refused(client, newcomer, supabase, accounts):
    supabase.reject_new_password = "same_password"
    response = change(client, newcomer, TEMPORARY, NEW)
    assert response.status_code == 422
    assert response.json()["code"] == "same_password"
    assert (
        client.get("/api/v1/me", headers=auth(make_token(newcomer.id))).json()[
            "must_change_password"
        ]
        is True
    )


def test_weak_password_keeps_the_temporary_one_in_force(client, newcomer, supabase):
    supabase.reject_new_password = "weak_password"
    response = change(client, newcomer, TEMPORARY, "password")
    assert response.status_code == 422
    assert response.json()["code"] == "weak_password"
    me = client.get("/api/v1/me", headers=auth(make_token(newcomer.id))).json()
    assert me["must_change_password"] is True


def test_new_password_needs_8_characters(client, newcomer):
    response = change(client, newcomer, TEMPORARY, "short")
    assert response.status_code == 422
    assert response.json()["code"] == "validation_failed"


@pytest.mark.parametrize(
    "new",
    ["alllowercase-1!", "ALLUPPERCASE-1!", "NoNumberHere!!", "NoSymbolHere123"],
    ids=["no uppercase", "no lowercase", "no number", "no special character"],
)
def test_new_password_must_mix_character_types(client, newcomer, supabase, new):
    response = change(client, newcomer, TEMPORARY, new)
    assert response.status_code == 422
    assert response.json()["code"] == "weak_password"
    assert response.json()["message"] == RULE
    assert supabase.password_sets == []


def test_wrong_temporary_password_is_refused(client, newcomer, supabase):
    response = change(client, newcomer, "not-it", NEW)
    assert response.status_code == 422
    assert response.json()["code"] == "wrong_current_password"
    assert response.json()["message"] == "Your temporary password is not correct."
    assert supabase.password_sets == []


def test_three_wrong_temporary_passwords_lock_the_account(client, newcomer, supabase):
    change(client, newcomer, "guess-1", NEW)
    change(client, newcomer, "guess-2", NEW)
    response = change(client, newcomer, "guess-3", NEW)
    assert response.status_code == 429
    assert response.json()["code"] == "account_locked"
    assert supabase.bans == [(newcomer.id, 15)]


def test_ordinary_change_later_uses_the_word_current(client):
    response = change(client, STUDENT, "Student-Pass-1", "Student-Pass-1")
    assert response.json()["message"] == (
        "Your new password must be different from your current password."
    )


def test_password_change_needs_a_signed_in_user(client):
    response = client.post(
        "/api/v1/me/password", json={"current_password": TEMPORARY, "new_password": NEW}
    )
    assert response.status_code == 401


def test_password_change_touches_only_the_callers_account(client, newcomer, supabase):
    other = _account(role="teacher", must_change=True, university=ETU)
    response = client.post(
        "/api/v1/me/password",
        json={"current_password": TEMPORARY, "new_password": NEW, "user_id": str(other.id)},
        headers=auth(make_token(newcomer.id)),
    )
    assert response.status_code == 422

    assert change(client, newcomer, TEMPORARY, NEW).status_code == 204
    assert [user for user, _ in supabase.password_sets] == [newcomer.id]
