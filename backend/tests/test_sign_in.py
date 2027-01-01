import uuid

import pytest
from fastapi.testclient import TestClient

from app.auth.lockout import LockoutPolicy, get_lockout_store
from app.auth.supabase_auth import get_supabase_auth
from app.core.config import Settings
from app.main import create_app
from tests.auth_fakes import Clock, FakeSupabaseAuth, MemoryLockoutStore
from tests.test_auth import SECRET, SUPABASE_URL

EMAIL = "test.student@dsu.edu.pk"
PASSWORD = "Right-Password-1"
USER_ID = uuid.uuid4()
DEVICE = "device-0123456789abcdef"


@pytest.fixture
def clock(monkeypatch):
    clock = Clock()
    monkeypatch.setattr("app.auth.guard.utc_now", clock)
    return clock


@pytest.fixture
def supabase():
    return FakeSupabaseAuth({EMAIL: (USER_ID, PASSWORD)})


@pytest.fixture
def store():
    return MemoryLockoutStore({EMAIL: USER_ID})


def _client(supabase, store, **settings):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET, **settings)
    )
    app.dependency_overrides[get_supabase_auth] = lambda: supabase
    app.dependency_overrides[get_lockout_store] = lambda: store
    return TestClient(app)


@pytest.fixture
def client(supabase, store, clock):
    return _client(supabase, store)


def sign_in(client, password, email=EMAIL, device=DEVICE):
    return client.post(
        "/api/v1/auth/sign-in",
        json={"email": email, "password": password},
        headers={"X-Device-Id": device},
    )


# --- sign-in ----------------------------------------------------------------------------


def test_right_password_returns_a_session(client):
    response = sign_in(client, PASSWORD)
    assert response.status_code == 200
    body = response.json()
    assert body["access_token"] == f"access-{EMAIL}"
    assert body["refresh_token"] == f"refresh-{EMAIL}"


def test_wrong_password_gets_the_generic_message(client):
    response = sign_in(client, "wrong")
    assert response.status_code == 401
    assert response.json()["code"] == "invalid_credentials"
    assert "attempt" not in response.json()["message"]  # no countdown that helps a guesser


def test_email_is_matched_without_case_or_spaces(client, supabase):
    assert sign_in(client, PASSWORD, email="  Test.Student@DSU.edu.pk ").status_code == 200
    assert supabase.sign_in_calls[-1][0] == EMAIL


def test_password_is_sent_exactly_as_typed(client, supabase):
    sign_in(client, "  spaced  ")
    assert supabase.sign_in_calls[-1][1] == "  spaced  "


# --- lockout: 3 failures within 15 minutes lock for 15 minutes ---------------------------


def test_third_failure_locks_the_account_for_15_minutes(client, supabase):
    assert sign_in(client, "wrong-1").status_code == 401
    assert sign_in(client, "wrong-2").status_code == 401
    response = sign_in(client, "wrong-3")

    assert response.status_code == 429
    assert response.json()["code"] == "account_locked"
    assert response.json()["message"] == "Too many failed attempts. Try again in 15 minutes."
    assert response.headers["Retry-After"] == "900"
    # Also banned in Supabase, so calling Supabase directly does not get around the lock.
    assert supabase.bans == [(USER_ID, 15)]


def test_right_password_is_refused_while_locked(client, supabase, clock):
    for attempt in range(3):
        sign_in(client, f"wrong-{attempt}")
    calls_before = len(supabase.sign_in_calls)
    clock.advance(minutes=10)

    response = sign_in(client, PASSWORD)

    assert response.status_code == 429
    assert response.json()["message"] == "Too many failed attempts. Try again in 5 minutes."
    assert len(supabase.sign_in_calls) == calls_before  # Supabase is not asked


def test_lock_ends_after_15_minutes(client, clock):
    for attempt in range(3):
        sign_in(client, f"wrong-{attempt}")
    clock.advance(minutes=15)
    assert sign_in(client, PASSWORD).status_code == 200


def test_a_new_failure_after_the_lock_starts_a_fresh_count(client, clock):
    for attempt in range(3):
        sign_in(client, f"wrong-{attempt}")
    clock.advance(minutes=15, seconds=1)
    assert sign_in(client, "wrong-again").status_code == 401


def test_failures_older_than_15_minutes_are_forgotten(client, clock):
    sign_in(client, "wrong-1")
    sign_in(client, "wrong-2")
    clock.advance(minutes=16)
    assert sign_in(client, "wrong-3").status_code == 401  # count restarted at 1


def test_success_clears_the_failure_count(client, store):
    sign_in(client, "wrong-1")
    sign_in(client, "wrong-2")
    assert sign_in(client, PASSWORD).status_code == 200
    assert EMAIL not in store.records
    assert sign_in(client, "wrong-3").status_code == 401


def test_unknown_emails_are_locked_the_same_way(client, supabase):
    unknown = "nobody@dsu.edu.pk"
    first_real = sign_in(client, "wrong").json()
    first_unknown = sign_in(client, "wrong", email=unknown).json()
    # Same answer for a real and an unknown address: nothing reveals which exists.
    assert {k: v for k, v in first_real.items() if k != "request_id"} == {
        k: v for k, v in first_unknown.items() if k != "request_id"
    }

    sign_in(client, "wrong", email=unknown)
    locked = sign_in(client, "wrong", email=unknown)
    assert locked.status_code == 429
    assert locked.json()["code"] == "account_locked"
    assert supabase.bans == []  # nothing to ban


def test_login_banned_in_supabase_reads_as_locked(client, supabase):
    supabase.banned.add(USER_ID)
    response = sign_in(client, PASSWORD)
    assert response.status_code == 429
    assert response.json()["code"] == "account_locked"


def test_values_come_from_settings(supabase, store, clock):
    client = _client(supabase, store, sign_in_max_failures=5, sign_in_lock_minutes=30)
    for attempt in range(4):
        assert sign_in(client, f"wrong-{attempt}").status_code == 401
    response = sign_in(client, "wrong-5")
    assert response.status_code == 429
    assert response.headers["Retry-After"] == "1800"


# --- limits per university ---------------------------------------------------------------


def test_each_university_sets_its_own_limit(supabase, clock):
    # DSU allows 5 attempts and locks for 30 minutes; the platform default stays 3 / 15.
    store = MemoryLockoutStore({EMAIL: USER_ID}, policies={"dsu.edu.pk": LockoutPolicy.of(5, 30)})
    client = _client(supabase, store)
    for attempt in range(4):
        assert sign_in(client, f"wrong-{attempt}").status_code == 401
    response = sign_in(client, "wrong-5")

    assert response.status_code == 429
    assert response.json()["message"] == "Too many failed attempts. Try again in 30 minutes."
    assert response.headers["Retry-After"] == "1800"
    assert supabase.bans == [(USER_ID, 30)]  # the Supabase ban lasts as long


def test_a_stricter_university_locks_sooner(supabase, clock):
    store = MemoryLockoutStore({EMAIL: USER_ID}, policies={"dsu.edu.pk": LockoutPolicy.of(1, 5)})
    response = sign_in(_client(supabase, store), "wrong")
    assert response.status_code == 429
    assert response.json()["message"] == "Too many failed attempts. Try again in 5 minutes."


def test_a_university_without_its_own_limit_uses_the_default(supabase, clock):
    store = MemoryLockoutStore(
        {EMAIL: USER_ID}, policies={"etu.edusync.test": LockoutPolicy.of(5, 30)}
    )
    client = _client(supabase, store)
    sign_in(client, "wrong-1")
    sign_in(client, "wrong-2")
    assert sign_in(client, "wrong-3").status_code == 429


def test_unknown_addresses_of_a_university_get_its_limit_too(supabase, clock):
    store = MemoryLockoutStore(policies={"dsu.edu.pk": LockoutPolicy.of(5, 30)})
    client = _client(supabase, store)
    for attempt in range(4):
        assert sign_in(client, f"wrong-{attempt}", email="nobody@dsu.edu.pk").status_code == 401
    assert sign_in(client, "wrong-5", email="nobody@dsu.edu.pk").status_code == 429


def test_sign_in_without_the_service_role_key_is_unavailable(store, clock):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    app.dependency_overrides[get_lockout_store] = lambda: store
    response = TestClient(app).post(
        "/api/v1/auth/sign-in", json={"email": EMAIL, "password": PASSWORD}
    )
    assert response.status_code == 503


# --- rate limits per device and per address ---------------------------------------------


def test_one_device_gets_10_attempts_per_15_minutes(client):
    for _ in range(10):
        assert sign_in(client, PASSWORD).status_code == 200
    blocked = sign_in(client, PASSWORD)
    assert blocked.status_code == 429
    assert blocked.json()["code"] == "rate_limited"
    assert int(blocked.headers["Retry-After"]) > 800
    # Another device is not affected.
    assert sign_in(client, PASSWORD, device="other-device-0123456789").status_code == 200


def test_changing_the_device_id_does_not_escape_the_address_limit(supabase, store, clock):
    client = _client(supabase, store, rate_limit_login_per_minute=5)
    for n in range(5):
        assert sign_in(client, PASSWORD, device=f"rotating-device-{n:08d}").status_code == 200
    assert sign_in(client, PASSWORD, device="rotating-device-99999999").status_code == 429


def test_without_a_device_id_the_address_is_used(supabase, store, clock):
    client = _client(supabase, store, rate_limit_sign_in_per_device=2)
    for _ in range(2):
        assert sign_in(client, PASSWORD, device="").status_code == 200
    assert sign_in(client, PASSWORD, device="").status_code == 429
