import dataclasses
import re
import uuid
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel, ConfigDict, Field, StringConstraints, field_validator
from sqlalchemy import text

from app.core.access import refuse
from app.core.tenant import TenantDb
from app.db.accounts import AccountRecord
from app.rbac.permissions import Capability, Permission, require
from app.rbac.roles import Assignments, Role, SocietyRole, derive_responsibilities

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
    permission: Annotated[Permission, Depends(require(Capability.OWN_ACCOUNT))],
    university_code: Annotated[
        str | None,
        Query(
            max_length=32,
            description="University identified on the login screen. When given, the "
            "account must belong to it.",
        ),
    ] = None,
) -> MeResponse:
    account = permission.account
    code = university_code.strip().upper() if university_code and university_code.strip() else None
    if code is not None and code != account.university.code:
        raise refuse("wrong_university")
    return _me_response(account, permission.assignments)


def _me_response(account: AccountRecord, assignments: Assignments) -> MeResponse:
    held = derive_responsibilities(account.role, assignments)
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



DisplayName = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]

_PHONE = re.compile(r"^\+?[0-9][0-9 ()\-]*$")


class ProfileUpdate(BaseModel):
    """Only these two fields can change. Role, email and university are refused (422)."""

    model_config = ConfigDict(extra="forbid")

    full_name: DisplayName | None = None
    phone: str | None = Field(default=None, max_length=25)

    @field_validator("phone")
    @classmethod
    def _check_phone(cls, value: str | None) -> str | None:
        value = (value or "").strip()
        if not value:
            return None
        digits = sum(c.isdigit() for c in value)
        if not _PHONE.match(value) or not 7 <= digits <= 15:
            raise ValueError("Enter a phone number with 7 to 15 digits, e.g. +92 300 1234567.")
        return value

    @field_validator("full_name")
    @classmethod
    def _name_required(cls, value: str | None) -> str | None:
        if value is None:
            raise ValueError("Your name cannot be empty.")
        return value


_UPDATABLE = ("full_name", "phone")


@router.patch(
    "/me",
    response_model=MeResponse,
    summary="Change the caller's display name or phone number",
    responses={
        403: {"description": "access_denied, or password_change_required"},
        422: {"description": "Invalid value, or a field that cannot be changed"},
    },
)
async def update_me(
    permission: Annotated[Permission, Depends(require(Capability.OWN_ACCOUNT))],
    body: ProfileUpdate,
    db: TenantDb,
) -> MeResponse:
    """AUTH-15 (FR-013, AC-AUTH-7). Send only the fields to change. Written with the
    caller's row-level security context: the database allows only these two columns
    of the caller's own row."""
    account = permission.account
    changes = {name: getattr(body, name) for name in _UPDATABLE if name in body.model_fields_set}
    if changes:
        assignments = ", ".join(f"{name} = :{name}" for name in changes)
        await db.execute(
            text(
                f"update public.profiles set {assignments} "
                "where id = :user_id and university_id = :university_id"
            ),
            {**changes, "user_id": account.id},
        )
        account = dataclasses.replace(account, **changes)
    return _me_response(account, permission.assignments)
