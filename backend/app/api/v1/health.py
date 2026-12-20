from typing import Annotated, Literal

from fastapi import APIRouter, Depends
from pydantic import BaseModel

from app.core.config import Settings, get_settings
from app.db.database import Database, get_database

router = APIRouter(tags=["Health"])

DatabaseStatus = Literal["ok", "unavailable", "not_configured"]


class HealthChecks(BaseModel):
    database: DatabaseStatus


class HealthResponse(BaseModel):
    status: Literal["ok", "degraded"]
    service: str
    version: str
    environment: str
    checks: HealthChecks


@router.get(
    "/health",
    response_model=HealthResponse,
    summary="Service health check",
    description=(
        "Public (no token). Answers 200 while the service is running. "
        "`status` is `degraded` when the PostgreSQL database cannot be reached; "
        "`checks.database` gives the detail."
    ),
)
async def health(
    settings: Annotated[Settings, Depends(get_settings)],
    db: Annotated[Database | None, Depends(get_database)],
) -> HealthResponse:
    if db is None:
        database: DatabaseStatus = "not_configured"
    else:
        database = "ok" if await db.ping() else "unavailable"

    return HealthResponse(
        status="degraded" if database == "unavailable" else "ok",
        service=settings.app_name,
        version=settings.app_version,
        environment=settings.app_env,
        checks=HealthChecks(database=database),
    )
