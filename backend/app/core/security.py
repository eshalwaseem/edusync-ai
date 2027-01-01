import asyncio
import logging
import uuid
from dataclasses import dataclass
from typing import Annotated, Any

import jwt
from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.config import Settings
from app.core.errors import ApiError

logger = logging.getLogger(__name__)

_LEEWAY_SECONDS = 30
_ASYMMETRIC_ALGORITHMS = ["ES256", "RS256", "EdDSA"]

_bearer = HTTPBearer(auto_error=False)


@dataclass(frozen=True)
class AuthenticatedUser:
    """The caller, as proven by a valid access token."""

    user_id: uuid.UUID
    email: str | None
    session_id: uuid.UUID | None = None


class TokenVerifier:
    def __init__(
        self,
        *,
        audience: str,
        issuer: str | None,
        secret: str | None = None,
        jwks_client: jwt.PyJWKClient | None = None,
    ) -> None:
        self._audience = audience
        self._issuer = issuer
        self._secret = secret
        self._jwks_client = jwks_client

    @classmethod
    def from_settings(cls, settings: Settings) -> "TokenVerifier | None":
        """None when neither SUPABASE_URL nor SUPABASE_JWT_SECRET is set."""
        auth_url = settings.supabase_auth_url
        secret = (
            settings.supabase_jwt_secret.get_secret_value()
            if settings.supabase_jwt_secret
            else None
        )
        if not auth_url and not secret:
            return None
        jwks_client = (
            jwt.PyJWKClient(
                f"{auth_url}/.well-known/jwks.json",
                cache_keys=True,
                lifespan=600,
                timeout=5,
            )
            if auth_url
            else None
        )
        return cls(
            audience=settings.supabase_jwt_audience,
            issuer=auth_url,
            secret=secret,
            jwks_client=jwks_client,
        )

    async def verify(self, token: str) -> AuthenticatedUser:
        """Return the caller or raise ApiError 401. Never says which check failed."""
        try:
            header = jwt.get_unverified_header(token)
            algorithm = header.get("alg")
            if algorithm == "HS256" and self._secret:
                key: Any = self._secret
                algorithms = ["HS256"]
            elif algorithm in _ASYMMETRIC_ALGORITHMS and self._jwks_client:
                # PyJWKClient may download the key set: keep it off the event loop.
                signing_key = await asyncio.to_thread(
                    self._jwks_client.get_signing_key_from_jwt, token
                )
                key = signing_key.key
                algorithms = [algorithm]
            else:
                raise jwt.InvalidAlgorithmError(f"unsupported algorithm {algorithm!r}")

            claims = jwt.decode(
                token,
                key,
                algorithms=algorithms,
                audience=self._audience,
                issuer=self._issuer,
                leeway=_LEEWAY_SECONDS,
                options={"require": ["exp", "sub", "aud"], "verify_iss": bool(self._issuer)},
            )
            user_id = uuid.UUID(str(claims["sub"]))
        except (jwt.PyJWTError, ValueError) as exc:
            # Log the reason for operators; the client only sees a generic 401.
            logger.info("Access token rejected: %s", type(exc).__name__)
            raise _unauthenticated() from None

        email = claims.get("email")
        return AuthenticatedUser(
            user_id=user_id,
            email=email if isinstance(email, str) else None,
            session_id=_session_id(claims.get("session_id")),
        )


def _session_id(value: Any) -> uuid.UUID | None:
    try:
        return uuid.UUID(str(value)) if value else None
    except ValueError:
        return None


def session_ended() -> ApiError:
    """The token is valid but its session was ended (logout or revoked)."""
    return _unauthenticated()


def _unauthenticated() -> ApiError:
    return ApiError(
        401,
        "unauthenticated",
        "Please sign in again.",
        headers={"WWW-Authenticate": "Bearer"},
    )


def get_token_verifier(request: Request) -> TokenVerifier:
    verifier = getattr(request.app.state, "token_verifier", None)
    if verifier is None:
        logger.error("SUPABASE_URL or SUPABASE_JWT_SECRET is not set; cannot verify tokens")
        raise ApiError(503, "service_unavailable", "The service is temporarily unavailable.")
    return verifier


async def get_current_user(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
    verifier: Annotated[TokenVerifier, Depends(get_token_verifier)],
) -> AuthenticatedUser:
    """Dependency for every protected endpoint (IF-17)."""
    if credentials is None or credentials.scheme.lower() != "bearer" or not credentials.credentials:
        raise _unauthenticated()
    return await verifier.verify(credentials.credentials)


CurrentUser = Annotated[AuthenticatedUser, Depends(get_current_user)]
