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
        env_ignore_empty=True,
    )

    app_name: str = "eduSync AI API"
    app_version: str = "0.1.0"
    app_env: Literal["development", "staging", "production"] = "development"
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR"] = "INFO"
    log_format: Literal["json", "text"] = "json"

    cors_origins: Annotated[list[str], NoDecode] = Field(default_factory=list)
    database_url: SecretStr | None = None
    database_connect_timeout_seconds: float = 3.0

    max_request_body_bytes: int = Field(default=1_048_576, ge=1024)

    # Requests per minute for one caller (SEC-06, DEVOPS-04).
    rate_limit_login_per_minute: int = Field(default=60, ge=1)
    rate_limit_ai_per_minute: int = Field(default=20, ge=1)

    # Sign-in protection (AUTH-08, FR-007, SEC-13). Team decision, 30 Dec 2026:
    # 3 failed sign-ins within 15 minutes lock the account for 15 minutes, and one
    # device may try to sign in 10 times per 15 minutes.
    sign_in_max_failures: int = Field(default=3, ge=1)
    sign_in_lock_minutes: int = Field(default=15, ge=1)
    rate_limit_sign_in_per_device: int = Field(default=10, ge=1)
    rate_limit_sign_in_window_minutes: int = Field(default=15, ge=1)

    # Supabase Auth (AUTH-04). Access tokens are verified with the project's
    # public signing keys (JWKS at SUPABASE_URL), or with SUPABASE_JWT_SECRET
    # for projects that still use the legacy shared secret.
    supabase_url: str | None = None
    supabase_jwt_secret: SecretStr | None = None
    supabase_jwt_audience: str = "authenticated"
    # Server-only key for Supabase Auth: sign-in and password changes (AUTH-08) and
    # TEN-02 provisioning. Never put it in the app or commit it.
    supabase_service_role_key: SecretStr | None = None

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
    def supabase_auth_url(self) -> str | None:
        """Base URL of Supabase Auth, e.g. https://<ref>.supabase.co/auth/v1."""
        if not self.supabase_url:
            return None
        return self.supabase_url.rstrip("/") + "/auth/v1"

    @property
    def docs_enabled(self) -> bool:
        """Interactive API docs (/docs) are served outside production only."""
        return self.app_env != "production"


@lru_cache
def get_settings() -> Settings:
    return Settings()
