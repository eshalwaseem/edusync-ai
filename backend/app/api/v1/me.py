import uuid
from typing import Annotated, Literal

from fastapi import APIRouter, Query
from pydantic import BaseModel

from app.core.access import SignedInAccount, refuse
from app.db.accounts import Accounts
from app.rbac.roles import Role, SocietyRole, derive_responsibilities

router = APIRouter(tags=["Profile"])


class UniversityRef(BaseModel):
    id: uuid.UUID
    code: str
    name: str


class DepartmentRef(BaseModel):
    id: uuid.UUID
    code: str
    name: str


class SocietyRef(BaseModel):
    id: uuid.UUID
    name: str
    role: SocietyRole


class EventRef(BaseModel):
    id: uuid.UUID
    title: str


class Responsibilities(BaseModel):
    # FR-044: derived from stored assignments, never stored as roles. Empty lists and
    # false mean the account holds no such responsibility.
    department_head_of: list[DepartmentRef] = []
    events_supervisor: bool = False
    societies: list[SocietyRef] = []
    event_staff_for: list[EventRef] = []


class MeResponse(BaseModel):
    id: uuid.UUID
    email: str
    full_name: str
    phone: str | None
    role: Role
    status: Literal["active", "inactive"]
    must_change_password: bool
    university: UniversityRef
    responsibilities: Responsibilities


@router.get(
    "/me",
    response_model=MeResponse,
    summary="Get the caller's profile, role and university",
    responses={
        401: {"description": "Missing or invalid token"},
        403: {"description": "access_denied"},
        429: {"description": "Too many requests (rate_limited)"},
    },
)
async def get_me(
    account: SignedInAccount,
    accounts: Accounts,
    university_code: Annotated[
        str | None,
        Query(
            max_length=32,
            description="University identified on the login screen. When given, the "
            "account must belong to it.",
        ),
    ] = None,
) -> MeResponse:
    code = university_code.strip().upper() if university_code and university_code.strip() else None
    # FR-004: the account must belong to the university identified on the login screen.
    if code is not None and code != account.university.code:
        raise refuse("wrong_university")
    stored = await accounts.get_assignments(account.id, account.university.id)
    held = derive_responsibilities(account.role, stored)
    return MeResponse(
        id=account.id,
        email=account.email,
        full_name=account.full_name,
        phone=account.phone,
        role=account.role,
        status=account.status,
        must_change_password=account.must_change_password,
        university=UniversityRef(
            id=account.university.id,
            code=account.university.code,
            name=account.university.name,
        ),
        responsibilities=Responsibilities(
            department_head_of=[
                DepartmentRef(id=d.id, code=d.code, name=d.name) for d in held.department_head_of
            ],
            events_supervisor=held.events_supervisor,
            societies=[SocietyRef(id=s.id, name=s.name, role=s.role) for s in held.societies],
            event_staff_for=[EventRef(id=e.id, title=e.title) for e in held.event_staff_for],
        ),
    )
