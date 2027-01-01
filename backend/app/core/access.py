import logging
from typing import Annotated

from fastapi import Depends

from app.core.errors import ApiError
from app.core.security import CurrentUser, session_ended
from app.db.accounts import ACTIVE, AccountRecord, Accounts

logger = logging.getLogger(__name__)


def access_denied() -> ApiError:
    return ApiError(
        403,
        "access_denied",
        "We could not sign you in. Check your details or contact your university administrator.",
    )


def refuse(reason: str) -> ApiError:
    logger.info("Access refused: %s", reason)
    return access_denied()


def check_account(account: AccountRecord | None) -> AccountRecord:
    """FR-005: no profile, inactive account or suspended university get the same 403."""
    if account is None:
        raise refuse("no_profile")
    if account.status != ACTIVE:
        raise refuse("account_inactive")
    if account.university.status != ACTIVE:
        raise refuse("university_suspended")
    return account


def password_change_required() -> ApiError:
    return ApiError(403, "password_change_required", "Choose a new password to continue.")


async def get_signed_in_account(user: CurrentUser, accounts: Accounts) -> AccountRecord:
    """Verifies the token, then loads the account from the database and checks the
    account and university status on every request (FR-011), so a suspension or
    deactivation takes effect on the user's next request.

    Also lets through an account that still has its temporary password. Use it only
    for GET /me and POST /me/password; everything else uses CurrentAccount.
    """
    if user.session_id is not None and not await accounts.session_is_active(
        user.user_id, user.session_id
    ):
        logger.info("Access refused: session_ended")
        raise session_ended()
    return check_account(await accounts.get_account(user.user_id))


async def get_current_account(
    account: Annotated[AccountRecord, Depends(get_signed_in_account)],
) -> AccountRecord:
    """Dependency for every protected endpoint (FR-011, IF-17, AUTH-08).

    As get_signed_in_account, and refuses an account that has not yet replaced the
    temporary password from its administrator (FR-006).
    """
    if account.must_change_password:
        raise password_change_required()
    return account


SignedInAccount = Annotated[AccountRecord, Depends(get_signed_in_account)]
CurrentAccount = Annotated[AccountRecord, Depends(get_current_account)]
