import logging
from collections.abc import Callable, Coroutine
from dataclasses import dataclass
from enum import IntEnum, StrEnum
from typing import Any

from fastapi import Depends

from app.core.access import get_current_account, get_signed_in_account
from app.core.errors import ApiError
from app.db.accounts import AccountRecord, Accounts
from app.rbac.roles import Assignments, derive_responsibilities

logger = logging.getLogger(__name__)


class Access(IntEnum):
    NO = 0
    OWN = 1
    YES = 2


class Actor(StrEnum):
    UNIVERSITY_ADMIN = "UA"
    EVENTS_SUPERVISOR = "ES"
    DEPARTMENT_HEAD = "DH"
    TEACHER = "T"
    STUDENT = "S"
    SOCIETY_LEAD = "SP/SO"
    EVENT_STAFF = "EST"


class Capability(StrEnum):
    # Not a Table 4 row: every account reads its own profile and changes its own
    # password (FR-006, FR-012).
    OWN_ACCOUNT = "View own profile and change own password"

    # Table 4 rows (the platform-only row is left out, see above).
    MANAGE_STRUCTURE = "Manage university structure and profile"
    MANAGE_USERS = "Create and manage users and roles"
    APPOINT_RESPONSIBILITIES = "Appoint department heads, Events Supervisor"
    MANAGE_COURSES = "Create courses, assign teachers, enroll students"
    VIEW_COURSES = "View courses"
    MANAGE_MATERIALS = "Upload and manage materials"
    VIEW_MATERIALS = "View and download materials"
    ASK_AI_ASSISTANT = "Ask the AI Course Assistant"
    MARK_ATTENDANCE = "Mark classroom attendance"
    VIEW_OWN_RECORDS = "View own attendance and portfolio"
    SUBMIT_EVENTS = "Create and submit events"
    REVIEW_EVENTS = "Approve, reject, request changes on events"
    PUBLISH_EVENTS = "Publish events, assign staff, submit report"
    REGISTER_FOR_EVENTS = "Register for events and view own tickets"
    CONFIRM_PAYMENTS = "Confirm payment of tickets"
    CHECK_IN_TICKETS = "Check in tickets"
    UNIVERSITY_REPORTS = "University reports"


_Y, _O = Access.YES, Access.OWN
UA, ES, DH, T, S, SL, EST = (
    Actor.UNIVERSITY_ADMIN,
    Actor.EVENTS_SUPERVISOR,
    Actor.DEPARTMENT_HEAD,
    Actor.TEACHER,
    Actor.STUDENT,
    Actor.SOCIETY_LEAD,
    Actor.EVENT_STAFF,
)

# Cells left out are "No" (shown as "-" in Table 4).
MATRIX: dict[Capability, dict[Actor, Access]] = {
    Capability.OWN_ACCOUNT: {UA: _Y, T: _Y, S: _Y},
    Capability.MANAGE_STRUCTURE: {UA: _Y},
    Capability.MANAGE_USERS: {UA: _Y},
    Capability.APPOINT_RESPONSIBILITIES: {UA: _Y},
    Capability.MANAGE_COURSES: {UA: _Y},
    Capability.VIEW_COURSES: {UA: _Y, ES: _O, DH: _O, T: _O, S: _O, SL: _O},
    Capability.MANAGE_MATERIALS: {T: _O},
    Capability.VIEW_MATERIALS: {UA: _Y, ES: _O, DH: _O, T: _O, S: _O, SL: _O},
    Capability.ASK_AI_ASSISTANT: {S: _O, SL: _O},
    Capability.MARK_ATTENDANCE: {T: _O},
    Capability.VIEW_OWN_RECORDS: {S: _O, SL: _O},
    Capability.SUBMIT_EVENTS: {DH: _O, SL: _O},
    Capability.REVIEW_EVENTS: {ES: _Y},
    Capability.PUBLISH_EVENTS: {DH: _O, SL: _O},
    Capability.REGISTER_FOR_EVENTS: {UA: _Y, ES: _Y, DH: _Y, T: _Y, S: _Y, SL: _Y, EST: _Y},
    Capability.CONFIRM_PAYMENTS: {DH: _O, SL: _O},
    Capability.CHECK_IN_TICKETS: {EST: _O},
    Capability.UNIVERSITY_REPORTS: {UA: _Y},
}

_ROLE_ACTOR = {"university_admin": UA, "teacher": T, "student": S}


def actors_for(role: str, assignments: Assignments) -> frozenset[Actor]:
    """The matrix columns of a user: their role plus responsibilities they hold."""
    held = derive_responsibilities(role, assignments)
    actors = {_ROLE_ACTOR[role]} if role in _ROLE_ACTOR else set()
    if held.department_head_of:
        actors.add(DH)
    if held.events_supervisor:
        actors.add(ES)
    if held.societies:
        actors.add(SL)
    if held.event_staff_for:
        actors.add(EST)
    return frozenset(actors)


def access_for(actors: frozenset[Actor], capability: Capability) -> Access:
    row = MATRIX[capability]
    return max((row.get(actor, Access.NO) for actor in actors), default=Access.NO)


def forbidden() -> ApiError:
    return ApiError(403, "forbidden", "You do not have permission to do this.")


@dataclass(frozen=True)
class Permission:
    capability: Capability
    access: Access
    account: AccountRecord
    actors: frozenset[Actor]
    assignments: Assignments

    @property
    def own_only(self) -> bool:
        return self.access is Access.OWN

    def ensure_owner(self, owns: bool) -> None:
        """For "Own" cells: refuse unless the item is the user's own or assigned one
        (another teacher's course, a course the student is not enrolled in)."""
        if self.access is Access.YES:
            return
        if not owns:
            raise forbidden()


PermissionCheck = Callable[..., Coroutine[Any, Any, Permission]]


def require(capability: Capability) -> PermissionCheck:
    """Dependency for an endpoint: `permission: Permission = Depends(require(...))`."""
    account_dependency = (
        get_signed_in_account if capability is Capability.OWN_ACCOUNT else get_current_account
    )

    async def check(
        accounts: Accounts,
        account: AccountRecord = Depends(account_dependency),  # noqa: B008
    ) -> Permission:
        stored = await accounts.get_assignments(account.id, account.university.id)
        actors = actors_for(account.role, stored)
        access = access_for(actors, capability)
        if access is Access.NO:
            logger.info("Permission refused: %s for %s", capability.name, sorted(actors))
            raise forbidden()
        return Permission(capability, access, account, actors, stored)

    check.capability = capability  # type: ignore[attr-defined]
    check.__name__ = f"require_{capability.name.lower()}"
    return check
