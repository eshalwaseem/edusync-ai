"""TEN-02: create a university and its first University Administrator (FR-015, FR-016).

Steps:
  1. Reject duplicates early (name, code, domains, admin email).
  2. Create the administrator's Supabase Auth login with a temporary password.
  3. Create the university, its domains and the admin profile in ONE database
     transaction (public.provision_university).
  4. If step 3 fails, delete the login from step 2, so nothing is left
     half-created (risk R-03).

No new deployment, database or code change is needed per university (NFR-007).
"""

import logging
import secrets
import string
import uuid
from collections.abc import Callable
from typing import Protocol

from app.provisioning.models import ProvisionedUniversity, ProvisionRequest, duplicate

logger = logging.getLogger(__name__)


class AuthAdmin(Protocol):
    async def create_user(self, email: str, password: str) -> uuid.UUID: ...

    async def delete_user(self, user_id: uuid.UUID) -> None: ...


class ProvisioningStore(Protocol):
    async def find_conflict(self, request: ProvisionRequest) -> str | None: ...

    async def create(self, request: ProvisionRequest, admin_user_id: uuid.UUID) -> uuid.UUID: ...


_PASSWORD_GROUPS = (
    string.ascii_uppercase,
    string.ascii_lowercase,
    string.digits,
    "!@#$%^&*-_=+?",
)


def generate_temporary_password(length: int = 16) -> str:
    """Random password with upper, lower, digit and symbol characters."""
    alphabet = "".join(_PASSWORD_GROUPS)
    chars = [secrets.choice(group) for group in _PASSWORD_GROUPS]
    chars += [secrets.choice(alphabet) for _ in range(length - len(chars))]
    secrets.SystemRandom().shuffle(chars)
    return "".join(chars)


async def provision_university(
    request: ProvisionRequest,
    auth: AuthAdmin,
    store: ProvisioningStore,
    password_factory: Callable[[], str] = generate_temporary_password,
) -> ProvisionedUniversity:
    field = await store.find_conflict(request)
    if field:
        raise duplicate(field)

    password = password_factory()
    admin_user_id = await auth.create_user(request.admin_email, password)

    try:
        university_id = await store.create(request, admin_user_id)
    except BaseException:
        await _remove_login(auth, admin_user_id)
        raise

    logger.info("Provisioned university %s (%s)", request.code, university_id)
    return ProvisionedUniversity(
        university_id=university_id,
        code=request.code,
        name=request.name,
        admin_user_id=admin_user_id,
        admin_email=request.admin_email,
        temporary_password=password,
    )


async def _remove_login(auth: AuthAdmin, user_id: uuid.UUID) -> None:
    try:
        await auth.delete_user(user_id)
    except Exception:
        # The university was not created, but the login could not be removed.
        logger.error(
            "Provisioning failed and Supabase Auth user %s could not be deleted; "
            "delete it in the Supabase dashboard (Authentication > Users).",
            user_id,
        )
