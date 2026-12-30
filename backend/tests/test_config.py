from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app.core.config import Settings
from app.main import create_app


def test_settings_are_read_from_environment(monkeypatch):
    monkeypatch.setenv("APP_ENV", "staging")
    monkeypatch.setenv("LOG_LEVEL", "DEBUG")
    monkeypatch.setenv("CORS_ORIGINS", "http://localhost:3000, https://app.example.com")

    settings = Settings(_env_file=None)

    assert settings.app_env == "staging"
    assert settings.log_level == "DEBUG"
    assert settings.cors_origins == ["http://localhost:3000", "https://app.example.com"]


def test_invalid_environment_is_rejected(monkeypatch):
    monkeypatch.setenv("APP_ENV", "prod-ish")

    with pytest.raises(ValidationError):
        Settings(_env_file=None)


def test_wildcard_cors_is_rejected_in_production():
    with pytest.raises(ValidationError):
        Settings(_env_file=None, app_env="production", cors_origins=["*"])


def test_secrets_are_not_printed():
    settings = Settings(_env_file=None, database_url="postgresql://u:hunter2@db/x")

    assert "hunter2" not in repr(settings)


@pytest.mark.parametrize(
    "url",
    [
        "postgresql://u:p@db:5432/edusync",
        "postgres://u:p@db:5432/edusync",
        "postgresql+asyncpg://u:p@db:5432/edusync",
    ],
)
def test_database_url_uses_asyncpg_driver(url):
    settings = Settings(_env_file=None, database_url=url)

    assert settings.async_database_url == "postgresql+asyncpg://u:p@db:5432/edusync"


def test_non_postgres_database_url_is_rejected():
    with pytest.raises(ValidationError):
        Settings(_env_file=None, database_url="mysql://u:p@db/edusync")


def test_empty_database_url_means_not_configured(monkeypatch):
    monkeypatch.setenv("DATABASE_URL", "")

    assert Settings(_env_file=None).async_database_url is None


def test_docs_are_served_outside_production(client):
    assert client.get("/api/v1/docs").status_code == 200
    assert client.get("/api/v1/openapi.json").status_code == 200


def test_docs_are_hidden_in_production():
    client = TestClient(create_app(Settings(_env_file=None, app_env="production")))

    assert client.get("/api/v1/docs").status_code == 404
    assert client.get("/api/v1/openapi.json").status_code == 404
    assert client.get("/api/v1/health").json()["environment"] == "production"


def test_cors_allows_configured_origin_only():
    settings = Settings(_env_file=None, cors_origins=["http://localhost:3000"])
    client = TestClient(create_app(settings))

    allowed = client.get("/api/v1/health", headers={"Origin": "http://localhost:3000"})
    blocked = client.get("/api/v1/health", headers={"Origin": "http://evil.example"})

    assert allowed.headers["access-control-allow-origin"] == "http://localhost:3000"
    assert "access-control-allow-origin" not in blocked.headers


def test_env_example_lists_every_setting_and_no_real_secret():
    lines = (Path(__file__).parents[1] / ".env.example").read_text(encoding="utf-8").splitlines()
    example = dict(line.split("=", 1) for line in lines if line and not line.startswith("#"))

    expected = {name.upper() for name in Settings.model_fields} - {"APP_NAME", "APP_VERSION"}
    assert expected <= set(example)
    for name in ("SUPABASE_JWT_SECRET", "SUPABASE_SERVICE_ROLE_KEY", "DOCKER_DATABASE_URL"):
        assert example[name] == ""
