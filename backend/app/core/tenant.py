import json
import uuid
from collections.abc import AsyncIterator, Mapping
from dataclasses import dataclass
from typing import Annotated, Any

from fastapi import Depends
from sqlalchemy import text
from sqlalchemy.engine import Result
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql.elements import TextClause

from app.core.access import CurrentAccount
from app.core.errors import ApiError
from app.db.database import get_session


@dataclass(frozen=True)
class TenantContext:
    university_id: uuid.UUID
    university_code: str
    user_id: uuid.UUID
    role: str

    def ensure_same_university(self, resource_university_id: uuid.UUID | None) -> None:
        """Refuse a resource of another university as if it did not exist (SEC-03).

        404, not 403: the answer must not reveal that the record exists elsewhere.
        """
        if resource_university_id != self.university_id:
            raise not_found()


def not_found() -> ApiError:
    return ApiError(404, "not_found", "Not found.")


async def get_tenant_context(account: CurrentAccount) -> TenantContext:
    return TenantContext(
        university_id=account.university.id,
        university_code=account.university.code,
        user_id=account.id,
        role=account.role,
    )


CurrentTenant = Annotated[TenantContext, Depends(get_tenant_context)]


class TenantSession:
    """Database access as the signed-in user, inside one transaction.

    No commit or rollback here: the transaction is committed when the request
    succeeds and rolled back when it fails. Committing early would end the
    transaction and with it the user's identity, so later queries would run
    without row-level security.
    """

    def __init__(self, session: AsyncSession, tenant: TenantContext) -> None:
        self._session = session
        self.tenant = tenant

    def _params(self, params: Mapping[str, Any] | None) -> dict[str, Any]:
        merged = dict(params or {})
        if "university_id" in merged and merged["university_id"] != self.tenant.university_id:
            # A query may not ask for another university's rows.
            raise not_found()
        merged["university_id"] = self.tenant.university_id
        return merged

    async def execute(
        self, statement: TextClause, params: Mapping[str, Any] | None = None
    ) -> Result:
        """Runs `statement`; `:university_id` is always the caller's university."""
        return await self._session.execute(statement, self._params(params))

    async def scalar(self, statement: TextClause, params: Mapping[str, Any] | None = None) -> Any:
        return await self._session.scalar(statement, self._params(params))


async def get_tenant_session(
    tenant: CurrentTenant,
    # Its own session, not the one that loaded the account: nothing else in the
    # request can commit this transaction and end the user's identity early.
    session: Annotated[AsyncSession, Depends(get_session, use_cache=False)],
) -> AsyncIterator[TenantSession]:
    claims = json.dumps({"sub": str(tenant.user_id), "role": "authenticated"})
    async with session.begin():
        # Same settings Supabase's API uses, so auth.uid() and the policies see
        # this user. SET LOCAL: they end with the transaction, so a pooled
        # connection never keeps them.
        await session.execute(
            text(
                "select set_config('request.jwt.claims', :claims, true), "
                "set_config('request.jwt.claim.sub', :sub, true)"
            ),
            {"claims": claims, "sub": str(tenant.user_id)},
        )
        await session.execute(text("set local role authenticated"))
        yield TenantSession(session, tenant)


TenantDb = Annotated[TenantSession, Depends(get_tenant_session)]
