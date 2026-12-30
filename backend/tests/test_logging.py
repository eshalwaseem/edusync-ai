import io
import json
import logging
import sys
from types import SimpleNamespace

import jwt
import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.logging import JsonFormatter, TextFormatter, configure_logging
from app.core.redaction import REDACTED, redact, redact_value
from app.main import create_app

JWT = jwt.encode({"sub": "1234"}, "x" * 32, algorithm="HS256")


@pytest.fixture
def log_output(monkeypatch):
    """What configure_logging() handlers write. Restores the loggers afterwards."""
    names = (None, "uvicorn", "uvicorn.error", "uvicorn.access", "httpx", "httpcore")
    loggers = [logging.getLogger(name) for name in names]
    saved = [(lg, lg.handlers, lg.level, lg.propagate, lg.disabled) for lg in loggers]
    stream = io.StringIO()
    monkeypatch.setattr("app.core.logging.sys", SimpleNamespace(stdout=stream))
    yield stream
    for lg, handlers, level, propagate, disabled in saved:
        lg.handlers, lg.propagate, lg.disabled = handlers, propagate, disabled
        lg.setLevel(level)


def _entries(stream):
    return [json.loads(line) for line in stream.getvalue().splitlines()]


def _record(message, *args, exc_info=None, **extra):
    record = logging.LogRecord("app.test", logging.INFO, __file__, 1, message, args, exc_info)
    record.request_id = "req_1"
    vars(record).update(extra)
    return record


@pytest.mark.parametrize(
    "text",
    [
        "password=hunter2",
        "password: hunter2",
        '{"password": "hunter2"}',
        '{"password": "a\\"hunter2"}',
        "{'new_password': 'hunter2'}",
        "tokens: {'access_token': 'hunter2'}",
        "refresh_token=hunter2&grant=x",
        "SUPABASE_JWT_SECRET=hunter2",
        "apikey: hunter2",
        "Authorization: Bearer hunter2",
        "sent Bearer hunter2",
        "postgresql://postgres:hunter2@db:5432/x",
        "sb_secret_hunter2",
        "[type=string_too_short, input_value={'password': 'hunter2'}, input_type=dict]",
    ],
)
def test_secrets_are_removed_from_text(text):
    result = redact(text)

    assert "hunter2" not in result
    assert REDACTED in result


def test_jwt_is_removed_from_text():
    assert redact(f"got {JWT} from client") == f"got {REDACTED} from client"


@pytest.mark.parametrize(
    "text",
    [
        "Access token rejected: ExpiredSignatureError",
        "GET /api/v1/health 200 1.2ms",
        "SUPABASE_URL is not set; protected endpoints answer 503",
        "https://example.com:8000/path",
    ],
)
def test_ordinary_messages_are_unchanged(text):
    assert redact(text) == text


def test_structured_fields_are_redacted_by_name_and_content():
    value = {"user": "a", "password": "hunter2", "list": [f"Bearer {JWT}", 3], "none": None}

    assert redact_value("body", value) == {
        "user": "a",
        "password": REDACTED,
        "list": [f"Bearer {REDACTED}", 3],
        "none": None,
    }
    assert redact_value("access_token", "hunter2") == REDACTED


def test_json_log_line_has_the_standard_fields():
    entry = json.loads(JsonFormatter().format(_record("Hello %s", "there", status=200)))

    assert entry.pop("timestamp").endswith("+00:00")
    assert entry == {
        "level": "INFO",
        "logger": "app.test",
        "request_id": "req_1",
        "message": "Hello there",
        "status": 200,
    }


@pytest.mark.parametrize("formatter", [JsonFormatter(), TextFormatter()])
def test_exceptions_are_logged_without_secrets(formatter):
    try:
        raise RuntimeError("login failed for password=hunter2")
    except RuntimeError:
        line = formatter.format(_record("Failed", exc_info=sys.exc_info()))

    assert "RuntimeError" in line
    assert "hunter2" not in line


def test_newlines_cannot_forge_a_text_log_line():
    line = TextFormatter().format(_record("GET %s", "/x\nERROR fake"))

    assert "\n" not in line


def test_request_is_logged_with_its_id_and_without_query_or_token(log_output):
    client = TestClient(create_app(Settings(_env_file=None)))

    client.get(
        "/api/v1/health?email=someone@dsu.edu.pk",
        headers={"X-Request-ID": "trace-1", "Authorization": f"Bearer {JWT}"},
    )

    access = [e for e in _entries(log_output) if e["logger"] == "app.access"]
    assert len(access) == 1
    assert access[0]["request_id"] == "trace-1"
    assert access[0]["method"] == "GET"
    assert access[0]["path"] == "/api/v1/health"
    assert access[0]["status"] == 200
    assert "someone@dsu.edu.pk" not in log_output.getvalue()
    assert JWT not in log_output.getvalue()


def test_unhandled_error_is_logged_with_the_request_id(log_output):
    app = create_app(Settings(_env_file=None))

    @app.get("/api/v1/_test/crash")
    async def crash():
        raise RuntimeError("password=hunter2")

    response = TestClient(app, raise_server_exceptions=False).get("/api/v1/_test/crash")

    error = next(e for e in _entries(log_output) if e["message"] == "Unhandled error")
    assert error["request_id"] == response.json()["request_id"]
    assert "Traceback" in error["exception"]
    assert "hunter2" not in log_output.getvalue()
    assert "Traceback" not in response.text


def test_uvicorn_messages_use_the_same_format(log_output):
    logging.getLogger("uvicorn").handlers = [logging.StreamHandler(log_output)]

    configure_logging("INFO")
    logging.getLogger("uvicorn.error").error("Failed with token=hunter2")

    entries = _entries(log_output)
    assert len(entries) == 1
    assert entries[0]["message"] == f"Failed with token={REDACTED}"


def test_text_format_can_be_chosen(log_output):
    configure_logging("INFO", "text")
    logging.getLogger("app").info("Hello")

    assert log_output.getvalue().rstrip().endswith("INFO [-] app: Hello")
