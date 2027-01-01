from typing import Annotated

from fastapi import APIRouter, Query
from pydantic import BaseModel

from app.core.errors import ApiError
from app.core.validation import SingleLine
from app.db.accounts import Accounts, candidate_domains

router = APIRouter(tags=["Universities"])

_EMAIL_PATTERN = r"^[^@\s]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"


class UniversityLookup(BaseModel):
    code: str
    name: str


def _not_found() -> ApiError:
    return ApiError(404, "not_found", "We could not find what you were looking for.")


@router.get(
    "/universities/lookup",
    response_model=UniversityLookup,
    summary="Identify the university at login",
    responses={
        404: {"description": "Unknown or suspended university"},
        429: {"description": "Too many requests (rate_limited)"},
    },
)
async def lookup_university(
    accounts: Accounts,
    code: Annotated[
        SingleLine | None,
        Query(max_length=32, description="University code typed by the user."),
    ] = None,
    email: Annotated[
        str | None,
        Query(
            max_length=254,
            pattern=_EMAIL_PATTERN,
            description="Email address; the university is found from its domain "
            "or a parent domain.",
        ),
    ] = None,
) -> UniversityLookup:
    code = code.strip().upper() if code and code.strip() else None
    if (code is None) == (email is None):
        raise ApiError(
            422,
            "validation_failed",
            "Some of the data sent is not valid.",
            details={"fields": [{"field": "code", "problem": "Give either code or email."}]},
        )

    if code is not None:
        university = await accounts.find_active_university_by_code(code)
    else:
        university = await accounts.find_active_university_by_domains(candidate_domains(email))

    if university is None:
        raise _not_found()
    return UniversityLookup(code=university.code, name=university.name)
