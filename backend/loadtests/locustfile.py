"""Starter Locust scenarios (ODT-05). How to run them: README.md in this folder.

Read-only on purpose: GET requests only, and no sign-in, because failed sign-ins lock real
accounts and every attempt is passed on to Supabase Auth.
"""

import os
import sys
from urllib.parse import urlsplit

import requests
from locust import HttpUser, between, events, task

API = "/api/v1"
LOCAL_HOSTS = {"localhost", "127.0.0.1", "::1"}

# Optional scenarios. Each one runs only when its variable is set.
UNIVERSITY_CODE = os.getenv("LOADTEST_UNIVERSITY_CODE", "").strip()
ACCESS_TOKEN = os.getenv("LOADTEST_ACCESS_TOKEN", "").strip()


def check_target(host: str | None, allowed_host: str) -> None:
    """Refuse a target that is not local or named on purpose, or that is production."""
    name = urlsplit(host or "").hostname
    if name not in LOCAL_HOSTS and (name is None or name != allowed_host.strip().lower()):
        raise RuntimeError(
            f"Refusing to load test {host!r}. Use a local API, or set "
            "LOADTEST_ALLOWED_HOST to the host name of the test environment."
        )
    health = requests.get(f"{host.rstrip('/')}{API}/health", timeout=10)
    health.raise_for_status()
    if health.json().get("environment") == "production":
        raise RuntimeError(f"Refusing to load test {host!r}: it reports APP_ENV=production.")


@events.test_start.add_listener
def _check_before_start(environment, **_kwargs) -> None:
    try:
        check_target(environment.host, os.getenv("LOADTEST_ALLOWED_HOST", ""))
    except (RuntimeError, ValueError, requests.RequestException) as error:
        print(f"Load test not started: {error}", file=sys.stderr, flush=True)
        # Locust logs ordinary exceptions and carries on; SystemExit stops it before any user.
        raise SystemExit(2) from None


class ApiUser(HttpUser):
    wait_time = between(1, 3)

    @task(3)
    def health(self) -> None:
        self.client.get(f"{API}/health")

    if UNIVERSITY_CODE:

        @task(2)
        def university_lookup(self) -> None:
            self.client.get(
                f"{API}/universities/lookup",
                params={"code": UNIVERSITY_CODE},
                name=f"{API}/universities/lookup",
            )

    if ACCESS_TOKEN:

        @task(5)
        def profile(self) -> None:
            self.client.get(f"{API}/me", headers={"Authorization": f"Bearer {ACCESS_TOKEN}"})
