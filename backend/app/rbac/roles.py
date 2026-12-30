import uuid
from dataclasses import dataclass
from typing import Literal, get_args

Role = Literal["student", "teacher", "university_admin"]
ROLES: tuple[str, ...] = get_args(Role)

SocietyRole = Literal["president", "organizer"]


@dataclass(frozen=True)
class DepartmentAssignment:
    id: uuid.UUID
    code: str
    name: str


@dataclass(frozen=True)
class SocietyAssignment:
    id: uuid.UUID
    name: str
    role: SocietyRole


@dataclass(frozen=True)
class EventStaffAssignment:
    id: uuid.UUID
    title: str


@dataclass(frozen=True)
class Assignments:
    """Stored assignments of one account. Empty means no responsibilities."""

    department_head_of: tuple[DepartmentAssignment, ...] = ()
    events_supervisor: bool = False
    societies: tuple[SocietyAssignment, ...] = ()
    event_staff_for: tuple[EventStaffAssignment, ...] = ()


NO_ASSIGNMENTS = Assignments()


def derive_responsibilities(role: str, assignments: Assignments) -> Assignments:
    """FR-044: responsibilities appear only where an assignment exists, and only for a
    role that may hold them (SRS 2.3): department head and Events Supervisor are
    teachers (FR-033, FR-034), society president and organizer are students, event
    staff are students or teachers (FR-126). Administrators hold none of them.
    """
    is_teacher = role == "teacher"
    is_student = role == "student"
    return Assignments(
        department_head_of=assignments.department_head_of if is_teacher else (),
        events_supervisor=assignments.events_supervisor and is_teacher,
        societies=assignments.societies if is_student else (),
        event_staff_for=assignments.event_staff_for if (is_teacher or is_student) else (),
    )
