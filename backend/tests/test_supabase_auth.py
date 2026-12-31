import asyncio
import json
import uuid

import httpx
import pytest

from app.auth.supabase_auth import (
    LoginBanned,
    PasswordRejected,
    SupabaseAuth,
    WrongPassword,
)
from app.core.errors import ApiError

KEY = "service-role-key-for-tests"
USER = uuid.uuid4()


def _client(handler):
    return SupabaseAuth(
        "https://test-project.supabase.co/auth/v1", KEY, transport=httpx.MockTransport(handler)
    )


def _run(coro):
    return asyncio.run(coro)


def test_sign_in_sends_the_password_grant_and_reads_the_session():
    seen = {}

    def handler(request):
        seen["url"] = str(request.url)
        seen["body"] = json.loads(request.content)
        seen["apikey"] = request.headers["apikey"]
        return httpx.Response(
            200,
            json={
                "access_token": "a",
                "refresh_token": "r",
                "expires_in": 3600,
                "token_type": "bearer",
            },
        )

    session = _run(_client(handler).sign_in("x@dsu.edu.pk", "pw"))

    assert seen["url"].endswith("/auth/v1/token?grant_type=password")
    assert seen["body"] == {"email": "x@dsu.edu.pk", "password": "pw"}
    assert seen["apikey"] == KEY
    assert (session.access_token, session.refresh_token, session.expires_in) == ("a", "r", 3600)


@pytest.mark.parametrize(
    "error_code", ["invalid_credentials", "email_not_confirmed", "validation_failed"]
)
def test_refusals_all_read_as_wrong_password(error_code):
    def handler(request):
        return httpx.Response(400, json={"error_code": error_code, "msg": "no"})

    with pytest.raises(WrongPassword):
        _run(_client(handler).sign_in("x@dsu.edu.pk", "pw"))


def test_banned_login_is_reported():
    def handler(request):
        return httpx.Response(400, json={"error_code": "user_banned"})

    with pytest.raises(LoginBanned):
        _run(_client(handler).sign_in("x@dsu.edu.pk", "pw"))


def test_supabase_rate_limit_becomes_429():
    with pytest.raises(ApiError) as error:
        _run(_client(lambda r: httpx.Response(429, json={})).sign_in("x@dsu.edu.pk", "pw"))
    assert error.value.status_code == 429


@pytest.mark.parametrize("status", [500, 502, 503])
def test_supabase_failure_becomes_503(status):
    with pytest.raises(ApiError) as error:
        _run(_client(lambda r: httpx.Response(status)).sign_in("x@dsu.edu.pk", "pw"))
    assert error.value.status_code == 503


def test_network_failure_becomes_503_without_leaking_details():
    def handler(request):
        raise httpx.ConnectError("boom with secret details")

    with pytest.raises(ApiError) as error:
        _run(_client(handler).sign_in("x@dsu.edu.pk", "pw"))
    assert error.value.status_code == 503
    assert "secret" not in error.value.message


def test_set_password_uses_the_admin_api():
    seen = {}

    def handler(request):
        seen["method"] = request.method
        seen["path"] = request.url.path
        seen["auth"] = request.headers["authorization"]
        seen["body"] = json.loads(request.content)
        return httpx.Response(200, json={"id": str(USER)})

    _run(_client(handler).set_password(USER, "New-Pass-1"))

    assert seen == {
        "method": "PUT",
        "path": f"/auth/v1/admin/users/{USER}",
        "auth": f"Bearer {KEY}",
        "body": {"password": "New-Pass-1"},
    }


@pytest.mark.parametrize("reason", ["weak_password", "same_password"])
def test_rejected_new_password_is_reported(reason):
    def handler(request):
        return httpx.Response(422, json={"error_code": reason})

    with pytest.raises(PasswordRejected) as error:
        _run(_client(handler).set_password(USER, "x"))
    assert error.value.reason == reason


def test_ban_sends_the_lock_duration():
    seen = {}

    def handler(request):
        seen["body"] = json.loads(request.content)
        return httpx.Response(200, json={})

    _run(_client(handler).ban(USER, 15))
    assert seen["body"] == {"ban_duration": "15m"}
