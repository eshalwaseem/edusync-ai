from typing import Annotated

from fastapi import APIRouter
from pydantic import BaseModel, ConfigDict, StringConstraints

from app.auth.guard import check_password
from app.auth.lockout import Lockouts, Policy
from app.auth.supabase_auth import SupabaseAuthClient
from app.core.validation import EmailAddress

router = APIRouter(prefix="/auth", tags=["Auth"])

# Passwords are passed on exactly as typed: no trimming, only a length cap.
SignInPassword = Annotated[str, StringConstraints(min_length=1, max_length=72)]


class SignInRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    email: EmailAddress
    password: SignInPassword


class SessionResponse(BaseModel):
    access_token: str
    refresh_token: str
    expires_in: int
    token_type: str


@router.post(
    "/sign-in",
    response_model=SessionResponse,
    summary="Sign in with email and password (lockout and rate limits applied)",
    responses={
        401: {"description": "Wrong email or password (invalid_credentials)"},
        429: {
            "description": "Account locked after 3 failed attempts (account_locked), "
            "or too many attempts from this device (rate_limited). See Retry-After."
        },
    },
)
async def sign_in(
    body: SignInRequest, store: Lockouts, auth: SupabaseAuthClient, policy: Policy
) -> SessionResponse:
    """AUTH-08 (FR-007, SEC-13). The app stores the returned session with Supabase
    (setSession) and then calls GET /me as before. Send an `X-Device-Id` header:
    sign-in attempts are limited per device."""
    session = await check_password(body.email, body.password, store=store, auth=auth, policy=policy)
    return SessionResponse(
        access_token=session.access_token,
        refresh_token=session.refresh_token,
        expires_in=session.expires_in,
        token_type=session.token_type,
    )
