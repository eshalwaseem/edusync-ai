"""Minimal client for the Supabase Auth admin API (server only, service role key)."""

import logging
import uuid

import httpx

from app.provisioning.models import duplicate

logger = logging.getLogger(__name__)


class AuthAdminError(Exception):
    """Supabase Auth refused or failed a request. Never carries secrets."""


class SupabaseAuthAdmin:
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
            headers={"apikey": service_role_key, "Authorization": f"Bearer {service_role_key}"},
            timeout=timeout,
            transport=transport,
        )

    async def create_user(self, email: str, password: str) -> uuid.UUID:
        """Create a confirmed login. Raises ProvisioningError if the email is taken."""
        response = await self._client.post(
            "/admin/users",
            json={"email": email, "password": password, "email_confirm": True},
        )
        if response.status_code in (200, 201):
            return uuid.UUID(response.json()["id"])
        if _is_email_taken(response):
            raise duplicate("admin_email")
        logger.error("Supabase Auth create_user failed with HTTP %s", response.status_code)
        raise AuthAdminError(
            f"Supabase Auth refused to create the user (HTTP {response.status_code})"
        )

    async def delete_user(self, user_id: uuid.UUID) -> None:
        response = await self._client.delete(f"/admin/users/{user_id}")
        if response.status_code not in (200, 204, 404):
            raise AuthAdminError(
                f"Supabase Auth refused to delete the user (HTTP {response.status_code})"
            )

    async def aclose(self) -> None:
        await self._client.aclose()


def _is_email_taken(response: httpx.Response) -> bool:
    if response.status_code not in (400, 409, 422):
        return False
    try:
        body = response.json()
    except ValueError:
        return False
    text = " ".join(str(body.get(k, "")) for k in ("error_code", "code", "msg", "message"))
    return "email_exists" in text or "already been registered" in text
