import dataclasses

import pytest
from fastapi import APIRouter
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from app.core.access import CurrentAccount, get_current_account, get_signed_in_account
from app.core.config import Settings
from app.db.accounts import get_account_repository
from app.main import create_app
from tests.test_auth import (
    DSU,
    IN_SUSPENDED,
    INACTIVE,
    SECRET,
    STUDENT,
    SUPABASE_URL,
    FakeAccounts,
    auth,
    make_token,
)

# Routes anyone may call without signing in. Every other /api/v1 route must use
# CurrentAccount, so account and university status are checked on every request.
PUBLIC_ROUTES = {"/api/v1/health", "/api/v1/universities/lookup", "/api/v1/auth/sign-in"}
# The only routes an account with a temporary password may use (AUTH-08).
PASSWORD_CHANGE_ROUTES = {"/api/v1/me", "/api/v1/me/password"}


def _app(accounts):
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    app = create_app(settings)

    # Stands in for any future protected endpoint (courses, dashboards, ...).
    router = APIRouter()

    @router.get("/api/v1/test-protected")
    async def protected(account: CurrentAccount):
        return {"role": account.role}

    app.include_router(router)
    app.dependency_overrides[get_account_repository] = lambda: accounts
    return app


def test_active_account_passes():
    client = TestClient(_app(FakeAccounts([STUDENT])))
    response = client.get("/api/v1/test-protected", headers=auth(make_token(STUDENT.id)))
    assert response.status_code == 200
    assert response.json() == {"role": "student"}


def test_missing_token_is_refused_before_the_database_is_used():
    client = TestClient(_app(FakeAccounts([])))
    assert client.get("/api/v1/test-protected").status_code == 401


@pytest.mark.parametrize(
    "account_id",
    [INACTIVE.id, IN_SUSPENDED.id, STUDENT.id],
    ids=["inactive-account", "suspended-university", "no-profile"],
)
def test_inactive_suspended_or_unknown_accounts_get_one_generic_403(account_id):
    client = TestClient(_app(FakeAccounts([INACTIVE, IN_SUSPENDED])))
    response = client.get("/api/v1/test-protected", headers=auth(make_token(account_id)))

    assert response.status_code == 403
    body = response.json()
    assert body["code"] == "access_denied"
    assert "inactive" not in str(body) and "suspend" not in str(body)


def test_suspension_applies_on_the_next_request_with_the_same_token():
    accounts = FakeAccounts([STUDENT])
    client = TestClient(_app(accounts))
    headers = auth(make_token(STUDENT.id))
    assert client.get("/api/v1/test-protected", headers=headers).status_code == 200

    # TEN-03 suspends the university while the user is still signed in.
    suspended = dataclasses.replace(STUDENT, university=dataclasses.replace(DSU, status="inactive"))
    accounts._accounts[STUDENT.id] = suspended
    assert client.get("/api/v1/test-protected", headers=headers).status_code == 403

    # Deactivating the account has the same effect.
    accounts._accounts[STUDENT.id] = dataclasses.replace(STUDENT, status="inactive")
    assert client.get("/api/v1/test-protected", headers=headers).status_code == 403


def _dependency_calls(dependant):
    for sub in dependant.dependencies:
        yield sub.call
        yield from _dependency_calls(sub)


def test_every_protected_route_checks_the_account():
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    app = create_app(settings)
    unchecked = []
    for route in app.routes:
        if not isinstance(route, APIRoute) or not route.path.startswith("/api/v1"):
            continue
        if route.path in PUBLIC_ROUTES:
            continue
        calls = set(_dependency_calls(route.dependant))
        allowed = {get_current_account}
        if route.path in PASSWORD_CHANGE_ROUTES:
            allowed.add(get_signed_in_account)
        if not calls & allowed:
            unchecked.append(route.path)
    assert unchecked == [], f"Use CurrentAccount (app.core.access) in: {unchecked}"


def test_temporary_password_routes_are_only_the_two_expected():
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    app = create_app(settings)
    lenient = {
        route.path
        for route in app.routes
        if isinstance(route, APIRoute)
        and get_signed_in_account in set(_dependency_calls(route.dependant))
        and get_current_account not in set(_dependency_calls(route.dependant))
    }
    assert lenient == PASSWORD_CHANGE_ROUTES
