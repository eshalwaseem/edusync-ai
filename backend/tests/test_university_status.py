"""TEN-03 command line. The database side is tested in test_provisioning_db.py."""

import uuid

import pytest

from app.cli import university_status as cli
from app.core.config import Settings
from app.provisioning.models import ProvisioningError
from app.provisioning.status import StatusChange


@pytest.fixture
def settings():
    return Settings(_env_file=None, database_url="postgresql://u:p@db/x")


@pytest.fixture
def calls(monkeypatch):
    """Replaces the database: DSU exists and is active."""
    made = []

    async def fake_run(code, status, settings):
        made.append((code, status))
        if code != "DSU":
            raise ProvisioningError("not_found", "No university has this code.", "code")
        return StatusChange(uuid.uuid4(), "DHA Suffa University", "active", status)

    monkeypatch.setattr(cli, "run", fake_run)
    return made


def test_suspend(calls, settings, capsys):
    assert cli.main(["suspend", "--code", " dsu "], settings) == cli.EXIT_OK

    assert calls == [("DSU", "inactive")]
    assert "DHA Suffa University is suspended" in capsys.readouterr().out


def test_reactivating_an_active_university_changes_nothing(calls, settings, capsys):
    assert cli.main(["reactivate", "--code", "DSU"], settings) == cli.EXIT_OK

    assert calls == [("DSU", "active")]
    assert "already active" in capsys.readouterr().out


def test_unknown_code_is_reported(calls, settings, capsys):
    assert cli.main(["suspend", "--code", "NOPE"], settings) == cli.EXIT_REJECTED
    assert "No university has this code" in capsys.readouterr().err


def test_invalid_code_and_missing_database_are_reported(calls, settings, capsys):
    assert cli.main(["suspend", "--code", "D-S-U"], settings) == cli.EXIT_REJECTED
    assert cli.main(["suspend", "--code", "DSU"], Settings(_env_file=None)) == cli.EXIT_CONFIG

    assert calls == []
    assert "DATABASE_URL" in capsys.readouterr().err


def test_unknown_action_is_refused(settings):
    with pytest.raises(SystemExit):
        cli.main(["delete", "--code", "DSU"], settings)
