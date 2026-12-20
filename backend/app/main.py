import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1.router import api_router
from app.core.config import API_V1_PREFIX, Settings, get_settings
from app.core.errors import ErrorResponse, register_exception_handlers
from app.core.logging import configure_logging
from app.core.request_id import REQUEST_ID_HEADER, RequestIdMiddleware
from app.db.database import Database

logger = logging.getLogger(__name__)


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()
    configure_logging(settings.log_level)

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        db_url = settings.async_database_url
        app.state.db = (
            Database(db_url, settings.database_connect_timeout_seconds) if db_url else None
        )
        if app.state.db is None:
            logger.warning("DATABASE_URL is not set; running without a database")
        elif await app.state.db.ping():
            logger.info("Connected to PostgreSQL")
        else:
            # Start anyway: the health check reports it and the pool reconnects later.
            logger.error("PostgreSQL is not reachable at startup")
        try:
            yield
        finally:
            if app.state.db is not None:
                await app.state.db.dispose()

    app = FastAPI(
        lifespan=lifespan,
        title=settings.app_name,
        version=settings.app_version,
        openapi_url=f"{API_V1_PREFIX}/openapi.json" if settings.docs_enabled else None,
        docs_url=f"{API_V1_PREFIX}/docs" if settings.docs_enabled else None,
        redoc_url=None,
        responses={"default": {"model": ErrorResponse, "description": "Standard error"}},
    )
    app.dependency_overrides[get_settings] = lambda: settings

    if settings.cors_origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=settings.cors_origins,
            allow_credentials=True,
            allow_methods=["*"],
            allow_headers=["*"],
            expose_headers=[REQUEST_ID_HEADER],
        )
    # Added last so it runs first: every response, including CORS and errors, gets an ID.
    app.add_middleware(RequestIdMiddleware)

    register_exception_handlers(app)
    app.include_router(api_router, prefix=API_V1_PREFIX)
    return app


app = create_app()
