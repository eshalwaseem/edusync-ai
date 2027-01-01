import uuid
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Annotated, Protocol

from fastapi import Depends
from sqlalchemy import ARRAY, Text, bindparam, text
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.database import get_session
from app.rbac.roles import NO_ASSIGNMENTS, Assignments

ACTIVE = "active"


@dataclass(frozen=True)
class UniversityRecord:
    id: uuid.UUID
    code: str
    name: str
    status: str


@dataclass(frozen=True)
class AccountRecord:
    id: uuid.UUID
    email: str
    full_name: str
    phone: str | None
    role: str
    status: str
    must_change_password: bool
    university: UniversityRecord


class AccountRepository(Protocol):
    async def get_account(self, user_id: uuid.UUID) -> AccountRecord | None: ...

    async def find_active_university_by_code(self, code: str) -> UniversityRecord | None: ...

    async def find_active_university_by_domains(
        self, domains: list[str]
    ) -> UniversityRecord | None: ...

    async def get_assignments(
        self, user_id: uuid.UUID, university_id: uuid.UUID
    ) -> Assignments: ...

    async def complete_password_change(
        self, user_id: uuid.UUID, set_password: Callable[[], Awaitable[None]]
    ) -> None: ...

    async def session_is_active(self, user_id: uuid.UUID, session_id: uuid.UUID) -> bool: ...


class SqlAccountRepository:
    def __init__(self, session: AsyncSession) -> None:
        self._session = session

    async def session_is_active(self, user_id: uuid.UUID, session_id: uuid.UUID) -> bool:
        """True while the Supabase session exists and has not passed not_after."""
        return bool(
            await self._session.scalar(
                text(
                    "select exists (select 1 from auth.sessions "
                    "where id = :session_id and user_id = :user_id "
                    "and (not_after is null or not_after > now()))"
                ),
                {"session_id": session_id, "user_id": user_id},
            )
        )

    async def get_account(self, user_id: uuid.UUID) -> AccountRecord | None:
        row = (
            (
                await self._session.execute(
                    text(
                        """
                    select p.id, p.email, p.full_name, p.phone, p.role, p.status,
                           p.must_change_password,
                           u.id as university_id, u.code as university_code,
                           u.name as university_name, u.status as university_status
                    from public.profiles p
                    join public.universities u on u.id = p.university_id
                    where p.id = :user_id
                    """
                    ),
                    {"user_id": user_id},
                )
            )
            .mappings()
            .first()
        )
        if row is None:
            return None
        return AccountRecord(
            id=row["id"],
            email=row["email"],
            full_name=row["full_name"],
            phone=row["phone"],
            role=row["role"],
            status=row["status"],
            must_change_password=row["must_change_password"],
            university=UniversityRecord(
                id=row["university_id"],
                code=row["university_code"],
                name=row["university_name"],
                status=row["university_status"],
            ),
        )

    async def find_active_university_by_code(self, code: str) -> UniversityRecord | None:
        row = (
            (
                await self._session.execute(
                    text(
                        "select id, code, name, status from public.universities "
                        "where code = :code and status = 'active'"
                    ),
                    {"code": code},
                )
            )
            .mappings()
            .first()
        )
        return _university(row)

    async def find_active_university_by_domains(
        self, domains: list[str]
    ) -> UniversityRecord | None:
        statement = text(
            "select u.id, u.code, u.name, u.status from public.universities u "
            "join public.university_domains d on d.university_id = u.id "
            "where d.domain = any(:domains) and u.status = 'active' "
            "order by length(d.domain) desc limit 1"
        ).bindparams(bindparam("domains", type_=ARRAY(Text)))
        row = (await self._session.execute(statement, {"domains": domains})).mappings().first()
        return _university(row)

    async def get_assignments(self, user_id: uuid.UUID, university_id: uuid.UUID) -> Assignments:
        """Stored assignments of the account (FR-044). Each one is read from its own table,
        always filtered by university_id, once that table exists:

        - department_head_of: departments.head_id (UNI-02, UNI-18, Sprint 3)
        - events_supervisor: universities.events_supervisor_id (UNI-20, FYP-II)
        - societies: society_members.role president or organizer (FYP-II)
        - event_staff_for: event_staff (EVT-01, FYP-II)

        None of these tables exist yet, so no account has a responsibility.
        """
        return NO_ASSIGNMENTS

    async def complete_password_change(
        self, user_id: uuid.UUID, set_password: Callable[[], Awaitable[None]]
    ) -> None:
        """Clears must_change_password only if set_password succeeds (AUTH-08)."""
        try:
            await self._session.execute(
                text("update public.profiles set must_change_password = false where id = :id"),
                {"id": user_id},
            )
            await set_password()
        except BaseException:
            await self._session.rollback()
            raise
        await self._session.commit()


def _university(row) -> UniversityRecord | None:
    if row is None:
        return None
    return UniversityRecord(id=row["id"], code=row["code"], name=row["name"], status=row["status"])


def get_account_repository(
    session: Annotated[AsyncSession, Depends(get_session)],
) -> AccountRepository:
    return SqlAccountRepository(session)


Accounts = Annotated[AccountRepository, Depends(get_account_repository)]


def candidate_domains(email: str) -> list[str]:
    """Domain of an email address and its parent domains, most specific first.

    'a@cs.dsu.edu.pk' -> ['cs.dsu.edu.pk', 'dsu.edu.pk', 'edu.pk']
    """
    domain = email.rsplit("@", 1)[-1].strip().lower().rstrip(".")
    labels = [label for label in domain.split(".") if label]
    return [".".join(labels[i:]) for i in range(len(labels) - 1)]
