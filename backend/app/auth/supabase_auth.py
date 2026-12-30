import logging
import uuid
from collections.abc import AsyncIterator
from dataclasses import dataclass
from typing import Annotated

import httpx
from fastapi import Depends

from app.core.config import Settings, get_settings
from app.core.errors import ApiError

logger = logging.getLogger(__name__)


@dataclass(frozen=True)
class Session:
    access_token: str
    refresh_token: str
    expires_in: int
    token_type: str = "bearer"


class WrongPassword(Exception):
    """The email and password do not match a login."""


class LoginBanned(Exception):
    """Supabase refuses the login for now (we ban it while it is locked)."""


class PasswordRejected(Exception):
    """Supabase refused the new password (too weak, or the same as before)."""

    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


def _error_code(response: httpx.Response) -> str:
    try:
        body = response.json()
    except ValueError:
        return ""
    if not isinstance(body, dict):
        return ""
    return str(body.get("error_code") or body.get("code") or body.get("error") or "")


def unavailable() -> ApiError:
    return ApiError(503, "service_unavailable", "Sign-in is not available right now.")


class SupabaseAuth:
    def __init__(
        self,
        auth_url: str,
        service_role_key: str,
        *,
        timeout: float = 10.0,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._client = httpx.AsyncClient(
            base_url=auth_url.rstrip("/"),
            headers={"apikey": service_role_key},
            timeout=timeout,
            transport=transport,
        )
        self._admin_headers = {"Authorization": f"Bearer {service_role_key}"}

    async def sign_in(self, email: str, password: str) -> Session:
        try:
            response = await self._client.post(
                "/token",
                params={"grant_type": "password"},
                json={"email": email, "password": password},
            )
        except httpx.HTTPError as exc:
            logger.error("Supabase Auth sign-in failed: %s", type(exc).__name__)
            raise unavailable() from None
        if response.status_code == 200:
            body = response.json()
            return Session(
                access_token=body["access_token"],
                refresh_token=body["refresh_token"],
                expires_in=int(body.get("expires_in", 3600)),
                token_type=body.get("token_type", "bearer"),
            )
        code = _error_code(response)
        if code == "user_banned":
            raise LoginBanned
        if response.status_code in (400, 401, 403, 422):
            # Wrong password, unknown email, unconfirmed email: all look the same.
            raise WrongPassword
        if response.status_code == 429:
            raise ApiError(429, "rate_limited", "Too many requests. Please try again later.")
        logger.error("Supabase Auth sign-in returned HTTP %s", response.status_code)
        raise unavailable()

    async def _update_user(self, user_id: uuid.UUID, body: dict) -> httpx.Response:
        try:
            return await self._client.put(
                f"/admin/users/{user_id}", json=body, headers=self._admin_headers
            )
        except httpx.HTTPError as exc:
            logger.error("Supabase Auth admin update failed: %s", type(exc).__name__)
            raise unavailable() from None

    async def set_password(self, user_id: uuid.UUID, password: str) -> None:
        response = await self._update_user(user_id, {"password": password})
        if response.status_code == 200:
            return
        code = _error_code(response)
        if code in ("weak_password", "same_password"):
            raise PasswordRejected(code)
        logger.error("Supabase Auth refused the password change (HTTP %s)", response.status_code)
        raise unavailable()

    async def ban(self, user_id: uuid.UUID, minutes: int) -> None:
        """Supabase refuses this login, even with the right password, for `minutes`."""
        response = await self._update_user(user_id, {"ban_duration": f"{minutes}m"})
        if response.status_code != 200:
            logger.error("Supabase Auth refused to lock the login (HTTP %s)", response.status_code)

    async def aclose(self) -> None:
        await self._client.aclose()


async def get_supabase_auth(
    settings: Annotated[Settings, Depends(get_settings)],
) -> AsyncIterator[SupabaseAuth]:
    key = settings.supabase_service_role_key
    if settings.supabase_auth_url is None or key is None:
        raise unavailable()
    client = SupabaseAuth(settings.supabase_auth_url, key.get_secret_value())
    try:
        yield client
    finally:
        await client.aclose()


SupabaseAuthClient = Annotated[SupabaseAuth, Depends(get_supabase_auth)]
