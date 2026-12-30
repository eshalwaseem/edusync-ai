"""TEN-03: suspend and reactivate a university (FR-017)."""

import logging
import uuid
from dataclasses import dataclass
from typing import Literal

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.provisioning.models import ProvisioningError

logger = logging.getLogger(__name__)

# "inactive" is how the database stores a suspended university.
UniversityStatus = Literal["active", "inactive"]


@dataclass(frozen=True)
class StatusChange:
    university_id: uuid.UUID
    name: str
    previous_status: str
    status: str

    @property
    def changed(self) -> bool:
        return self.previous_status != self.status


async def set_university_status(
    session: AsyncSession, code: str, status: UniversityStatus
) -> StatusChange:
    """Takes effect at the next request of each user; raises if the code is unknown."""
    result = await session.execute(
        text("select * from public.set_university_status(:code, :status)"),
        {"code": code, "status": status},
    )
    row = result.mappings().first()
    if row is None:
        raise ProvisioningError("not_found", "No university has this code.", "code")
    await session.commit()

    change = StatusChange(row["university_id"], row["name"], row["previous_status"], status)
    logger.info(
        "University %s (%s): status %s -> %s",
        code,
        change.university_id,
        change.previous_status,
        change.status,
    )
    return change
