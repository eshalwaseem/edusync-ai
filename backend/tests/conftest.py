from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app


@pytest.fixture
def settings() -> Settings:
    # _env_file=None: tests never read a developer's local .env file.
    return Settings(_env_file=None, app_env="development")


@pytest.fixture
def client(settings: Settings) -> Iterator[TestClient]:
    # Entering the client runs the app's lifespan (startup and shutdown), as in production.
    with TestClient(create_app(settings)) as test_client:
        yield test_client
