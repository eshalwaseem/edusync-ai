"""Application settings, read from environment variables (and a local .env file).

Every setting can be overridden with an environment variable of the same name in
upper case, e.g. APP_ENV=production. See .env.example for the full list.
"""

from functools import lru_cache
from typing import Annotated, Literal

from pydantic import Field, SecretStr, field_validator, model_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict

API_V1_PREFIX = "/api/v1"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
        # An empty value in .env (e.g. DATABASE_URL=) means "not set".
        env_ignore_empty=True,
    )

    app_name: str = "eduSync AI API"
    app_version: str = "0.1.0"
    app_env: Literal["development", "staging", "production"] = "development"
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR"] = "INFO"

    # Comma-separated list of allowed browser origins, e.g.
    # CORS_ORIGINS=http://localhost:3000,https://app.edusync.example
    cors_origins: Annotated[list[str], NoDecode] = Field(default_factory=list)

    # PostgreSQL, e.g. postgresql://user:password@host:5432/edusync
    # (local: the docker-compose "db" service; hosted: the Supabase connection string).
    database_url: SecretStr | None = None
    database_connect_timeout_seconds: float = 3.0

    # Filled in by the Supabase Auth integration task.
    supabase_url: str | None = None
    supabase_jwt_secret: SecretStr | None = None

    @field_validator("cors_origins", mode="before")
    @classmethod
    def _split_origins(cls, value: object) -> object:
        if isinstance(value, str):
            return [origin.strip() for origin in value.split(",") if origin.strip()]
        return value

    @model_validator(mode="after")
    def _no_wildcard_cors_in_production(self) -> "Settings":
        if self.app_env == "production" and "*" in self.cors_origins:
            raise ValueError("CORS_ORIGINS must not contain '*' in production")
        return self

    @field_validator("database_url")
    @classmethod
    def _postgres_only(cls, value: SecretStr | None) -> SecretStr | None:
        if value is not None and not value.get_secret_value().startswith(
            ("postgresql://", "postgres://", "postgresql+asyncpg://")
        ):
            raise ValueError("DATABASE_URL must be a PostgreSQL URL (postgresql://...)")
        return value

    @property
    def async_database_url(self) -> str | None:
        """DATABASE_URL with the asyncpg driver, which SQLAlchemy needs for async access."""
        if self.database_url is None:
            return None
        url = self.database_url.get_secret_value()
        for prefix in ("postgresql+asyncpg://", "postgresql://", "postgres://"):
            if url.startswith(prefix):
                return "postgresql+asyncpg://" + url[len(prefix) :]
        return url

    @property
    def docs_enabled(self) -> bool:
        """Interactive API docs (/docs) are served outside production only."""
        return self.app_env != "production"


@lru_cache
def get_settings() -> Settings:
    return Settings()
