"""Removes passwords, tokens and keys from log output (NFR-010, SEC-12).

A safety net: code should still never pass a secret to a logger.
"""

import re
from typing import Any

REDACTED = "[REDACTED]"

_SENSITIVE_NAME = r"(?:password|passwd|secret|token|api[_-]?key|authorization|service_role|cookie)"
_SENSITIVE_KEY = re.compile(_SENSITIVE_NAME, re.IGNORECASE)

# Applied in order.
_PATTERNS: list[tuple[re.Pattern[str], str]] = [
    # Pydantic errors quote the rejected input, which may be a password.
    (re.compile(r"input_value=.*?(?=, input_type=)", re.DOTALL), f"input_value={REDACTED}"),
    # JSON Web Tokens (access tokens, legacy Supabase keys).
    (re.compile(r"\beyJ[\w-]+\.[\w-]+(?:\.[\w-]*)?"), REDACTED),
    (re.compile(r"\bsb_secret_[\w-]+"), REDACTED),
    (re.compile(r"\b(Bearer|Basic)\s+[\w.~+/=-]+", re.IGNORECASE), rf"\1 {REDACTED}"),
    # Passwords in connection strings: scheme://user:password@host
    (re.compile(r"(://[^\s:/@]*:)[^\s/]+@"), rf"\1{REDACTED}@"),
    # password=..., "access_token": "...", api-key: ...
    (
        re.compile(
            rf"({_SENSITIVE_NAME}[\w-]{{0,40}}[\"']?\s*[=:]\s*)"
            r"(\"(?:[^\"\\]|\\.)*\"|'(?:[^'\\]|\\.)*'|[^\s,;&{}\[\]()\"']+)",
            re.IGNORECASE,
        ),
        rf"\1{REDACTED}",
    ),
]


def redact(text: str) -> str:
    for pattern, replacement in _PATTERNS:
        text = pattern.sub(replacement, text)
    return text


def redact_value(name: str, value: Any) -> Any:
    """Make a structured log field safe, by its name and by its content."""
    if _SENSITIVE_KEY.search(name):
        return REDACTED
    if value is None or isinstance(value, bool | int | float):
        return value
    if isinstance(value, dict):
        return {str(k): redact_value(str(k), v) for k, v in value.items()}
    if isinstance(value, list | tuple | set | frozenset):
        return [redact_value("", item) for item in value]
    return redact(str(value))
