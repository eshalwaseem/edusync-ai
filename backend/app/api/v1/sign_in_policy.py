from typing import Annotated

from fastapi import APIRouter, Depends
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import text

from app.auth.lockout import Policy
from app.core.tenant import TenantDb
from app.rbac.permissions import Capability, Permission, require

router = APIRouter(prefix="/university", tags=["University"])

ManageStructure = Annotated[Permission, Depends(require(Capability.MANAGE_STRUCTURE))]

_READ = text(
    "select max_failed_attempts, lock_minutes from public.university_sign_in_policies "
    "where university_id = :university_id"
)
_SAVE = text(
    """
    insert into public.university_sign_in_policies
        (university_id, max_failed_attempts, lock_minutes, updated_at)
    values (:university_id, :max_failed_attempts, :lock_minutes, now())
    on conflict (university_id) do update set
        max_failed_attempts = excluded.max_failed_attempts,
        lock_minutes = excluded.lock_minutes,
        updated_at = now()
    """
)


class SignInPolicyUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    max_failed_attempts: Annotated[int, Field(ge=1, le=10)]
    lock_minutes: Annotated[int, Field(ge=1, le=1440)]


class SignInPolicyResponse(SignInPolicyUpdate):
    # True while the university uses the platform default (no value saved yet).
    is_default: bool


@router.get(
    "/sign-in-policy",
    response_model=SignInPolicyResponse,
    summary="Failed sign-in limit and lock length of the caller's university",
)
async def read_sign_in_policy(
    permission: ManageStructure, db: TenantDb, default: Policy
) -> SignInPolicyResponse:
    row = (await db.execute(_READ)).first()
    if row is None:
        return SignInPolicyResponse(
            max_failed_attempts=default.max_failures,
            lock_minutes=int(default.lock.total_seconds() // 60),
            is_default=True,
        )
    return SignInPolicyResponse(max_failed_attempts=row[0], lock_minutes=row[1], is_default=False)


@router.put(
    "/sign-in-policy",
    response_model=SignInPolicyResponse,
    summary="Change the failed sign-in limit and lock length of the caller's university",
    responses={422: {"description": "Attempts must be 1-10 and minutes 1-1440"}},
)
async def save_sign_in_policy(
    permission: ManageStructure, body: SignInPolicyUpdate, db: TenantDb
) -> SignInPolicyResponse:
    """Applies from the next failed sign-in; a lock already running keeps its end time."""
    await db.execute(_SAVE, body.model_dump())
    return SignInPolicyResponse(**body.model_dump(), is_default=False)
