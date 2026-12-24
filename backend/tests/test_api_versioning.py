
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app


def test_every_endpoint_is_under_api_v1():
    app = create_app(Settings(_env_file=None))
    paths = [route.path for route in app.routes if isinstance(route, APIRoute)]

    assert paths, "no API routes registered"
    assert all(path.startswith("/api/v1/") for path in paths), paths


def test_api_docs_are_served_under_api_v1():
    client = TestClient(create_app(Settings(_env_file=None)))

    assert client.get("/api/v1/openapi.json").status_code == 200


def test_unversioned_paths_do_not_exist():
    client = TestClient(create_app(Settings(_env_file=None)))

    response = client.get("/health")

    assert response.status_code == 404
    assert response.json()["code"] == "not_found"
