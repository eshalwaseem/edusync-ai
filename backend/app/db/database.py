"""PostgreSQL connection (SQLAlchemy 2 async engine with the asyncpg driver).

One Database object is created at startup and stored on app.state.db.
Later tasks add models, migrations and a per-request session on top of it.
"""

import asyncio
import logging
from collections.abc import AsyncIterator
from typing import Annotated

from fastapi import Depends, Request
from sqlalchemy import text
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)

from app.core.errors import ApiError

logger = logging.getLogger(__name__)


class Database:
    def __init__(self, url: str, connect_timeout: float = 3.0) -> None:
        self.connect_timeout = connect_timeout
        self.engine: AsyncEngine = create_async_engine(
            url,
            pool_pre_ping=True,
            # Keep query values (emails, names) out of error messages and logs.
            hide_parameters=True,
            pool_size=5,
            max_overflow=10,
            connect_args={"timeout": connect_timeout},
        )
        self.sessionmaker = async_sessionmaker(self.engine, expire_on_commit=False)

    async def ping(self) -> bool:
        """True if the database answers a trivial query within the timeout."""
        try:
            async with asyncio.timeout(self.connect_timeout + 1):
                async with self.engine.connect() as conn:
                    await conn.execute(text("SELECT 1"))
            return True
        except Exception as exc:  # any failure means "unavailable"
            logger.warning("Database ping failed: %s", type(exc).__name__)
            return False

    async def dispose(self) -> None:
        await self.engine.dispose()


def get_database(request: Request) -> Database | None:
    """The app's Database, or None when DATABASE_URL is not configured."""
    return getattr(request.app.state, "db", None)


async def get_session(
    db: Annotated[Database | None, Depends(get_database)],
) -> AsyncIterator[AsyncSession]:
    """Per-request database session for endpoints that need the database."""
    if db is None:
        raise ApiError(503, "service_unavailable", "The service is temporarily unavailable.")
    async with db.sessionmaker() as session:
        yield session
