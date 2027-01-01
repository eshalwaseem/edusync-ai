import dataclasses
import time
from typing import Annotated

import jwt
import pytest
from fastapi import APIRouter, Depends
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.db.accounts import get_account_repository
from app.main import create_app
from app.rbac.permissions import Capability, Permission, require
from tests.test_auth import SECRET, SUPABASE_URL, FakeAccounts, _account, auth, make_token

USER = _account(role="student")


def _stand_in_router() -> APIRouter:
    router = APIRouter()

    @router.get("/api/v1/test-next/admin-only")
    async def admin_only(
        permission: Annotated[Permission, Depends(require(Capability.MANAGE_USERS))],
    ):
        return {"role": permission.account.role}

    return router


@pytest.fixture
def accounts():
    return FakeAccounts([USER])


@pytest.fixture
def client(accounts):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    app.include_router(_stand_in_router())
    app.dependency_overrides[get_account_repository] = lambda: accounts
    return TestClient(app)


TOKEN = auth(make_token(USER.id))


def change(accounts, **fields):
    accounts._accounts[USER.id] = dataclasses.replace(accounts._accounts[USER.id], **fields)


def test_a_promotion_applies_on_the_next_request(client, accounts):
    assert client.get("/api/v1/test-next/admin-only", headers=TOKEN).status_code == 403

    change(accounts, role="university_admin")

    response = client.get("/api/v1/test-next/admin-only", headers=TOKEN)  # same token
    assert response.status_code == 200
    assert response.json() == {"role": "university_admin"}
    assert client.get("/api/v1/me", headers=TOKEN).json()["role"] == "university_admin"


def test_a_demotion_applies_on_the_next_request(client, accounts):
    change(accounts, role="university_admin")
    assert client.get("/api/v1/test-next/admin-only", headers=TOKEN).status_code == 200

    change(accounts, role="teacher")

    response = client.get("/api/v1/test-next/admin-only", headers=TOKEN)
    assert response.status_code == 403
    assert response.json()["code"] == "forbidden"


def test_deactivation_applies_on_the_next_request(client, accounts):
    assert client.get("/api/v1/me", headers=TOKEN).status_code == 200

    change(accounts, status="inactive")

    response = client.get("/api/v1/me", headers=TOKEN)
    assert response.status_code == 403
    assert response.json()["code"] == "access_denied"


def test_reactivation_also_applies_on_the_next_request(client, accounts):
    change(accounts, status="inactive")
    assert client.get("/api/v1/me", headers=TOKEN).status_code == 403

    change(accounts, status="active")

    assert client.get("/api/v1/me", headers=TOKEN).status_code == 200


def test_a_role_written_into_the_token_is_ignored(client):
    now = int(time.time())
    claims = {
        "sub": str(USER.id),
        "aud": "authenticated",
        "iss": f"{SUPABASE_URL}/auth/v1",
        "exp": now + 600,
        "role": "university_admin",
        "app_metadata": {"role": "university_admin"},
        "user_metadata": {"role": "university_admin"},
    }
    token = auth(jwt.encode(claims, SECRET, algorithm="HS256"))
    assert client.get("/api/v1/test-next/admin-only", headers=token).status_code == 403
    assert client.get("/api/v1/me", headers=token).json()["role"] == "student"
