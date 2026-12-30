import hashlib
import logging
import math
import re
import time
from collections import deque
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from typing import Literal

from starlette.requests import Request
from starlette.types import ASGIApp, Receive, Scope, Send

from app.core.config import API_V1_PREFIX, Settings
from app.core.errors import error_response

logger = logging.getLogger(__name__)

WINDOW_SECONDS = 60.0


@dataclass(frozen=True)
class RateLimitRule:
    name: str  # rules with the same name share one count
    path: str  # this path and everything below it
    limit: int  # requests per window
    # "ip": one count per client address. "caller": one count per access token, so
    # students behind one campus address do not share a limit; the address is used
    # when there is no token. "device": one count per X-Device-Id header (AUTH-08);
    # the address is used when the header is missing or malformed.
    per: Literal["ip", "caller", "device"]
    window: float = WINDOW_SECONDS

    def matches(self, path: str) -> bool:
        return path == self.path or path.startswith(self.path + "/")


def default_rules(settings: Settings) -> list[RateLimitRule]:
    login = settings.rate_limit_login_per_minute
    per_device = settings.rate_limit_sign_in_per_device
    window = settings.rate_limit_sign_in_window_minutes * 60.0
    return [
        # AUTH-08: password attempts per device, shared by sign-in and password change.
        RateLimitRule(
            "password_device", f"{API_V1_PREFIX}/auth/sign-in", per_device, "device", window
        ),
        RateLimitRule(
            "password_device", f"{API_V1_PREFIX}/me/password", per_device, "device", window
        ),
        # Per address as well, so a client cannot dodge the device limit by changing its id.
        RateLimitRule("sign_in", f"{API_V1_PREFIX}/auth/sign-in", login, "ip"),
        RateLimitRule("login_lookup", f"{API_V1_PREFIX}/universities/lookup", login, "ip"),
        RateLimitRule("login_check", f"{API_V1_PREFIX}/me", login, "caller"),
        RateLimitRule("ai", f"{API_V1_PREFIX}/ai", settings.rate_limit_ai_per_minute, "caller"),
    ]


class SlidingWindowLimiter:
    def __init__(
        self, window: float = WINDOW_SECONDS, clock: Callable[[], float] = time.monotonic
    ) -> None:
        self._window = window
        # Entries are kept as long as the longest rule needs them.
        self._longest_window = window
        self._clock = clock
        self._hits: dict[tuple[str, str], deque[float]] = {}
        self._next_cleanup = clock() + window

    def hit(self, key: tuple[str, str], limit: int, window: float | None = None) -> int | None:
        """Count a request. None if allowed, otherwise seconds until the next is allowed."""
        window = self._window if window is None else window
        self._longest_window = max(self._longest_window, window)
        now = self._clock()
        self._clean_up(now)
        hits = self._hits.setdefault(key, deque())
        while hits and hits[0] <= now - window:
            hits.popleft()
        if len(hits) >= limit:
            return max(1, math.ceil(hits[0] + window - now))
        hits.append(now)
        return None

    def _clean_up(self, now: float) -> None:
        """Forget callers with no recent requests, so memory use stays bounded."""
        if now < self._next_cleanup:
            return
        self._next_cleanup = now + self._window
        cutoff = now - self._longest_window
        self._hits = {key: hits for key, hits in self._hits.items() if hits and hits[-1] > cutoff}


_DEVICE_ID = re.compile(r"^[A-Za-z0-9_-]{16,128}$")


def _caller_key(request: Request, rule: RateLimitRule) -> str:
    authorization = request.headers.get("authorization")
    if rule.per == "caller" and authorization:
        # Only a hash is kept: tokens must not sit in memory or logs.
        return "token:" + hashlib.sha256(authorization.encode()).hexdigest()
    device = request.headers.get("x-device-id", "")
    if rule.per == "device" and _DEVICE_ID.match(device):
        return "device:" + hashlib.sha256(device.encode()).hexdigest()
    return "ip:" + (request.client.host if request.client else "unknown")


class RateLimitMiddleware:
    def __init__(
        self,
        app: ASGIApp,
        rules: Sequence[RateLimitRule],
        limiter: SlidingWindowLimiter | None = None,
    ) -> None:
        self.app = app
        self.rules = rules
        self.limiter = limiter or SlidingWindowLimiter()

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] == "http":
            request = Request(scope)
            for rule in (r for r in self.rules if r.matches(scope["path"])):
                key = (rule.name, _caller_key(request, rule))
                retry_after = self.limiter.hit(key, rule.limit, rule.window)
                if retry_after is not None:
                    logger.warning("Rate limit reached", extra={"rule": rule.name})
                    response = error_response(
                        request,
                        429,
                        "rate_limited",
                        "Too many requests. Please try again later.",
                        headers={"Retry-After": str(retry_after)},
                    )
                    await response(scope, receive, send)
                    return
        await self.app(scope, receive, send)
