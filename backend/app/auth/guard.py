import datetime as dt
import logging
import math

from app.auth.lockout import LockoutPolicy, LockoutStore, normalise_email
from app.auth.supabase_auth import LoginBanned, Session, SupabaseAuth, WrongPassword
from app.core.errors import ApiError

logger = logging.getLogger(__name__)

GENERIC_FAILURE = "We could not sign you in. Check your details and try again."


def account_locked(seconds: int) -> ApiError:
    minutes = max(1, math.ceil(seconds / 60))
    unit = "minute" if minutes == 1 else "minutes"
    return ApiError(
        429,
        "account_locked",
        f"Too many failed attempts. Try again in {minutes} {unit}.",
        headers={"Retry-After": str(seconds)},
    )


def invalid_credentials() -> ApiError:
    return ApiError(401, "invalid_credentials", GENERIC_FAILURE)


def utc_now() -> dt.datetime:
    return dt.datetime.now(dt.UTC)


async def check_password(
    email: str,
    password: str,
    *,
    store: LockoutStore,
    auth: SupabaseAuth,
    policy: LockoutPolicy,
    now: dt.datetime | None = None,
) -> Session:
    """The Supabase session for a correct password, or a 401 / 429 ApiError."""
    now = now or utc_now()
    email = normalise_email(email)

    record = await store.get(email)
    if record is not None and (seconds := record.seconds_locked(now)):
        raise account_locked(seconds)

    try:
        session = await auth.sign_in(email, password)
    except WrongPassword:
        record = await store.record_failure(email, now, policy)
        seconds = record.seconds_locked(now)
        if not seconds:
            raise invalid_credentials() from None
        logger.warning("Sign-in locked after %s failed attempts", record.failures)
        user_id = await store.user_id_for(email)
        if user_id is not None:
            await auth.ban(user_id, math.ceil(policy.lock.total_seconds() / 60))
        raise account_locked(seconds) from None
    except LoginBanned:
        # Banned in Supabase but not locked here (e.g. the lock was cleared by hand).
        raise account_locked(math.ceil(policy.lock.total_seconds())) from None

    if record is not None:
        await store.clear(email)
    return session
