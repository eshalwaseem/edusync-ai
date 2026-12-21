import os

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app


def test_health_returns_ok(client):
    response = client.get("/api/v1/health")

    assert response.status_code == 200
    assert response.headers["content-type"] == "application/json"
    assert response.json() == {
        "status": "ok",
        "service": "eduSync AI API",
        "version": "0.1.0",
        "environment": "development",
        "checks": {"database": "not_configured"},
    }


def test_health_needs_no_token(client):
    response = client.get("/api/v1/health", headers={"Authorization": ""})

    assert response.status_code == 200


def test_health_is_only_under_api_v1(client):
    assert client.get("/health").status_code == 404


def test_health_reports_unreachable_database():
    # Port 1 on localhost: nothing listens there, so the connection is refused.
    settings = Settings(
        _env_file=None,
        database_url="postgresql://u:p@127.0.0.1:1/x",
        database_connect_timeout_seconds=1,
    )
    with TestClient(create_app(settings)) as client:
        response = client.get("/api/v1/health")

    assert response.status_code == 200
    assert response.json()["status"] == "degraded"
    assert response.json()["checks"] == {"database": "unavailable"}
    assert "u:p@" not in response.text


@pytest.mark.skipif(
    not os.getenv("TEST_DATABASE_URL"),
    reason="set TEST_DATABASE_URL to run against a real PostgreSQL",
)
def test_health_reports_connected_database():
    settings = Settings(_env_file=None, database_url=os.environ["TEST_DATABASE_URL"])
    with TestClient(create_app(settings)) as client:
        response = client.get("/api/v1/health")

    assert response.json()["status"] == "ok"
    assert response.json()["checks"] == {"database": "ok"}
