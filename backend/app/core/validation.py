import re
from typing import Annotated, Literal

from pydantic import AfterValidator, BaseModel, BeforeValidator, ConfigDict, StringConstraints

_CONTROL_CHARS = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")
_CONTROL_CHARS_NO_NEWLINE = re.compile(r"[\x00-\x1f\x7f]")


class RequestModel(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


def _single_line(value: str) -> str:
    if _CONTROL_CHARS_NO_NEWLINE.search(value):
        raise ValueError("must be a single line without control characters")
    return value


def _multi_line(value: str) -> str:
    if _CONTROL_CHARS.search(value):
        raise ValueError("must not contain control characters")
    return value


def _lower(value: str) -> str:
    return value.lower()


def _trim_upper(value: object) -> object:
    # Runs before the pattern check, so "dsu" is accepted as "DSU".
    return value.strip().upper() if isinstance(value, str) else value


SingleLine = Annotated[str, AfterValidator(_single_line)]

EmailAddress = Annotated[
    str,
    StringConstraints(
        strip_whitespace=True,
        max_length=254,
        pattern=r"^[^@\s]{1,64}@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$",
    ),
    AfterValidator(_single_line),
    AfterValidator(_lower),
]

PersonName = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=100),
    AfterValidator(_single_line),
]

PhoneNumber = Annotated[
    str,
    StringConstraints(strip_whitespace=True, pattern=r"^\+?[0-9][0-9 ()-]{6,19}$"),
]

UniversityCode = Annotated[
    str,
    BeforeValidator(_trim_upper),
    StringConstraints(pattern=r"^[A-Z0-9]{2,10}$"),
]

Password = Annotated[str, StringConstraints(min_length=8, max_length=72)]

ShortText = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=200),
    AfterValidator(_single_line),
]

LongText = Annotated[
    str,
    StringConstraints(strip_whitespace=True, max_length=5000),
    AfterValidator(_multi_line),
]

SearchQuery = Annotated[
    str,
    StringConstraints(strip_whitespace=True, max_length=100),
    AfterValidator(_single_line),
]

Role = Literal["student", "teacher", "university_admin"]

AccountStatus = Literal["active", "inactive"]
