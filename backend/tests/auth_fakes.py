import datetime as dt
import uuid

from app.auth.lockout import FailureRecord, LockoutPolicy, next_failure
from app.auth.supabase_auth import LoginBanned, PasswordRejected, Session, WrongPassword

START = dt.datetime(2027, 1, 4, 9, 0, tzinfo=dt.UTC)


class Clock:
    def __init__(self, now: dt.datetime = START) -> None:
        self.now = now

    def __call__(self) -> dt.datetime:
        return self.now

    def advance(self, **delta) -> None:
        self.now += dt.timedelta(**delta)


class FakeSupabaseAuth:
    """Logins by email. Records what the backend asked Supabase to do."""

    def __init__(self, logins: dict[str, tuple[uuid.UUID, str]] | None = None) -> None:
        self.logins = dict(logins or {})
        self.sign_in_calls: list[tuple[str, str]] = []
        self.bans: list[tuple[uuid.UUID, int]] = []
        self.password_sets: list[tuple[uuid.UUID, str]] = []
        self.banned: set[uuid.UUID] = set()
        self.reject_new_password: str | None = None

    async def sign_in(self, email: str, password: str) -> Session:
        self.sign_in_calls.append((email, password))
        login = self.logins.get(email)
        if login is None or login[1] != password:
            raise WrongPassword
        if login[0] in self.banned:
            raise LoginBanned
        return Session(
            access_token="access-" + email, refresh_token="refresh-" + email, expires_in=3600
        )

    async def set_password(self, user_id: uuid.UUID, password: str) -> None:
        if self.reject_new_password:
            raise PasswordRejected(self.reject_new_password)
        self.password_sets.append((user_id, password))
        for email, (uid, _) in self.logins.items():
            if uid == user_id:
                self.logins[email] = (uid, password)

    async def ban(self, user_id: uuid.UUID, minutes: int) -> None:
        self.bans.append((user_id, minutes))

    async def aclose(self) -> None:
        pass


class MemoryLockoutStore:
    def __init__(
        self,
        user_ids: dict[str, uuid.UUID] | None = None,
        policies: dict[str, LockoutPolicy] | None = None,
    ) -> None:
        self.records: dict[str, FailureRecord] = {}
        self.user_ids = dict(user_ids or {})
        self.policies = dict(policies or {})

    async def get(self, email: str) -> FailureRecord | None:
        return self.records.get(email)

    async def record_failure(
        self, email: str, now: dt.datetime, policy: LockoutPolicy
    ) -> FailureRecord:
        record = next_failure(self.records.get(email), now, policy)
        self.records[email] = record
        return record

    async def clear(self, email: str) -> None:
        self.records.pop(email, None)

    async def user_id_for(self, email: str) -> uuid.UUID | None:
        return self.user_ids.get(email)

    async def policy_for(self, email: str, default: LockoutPolicy) -> LockoutPolicy:
        return self.policies.get(email.rsplit("@", 1)[-1], default)
