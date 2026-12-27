"""Database side of provisioning: duplicate checks and the one-transaction create."""

import uuid

from sqlalchemy import ARRAY, Text, bindparam, text
from sqlalchemy.exc import DBAPIError
from sqlalchemy.ext.asyncio import AsyncSession

from app.provisioning.models import ProvisionRequest, duplicate

# Constraint names from supabase/migrations -> the request field they protect.
_CONSTRAINT_FIELDS = {
    "universities_name_key": "name",
    "universities_name_lower_key": "name",
    "universities_code_key": "code",
    "universities_domain_key": "domains",
    "university_domains_pkey": "domains",
    "profiles_email_key": "admin_email",
    "profiles_pkey": "admin_email",
}


class SqlProvisioningStore:
    def __init__(self, session: AsyncSession) -> None:
        self._session = session

    async def find_conflict(self, request: ProvisionRequest) -> str | None:
        """Name of the first field that clashes with existing data, if any.

        A fast, friendly check before anything is created. The database
        constraints still decide if two requests race.
        """
        statement = text(
            """
            select case
              when exists (select 1 from public.universities
                           where lower(btrim(name)) = lower(:name)) then 'name'
              when exists (select 1 from public.universities where code = :code) then 'code'
              when exists (select 1 from public.university_domains
                           where domain = any(:domains)) then 'domains'
              when exists (select 1 from public.profiles where email = :email) then 'admin_email'
            end as field
            """
        ).bindparams(bindparam("domains", type_=ARRAY(Text)))
        result = await self._session.execute(
            statement,
            {
                "name": request.name,
                "code": request.code,
                "domains": request.domains,
                "email": request.admin_email,
            },
        )
        return result.scalar()

    async def create(self, request: ProvisionRequest, admin_user_id: uuid.UUID) -> uuid.UUID:
        """University, domains and admin profile in one transaction (all or nothing)."""
        statement = text(
            "select public.provision_university("
            ":name, :code, :country, :domains, :admin_id, :admin_email, :admin_full_name)"
        ).bindparams(bindparam("domains", type_=ARRAY(Text)))
        try:
            result = await self._session.execute(
                statement,
                {
                    "name": request.name,
                    "code": request.code,
                    "country": request.country,
                    "domains": request.domains,
                    "admin_id": admin_user_id,
                    "admin_email": request.admin_email,
                    "admin_full_name": request.admin_full_name,
                },
            )
            university_id = result.scalar_one()
            await self._session.commit()
            return university_id
        except BaseException as exc:
            await self._session.rollback()
            if not isinstance(exc, DBAPIError):
                raise
            field = _CONSTRAINT_FIELDS.get(_constraint_name(exc) or "")
            if field:
                raise duplicate(field) from None
            raise


def _constraint_name(exc: DBAPIError) -> str | None:
    # SQLAlchemy wraps the asyncpg error; asyncpg names the violated constraint.
    driver_error = getattr(exc.orig, "__cause__", None)
    return getattr(driver_error, "constraint_name", None)
