import logging
import uuid
from typing import Annotated, Literal

from fastapi import APIRouter, Query
from pydantic import BaseModel

from app.core.errors import ApiError
from app.core.security import CurrentUser
from app.db.accounts import ACTIVE, AccountRecord, Accounts

logger = logging.getLogger(__name__)

router = APIRouter(tags=["Profile"])

Role = Literal["student", "teacher", "university_admin"]


class UniversityRef(BaseModel):
    id: uuid.UUID
    code: str
    name: str


class Responsibilities(BaseModel):
    # FR-044. Department headship arrives with the departments module.
    department_head_of: list[dict] = []


class MeResponse(BaseModel):
    id: uuid.UUID
    email: str
    full_name: str
    phone: str | None
    role: Role
    status: Literal["active", "inactive"]
    must_change_password: bool
    university: UniversityRef
    responsibilities: Responsibilities


def access_denied() -> ApiError:
    return ApiError(
        403,
        "access_denied",
        "We could not sign you in. Check your details or contact your university administrator.",
    )


def check_access(account: AccountRecord | None, university_code: str | None) -> AccountRecord:
    """All sign-in checks. Raises the same 403 for every failure."""
    if account is None:
        reason = "no_profile"
    elif account.status != ACTIVE:
        reason = "account_inactive"
    elif account.university.status != ACTIVE:
        reason = "university_suspended"
    elif university_code is not None and university_code != account.university.code:
        reason = "wrong_university"
    else:
        return account
    # The reason is for operators only (logs carry the request ID), never for the client.
    logger.info("Sign-in check refused: %s", reason)
    raise access_denied()


@router.get(
    "/me",
    response_model=MeResponse,
    summary="Get the caller's profile, role and university",
    responses={
        401: {"description": "Missing or invalid token"},
        403: {"description": "access_denied"},
        429: {"description": "Too many requests (rate_limited)"},
    },
)
async def get_me(
    user: CurrentUser,
    accounts: Accounts,
    university_code: Annotated[
        str | None,
        Query(
            max_length=32,
            description="University identified on the login screen. When given, the "
            "account must belong to it.",
        ),
    ] = None,
) -> MeResponse:
    code = university_code.strip().upper() if university_code and university_code.strip() else None
    account = check_access(await accounts.get_account(user.user_id), code)
    return MeResponse(
        id=account.id,
        email=account.email,
        full_name=account.full_name,
        phone=account.phone,
        role=account.role,
        status=account.status,
        must_change_password=account.must_change_password,
        university=UniversityRef(
            id=account.university.id,
            code=account.university.code,
            name=account.university.name,
        ),
        responsibilities=Responsibilities(),
    )
