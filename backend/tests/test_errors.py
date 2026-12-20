from fastapi import Query
from fastapi.testclient import TestClient

from app.core.errors import ApiError
from app.main import create_app


def _app_with_test_routes(settings):
    app = create_app(settings)

    @app.get("/api/v1/_test/validate")
    async def validate(page: int = Query(ge=1)):
        return {"page": page}

    @app.get("/api/v1/_test/conflict")
    async def conflict():
        raise ApiError(
            409,
            "duplicate",
            "A course with this code already exists.",
            details={"field": "course_code"},
        )

    @app.get("/api/v1/_test/crash")
    async def crash():
        raise RuntimeError("secret internal detail")

    return TestClient(app, raise_server_exceptions=False)


def _assert_error_shape(response, status, code):
    assert response.status_code == status
    body = response.json()
    assert set(body) == {"code", "message", "details", "request_id"}
    assert body["code"] == code
    assert body["message"]
    assert body["request_id"] == response.headers["X-Request-ID"]
    return body


def test_every_response_has_a_request_id(client):
    response = client.get("/api/v1/health")

    assert response.headers["X-Request-ID"].startswith("req_")


def test_client_request_id_is_echoed(client):
    response = client.get("/api/v1/health", headers={"X-Request-ID": "app-trace-123"})

    assert response.headers["X-Request-ID"] == "app-trace-123"


def test_unsafe_client_request_id_is_replaced(client):
    response = client.get("/api/v1/health", headers={"X-Request-ID": "bad id <script>"})

    assert response.headers["X-Request-ID"].startswith("req_")


def test_unknown_route_uses_standard_error(client):
    response = client.get("/api/v1/does-not-exist")

    _assert_error_shape(response, 404, "not_found")


def test_validation_error_uses_standard_error(settings):
    client = _app_with_test_routes(settings)

    response = client.get("/api/v1/_test/validate", params={"page": 0})

    body = _assert_error_shape(response, 422, "validation_failed")
    assert body["details"]["fields"][0]["field"] == "page"
    assert body["details"]["fields"][0]["problem"]


def test_api_error_uses_standard_error(settings):
    client = _app_with_test_routes(settings)

    response = client.get("/api/v1/_test/conflict")

    body = _assert_error_shape(response, 409, "duplicate")
    assert body["details"] == {"field": "course_code"}


def test_unexpected_error_hides_internals(settings):
    client = _app_with_test_routes(settings)

    response = client.get("/api/v1/_test/crash")

    body = _assert_error_shape(response, 500, "internal_error")
    assert "secret internal detail" not in response.text
    assert "Traceback" not in body["message"]
