from typing import Annotated

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, ConfigDict, StringConstraints

from app.auth.guard import check_password
from app.auth.lockout import Lockouts, Policy
from app.auth.password_rules import RULE, password_problem
from app.auth.supabase_auth import PasswordRejected, SupabaseAuthClient
from app.core.errors import ApiError
from app.db.accounts import Accounts
from app.rbac.permissions import Capability, Permission, require

router = APIRouter(tags=["Profile"])

CurrentPassword = Annotated[str, StringConstraints(min_length=1, max_length=72)]
NewPassword = Annotated[str, StringConstraints(min_length=8, max_length=72)]


class ChangePasswordRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    current_password: CurrentPassword
    new_password: NewPassword


def _same_password(temporary: bool) -> ApiError:
    which = "temporary" if temporary else "current"
    return ApiError(
        422, "same_password", f"Your new password must be different from your {which} password."
    )


@router.post(
    "/me/password",
    status_code=204,
    response_class=Response,
    summary="Change the caller's password (required at first login)",
    responses={
        401: {"description": "Missing or invalid token"},
        403: {"description": "access_denied"},
        422: {
            "description": "same_password, wrong_current_password, weak_password, "
            "or validation_failed"
        },
        429: {
            "description": "Locked after the university's limit of wrong current passwords "
            "(default 3; account_locked)"
        },
    },
)
async def change_password(
    body: ChangePasswordRequest,
    permission: Annotated[Permission, Depends(require(Capability.OWN_ACCOUNT))],
    accounts: Accounts,
    store: Lockouts,
    auth: SupabaseAuthClient,
    policy: Policy,
) -> Response:
    """AUTH-08 (FR-006). Works while must_change_password is true; every other
    endpoint refuses such an account with 403 password_change_required. The new
    password must differ from the temporary (current) one. A wrong current password
    counts towards the sign-in lockout."""
    account = permission.account
    temporary = account.must_change_password
    if body.new_password == body.current_password:
        raise _same_password(temporary)
    if problem := password_problem(body.new_password):
        raise ApiError(422, "weak_password", problem)

    try:
        await check_password(
            account.email, body.current_password, store=store, auth=auth, policy=policy
        )
    except ApiError as error:
        if error.code != "invalid_credentials":
            raise
        which = "temporary" if temporary else "current"
        raise ApiError(
            422, "wrong_current_password", f"Your {which} password is not correct."
        ) from None

    async def set_new_password() -> None:
        try:
            await auth.set_password(account.id, body.new_password)
        except PasswordRejected as rejected:
            if rejected.reason == "same_password":
                raise _same_password(temporary) from None
            raise ApiError(422, "weak_password", RULE) from None

    await accounts.complete_password_change(account.id, set_new_password)
    return Response(status_code=204)
