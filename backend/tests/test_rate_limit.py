import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.rate_limit import SlidingWindowLimiter
from app.main import create_app

LOOKUP = "/api/v1/universities/lookup"  # answers 422 without parameters: no database needed
ORIGIN = "http://localhost:3000"


@pytest.fixture
def app():
    return create_app(
        Settings(
            _env_file=None,
            rate_limit_login_per_minute=3,
            rate_limit_ai_per_minute=2,
            cors_origins=[ORIGIN],
        )
    )


@pytest.fixture
def client(app):
    return TestClient(app)


def _statuses(client, path, count, **kwargs):
    return [client.get(path, **kwargs).status_code for _ in range(count)]


def test_login_lookup_is_limited_with_the_standard_error(client):
    assert 429 not in _statuses(client, LOOKUP, 3)

    response = client.get(LOOKUP)

    assert response.status_code == 429
    body = response.json()
    assert set(body) == {"code", "message", "details", "request_id"}
    assert body["code"] == "rate_limited"
    assert body["request_id"] == response.headers["X-Request-ID"]
    assert 1 <= int(response.headers["Retry-After"]) <= 60


def test_lookup_limit_cannot_be_avoided_with_a_token(client):
    statuses = [
        client.get(LOOKUP, headers={"Authorization": f"Bearer {i}"}).status_code for i in range(4)
    ]

    assert statuses[-1] == 429


def test_addresses_are_counted_separately(app):
    def from_address(address):
        async def with_address(scope, receive, send):
            await app({**scope, "client": (address, 1)}, receive, send)

        return TestClient(with_address)

    first, second = from_address("10.0.0.1"), from_address("10.0.0.2")

    assert _statuses(first, LOOKUP, 4)[-1] == 429
    assert second.get(LOOKUP).status_code != 429


@pytest.mark.parametrize(("path", "limit"), [("/api/v1/me", 3), ("/api/v1/ai/chat", 2)])
def test_signed_in_endpoints_are_limited_per_token(client, path, limit):
    first = {"Authorization": "Bearer first"}
    second = {"Authorization": "Bearer second"}

    statuses = _statuses(client, path, limit + 1, headers=first)

    assert 429 not in statuses[:limit]
    assert statuses[limit] == 429
    assert client.get(path, headers=second).status_code != 429


def test_requests_without_a_token_are_limited_per_address(client):
    assert _statuses(client, "/api/v1/me", 4)[-1] == 429


def test_other_endpoints_are_not_limited(client):
    assert set(_statuses(client, "/api/v1/health", 20)) == {200}
    assert 429 not in _statuses(client, "/api/v1/airport", 5)


def test_browsers_can_read_a_429_and_preflights_are_not_counted(client):
    preflight = {"Origin": ORIGIN, "Access-Control-Request-Method": "GET"}
    for _ in range(10):
        assert client.options(LOOKUP, headers=preflight).status_code == 200

    statuses = _statuses(client, LOOKUP, 3)
    response = client.get(LOOKUP, headers={"Origin": ORIGIN})

    assert 429 not in statuses
    assert response.status_code == 429
    assert response.headers["access-control-allow-origin"] == ORIGIN
    assert "Retry-After" in response.headers["access-control-expose-headers"]


def test_window_slides_and_old_callers_are_forgotten():
    now = 0.0
    limiter = SlidingWindowLimiter(window=60, clock=lambda: now)
    key = ("rule", "ip:1")

    assert limiter.hit(key, 2) is None
    now = 30.0
    assert limiter.hit(key, 2) is None
    assert limiter.hit(key, 2) == 30  # the first request leaves the window at 60
    now = 60.0
    assert limiter.hit(key, 2) is None
    assert limiter.hit(key, 2) == 30

    now = 200.0
    assert limiter.hit(("rule", "ip:2"), 2) is None
    assert list(limiter._hits) == [("rule", "ip:2")]
