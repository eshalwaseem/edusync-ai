import datetime as dt
import math
import uuid
from dataclasses import dataclass
from typing import Annotated, Protocol

from fastapi import Depends
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings, get_settings
from app.db.database import get_session


@dataclass(frozen=True)
class LockoutPolicy:
    max_failures: int
    lock: dt.timedelta
    window: dt.timedelta

    @classmethod
    def from_settings(cls, settings: Settings) -> "LockoutPolicy":
        return cls.of(settings.sign_in_max_failures, settings.sign_in_lock_minutes)

    @classmethod
    def of(cls, max_failures: int, lock_minutes: int) -> "LockoutPolicy":
        minutes = dt.timedelta(minutes=lock_minutes)
        return cls(max_failures=max_failures, lock=minutes, window=minutes)


@dataclass(frozen=True)
class FailureRecord:
    failures: int
    last_failed_at: dt.datetime
    locked_until: dt.datetime | None = None

    def seconds_locked(self, now: dt.datetime) -> int:
        """Seconds until the lock ends; 0 when not locked."""
        if self.locked_until is None or self.locked_until <= now:
            return 0
        return max(1, math.ceil((self.locked_until - now).total_seconds()))


def next_failure(
    previous: FailureRecord | None, now: dt.datetime, policy: LockoutPolicy
) -> FailureRecord:
    """The record after one more failed attempt. Mirrors SqlLockoutStore.record_failure."""
    stale = (
        previous is None
        or previous.last_failed_at <= now - policy.window
        or (previous.locked_until is not None and previous.locked_until <= now)
    )
    failures = 1 if stale else previous.failures + 1
    locked_until = now + policy.lock if failures >= policy.max_failures else None
    return FailureRecord(failures=failures, last_failed_at=now, locked_until=locked_until)


def normalise_email(email: str) -> str:
    return email.strip().lower()


class LockoutStore(Protocol):
    async def get(self, email: str) -> FailureRecord | None: ...

    async def record_failure(
        self, email: str, now: dt.datetime, policy: LockoutPolicy
    ) -> FailureRecord: ...

    async def clear(self, email: str) -> None: ...

    async def user_id_for(self, email: str) -> uuid.UUID | None: ...

    async def policy_for(self, email: str, default: LockoutPolicy) -> LockoutPolicy:
        """The limits of the email's university, or `default` when it has none."""
        ...


_POLICY_FOR_EMAIL = text(
    """
    select s.max_failed_attempts, s.lock_minutes
    from public.university_sign_in_policies s
    where s.university_id = coalesce(
      (select p.university_id from public.profiles p where p.email = :email),
      (select d.university_id from public.university_domains d
       where d.domain = split_part(:email, '@', 2))
    )
    """
)


class SqlLockoutStore:
    def __init__(self, session: AsyncSession) -> None:
        self._session = session

    async def get(self, email: str) -> FailureRecord | None:
        row = (
            (
                await self._session.execute(
                    text(
                        "select failures, last_failed_at, locked_until "
                        "from auth_guard.sign_in_failures where email = :email"
                    ),
                    {"email": email},
                )
            )
            .mappings()
            .first()
        )
        return FailureRecord(**row) if row else None

    async def record_failure(
        self, email: str, now: dt.datetime, policy: LockoutPolicy
    ) -> FailureRecord:
        now_sql = "cast(:now as timestamptz)"
        lock_sql = "cast(:lock as interval)"
        stale = (
            f"(f.last_failed_at <= {now_sql} - cast(:window as interval) "
            f"or (f.locked_until is not null and f.locked_until <= {now_sql}))"
        )
        count = f"(case when {stale} then 1 else f.failures + 1 end)"
        row = (
            (
                await self._session.execute(
                    text(
                        f"""
                        insert into auth_guard.sign_in_failures as f
                            (email, failures, last_failed_at, locked_until)
                        values (:email, 1, {now_sql},
                                case when 1 >= :max then {now_sql} + {lock_sql} else null end)
                        on conflict (email) do update set
                            failures = {count},
                            last_failed_at = {now_sql},
                            locked_until = case when {count} >= :max
                                                then {now_sql} + {lock_sql} else null end
                        returning failures, last_failed_at, locked_until
                        """
                    ),
                    {
                        "email": email,
                        "now": now,
                        "window": policy.window,
                        "lock": policy.lock,
                        "max": policy.max_failures,
                    },
                )
            )
            .mappings()
            .one()
        )
        await self._session.commit()
        return FailureRecord(**row)

    async def clear(self, email: str) -> None:
        await self._session.execute(
            text("delete from auth_guard.sign_in_failures where email = :email"),
            {"email": email},
        )
        await self._session.commit()

    async def user_id_for(self, email: str) -> uuid.UUID | None:
        return await self._session.scalar(
            text("select id from public.profiles where email = :email"), {"email": email}
        )

    async def policy_for(self, email: str, default: LockoutPolicy) -> LockoutPolicy:
        row = (await self._session.execute(_POLICY_FOR_EMAIL, {"email": email})).first()
        return LockoutPolicy.of(row[0], row[1]) if row else default


def get_lockout_store(session: Annotated[AsyncSession, Depends(get_session)]) -> LockoutStore:
    return SqlLockoutStore(session)


def get_lockout_policy(settings: Annotated[Settings, Depends(get_settings)]) -> LockoutPolicy:
    return LockoutPolicy.from_settings(settings)


Lockouts = Annotated[LockoutStore, Depends(get_lockout_store)]
Policy = Annotated[LockoutPolicy, Depends(get_lockout_policy)]
