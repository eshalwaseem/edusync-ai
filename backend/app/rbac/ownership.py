import uuid

from sqlalchemy import text

from app.core.tenant import TenantSession
from app.rbac.permissions import Access, Actor, Permission, forbidden
from app.rbac.roles import Assignments, derive_responsibilities


_TEACHES = text(
    "select exists (select 1 from public.course_teachers "
    "where course_id = :course_id and teacher_id = :user_id "
    "and university_id = :university_id)"
)
_ENROLLED = text(
    "select exists (select 1 from public.enrollments "
    "where course_id = :course_id and student_id = :user_id "
    "and university_id = :university_id)"
)


async def teaches_course(db: TenantSession, course_id: uuid.UUID) -> bool:
    return bool(await db.scalar(_TEACHES, {"course_id": course_id, "user_id": db.tenant.user_id}))


async def enrolled_in_course(db: TenantSession, course_id: uuid.UUID) -> bool:
    return bool(await db.scalar(_ENROLLED, {"course_id": course_id, "user_id": db.tenant.user_id}))


async def ensure_course_access(
    permission: Permission, db: TenantSession, course_id: uuid.UUID
) -> None:
    """A teacher only on assigned courses, a student only on enrolled courses."""
    if permission.access is Access.YES:
        return
    if Actor.TEACHER in permission.actors and await teaches_course(db, course_id):
        return
    if Actor.STUDENT in permission.actors and await enrolled_in_course(db, course_id):
        return
    raise forbidden()


# --- societies, departments and events (from the stored assignments, RBAC-01) ---------


def _held(permission: Permission) -> Assignments:
    return derive_responsibilities(permission.account.role, permission.assignments)


def heads_department(permission: Permission, department_id: uuid.UUID) -> bool:
    return any(d.id == department_id for d in _held(permission).department_head_of)


def leads_society(permission: Permission, society_id: uuid.UUID) -> bool:
    return any(
        s.id == society_id and s.role in ("president", "organizer")
        for s in _held(permission).societies
    )


def staffs_event(permission: Permission, event_id: uuid.UUID) -> bool:
    return any(e.id == event_id for e in _held(permission).event_staff_for)


def organizes_event(
    permission: Permission,
    *,
    society_id: uuid.UUID | None,
    department_id: uuid.UUID | None,
) -> bool:
    if (society_id is None) == (department_id is None):
        raise ValueError("An event has exactly one of society_id or department_id")
    if society_id is not None:
        return leads_society(permission, society_id)
    return heads_department(permission, department_id)


def ensure_event_organizer(
    permission: Permission,
    *,
    society_id: uuid.UUID | None,
    department_id: uuid.UUID | None,
) -> None:
    """Create, submit, publish, assign staff, report, confirm payments: own events only."""
    if permission.access is Access.YES:
        return
    if not organizes_event(permission, society_id=society_id, department_id=department_id):
        raise forbidden()


def ensure_event_staff(permission: Permission, event_id: uuid.UUID) -> None:
    """Check in tickets only for events the user is staff of."""
    if permission.access is Access.YES:
        return
    if not staffs_event(permission, event_id):
        raise forbidden()
