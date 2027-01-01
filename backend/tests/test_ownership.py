import asyncio
import uuid
from typing import Annotated

import pytest
from fastapi import APIRouter, Depends
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.errors import ApiError
from app.core.tenant import CurrentTenant, TenantDb, get_tenant_session
from app.db.accounts import get_account_repository
from app.main import create_app
from app.rbac.ownership import (
    ensure_course_access,
    ensure_event_organizer,
    ensure_event_staff,
    organizes_event,
)
from app.rbac.permissions import Access, Capability, Permission, actors_for, require
from app.rbac.roles import (
    NO_ASSIGNMENTS,
    Assignments,
    DepartmentAssignment,
    EventStaffAssignment,
    SocietyAssignment,
)
from tests.test_auth import SECRET, SUPABASE_URL, FakeAccounts, _account, auth, make_token

COURSE_A, COURSE_B = uuid.uuid4(), uuid.uuid4()
SE = DepartmentAssignment(uuid.uuid4(), "SE", "Software Engineering")
CS = DepartmentAssignment(uuid.uuid4(), "CS", "Computer Science")
CODING = SocietyAssignment(uuid.uuid4(), "Coding Society", "president")
DEBATE_ORGANIZER = SocietyAssignment(uuid.uuid4(), "Debate Society", "organizer")
TECH_WEEK = EventStaffAssignment(uuid.uuid4(), "Tech Week")


class FakeTenantSession:
    """Answers the two course queries from a table of (user, course) pairs."""

    def __init__(self, tenant, teaching=(), enrolled=()):
        self.tenant = tenant
        self.teaching = set(teaching)
        self.enrolled = set(enrolled)
        self.queries = []

    async def scalar(self, statement, params=None):
        sql = str(statement)
        params = dict(params or {})
        params.setdefault("university_id", self.tenant.university_id)
        self.queries.append((sql, params))
        pair = (params["user_id"], params["course_id"])
        if "course_teachers" in sql:
            return pair in self.teaching
        if "enrollments" in sql:
            return pair in self.enrolled
        raise AssertionError(sql)


def permission(role, capability, assignments=NO_ASSIGNMENTS, access=None):
    account = _account(role=role)
    actors = actors_for(role, assignments)
    return Permission(capability, access or Access.OWN, account, actors, assignments)


def tenant_of(p):
    from app.core.tenant import TenantContext

    a = p.account
    return TenantContext(a.university.id, a.university.code, a.id, a.role)


def refused(call):
    with pytest.raises(ApiError) as error:
        call()
    return error.value.status_code == 403 and error.value.code == "forbidden"


def test_teacher_acts_on_an_assigned_course():
    p = permission("teacher", Capability.MANAGE_MATERIALS)
    db = FakeTenantSession(tenant_of(p), teaching={(p.account.id, COURSE_A)})
    asyncio.run(ensure_course_access(p, db, COURSE_A))


def test_teacher_is_refused_another_teachers_course():
    p = permission("teacher", Capability.MANAGE_MATERIALS)
    db = FakeTenantSession(tenant_of(p), teaching={(p.account.id, COURSE_A)})
    assert refused(lambda: asyncio.run(ensure_course_access(p, db, COURSE_B)))


def test_student_acts_on_an_enrolled_course():
    p = permission("student", Capability.VIEW_MATERIALS)
    db = FakeTenantSession(tenant_of(p), enrolled={(p.account.id, COURSE_A)})
    asyncio.run(ensure_course_access(p, db, COURSE_A))


def test_student_is_refused_a_course_they_are_not_enrolled_in():
    p = permission("student", Capability.VIEW_MATERIALS)
    db = FakeTenantSession(tenant_of(p), enrolled={(p.account.id, COURSE_A)})
    assert refused(lambda: asyncio.run(ensure_course_access(p, db, COURSE_B)))


def test_teaching_does_not_count_as_enrolment_or_the_other_way_round():
    teacher = permission("teacher", Capability.VIEW_COURSES)
    student = permission("student", Capability.VIEW_COURSES)
    db_t = FakeTenantSession(tenant_of(teacher), enrolled={(teacher.account.id, COURSE_A)})
    db_s = FakeTenantSession(tenant_of(student), teaching={(student.account.id, COURSE_A)})
    assert refused(lambda: asyncio.run(ensure_course_access(teacher, db_t, COURSE_A)))
    assert refused(lambda: asyncio.run(ensure_course_access(student, db_s, COURSE_A)))


def test_department_head_still_needs_to_teach_the_course():
    p = permission("teacher", Capability.MANAGE_MATERIALS, Assignments(department_head_of=(SE,)))
    db = FakeTenantSession(tenant_of(p))
    assert refused(lambda: asyncio.run(ensure_course_access(p, db, COURSE_A)))


def test_administrator_yes_cell_skips_the_course_check():
    p = permission("university_admin", Capability.VIEW_COURSES, access=Access.YES)
    db = FakeTenantSession(tenant_of(p))
    asyncio.run(ensure_course_access(p, db, COURSE_A))
    assert db.queries == []


def test_course_queries_use_the_callers_user_and_university():
    p = permission("teacher", Capability.MANAGE_MATERIALS)
    db = FakeTenantSession(tenant_of(p), teaching={(p.account.id, COURSE_A)})
    asyncio.run(ensure_course_access(p, db, COURSE_A))
    _, params = db.queries[0]
    assert params["user_id"] == p.account.id
    assert params["university_id"] == p.account.university.id


def test_society_lead_organizes_their_own_societys_events():
    for society in (CODING, DEBATE_ORGANIZER):
        p = permission("student", Capability.SUBMIT_EVENTS, Assignments(societies=(society,)))
        ensure_event_organizer(p, society_id=society.id, department_id=None)


def test_society_lead_is_refused_another_societys_event():
    p = permission("student", Capability.SUBMIT_EVENTS, Assignments(societies=(CODING,)))
    assert refused(
        lambda: ensure_event_organizer(p, society_id=DEBATE_ORGANIZER.id, department_id=None)
    )


def test_a_plain_member_does_not_organize():
    member = SocietyAssignment(CODING.id, CODING.name, "member")
    p = permission("student", Capability.SUBMIT_EVENTS, Assignments(societies=(member,)))
    assert not organizes_event(p, society_id=CODING.id, department_id=None)


def test_department_head_organizes_their_own_departments_events():
    p = permission("teacher", Capability.PUBLISH_EVENTS, Assignments(department_head_of=(SE,)))
    ensure_event_organizer(p, society_id=None, department_id=SE.id)
    assert refused(lambda: ensure_event_organizer(p, society_id=None, department_id=CS.id))


def test_society_lead_cannot_organize_a_department_event():
    p = permission("student", Capability.SUBMIT_EVENTS, Assignments(societies=(CODING,)))
    assert refused(lambda: ensure_event_organizer(p, society_id=None, department_id=SE.id))


@pytest.mark.parametrize("ids", [(None, None), ("both", "both")])
def test_an_event_needs_exactly_one_owner(ids):
    p = permission("student", Capability.SUBMIT_EVENTS, Assignments(societies=(CODING,)))
    society_id = CODING.id if ids[0] else None
    department_id = SE.id if ids[1] else None
    with pytest.raises(ValueError):
        organizes_event(p, society_id=society_id, department_id=department_id)


def test_event_staff_check_in_only_at_their_event():
    p = permission(
        "student", Capability.CHECK_IN_TICKETS, Assignments(event_staff_for=(TECH_WEEK,))
    )
    ensure_event_staff(p, TECH_WEEK.id)
    assert refused(lambda: ensure_event_staff(p, uuid.uuid4()))


@pytest.fixture
def api():
    teacher, other_teacher = _account(role="teacher"), _account(role="teacher")
    student, admin = _account(role="student"), _account(role="university_admin")
    teaching = {(teacher.id, COURSE_A), (other_teacher.id, COURSE_B)}
    enrolled = {(student.id, COURSE_A)}

    router = APIRouter()

    @router.post("/api/v1/test-courses/{course_id}/materials")
    async def upload(
        course_id: uuid.UUID,
        db: TenantDb,
        permission: Annotated[Permission, Depends(require(Capability.MANAGE_MATERIALS))],
    ):
        await ensure_course_access(permission, db, course_id)
        return {"ok": True}

    @router.get("/api/v1/test-courses/{course_id}/materials")
    async def materials(
        course_id: uuid.UUID,
        db: TenantDb,
        permission: Annotated[Permission, Depends(require(Capability.VIEW_MATERIALS))],
    ):
        await ensure_course_access(permission, db, course_id)
        return {"ok": True}

    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    app.include_router(router)
    fake = FakeAccounts([teacher, other_teacher, student, admin])
    app.dependency_overrides[get_account_repository] = lambda: fake

    async def fake_tenant_session(tenant: CurrentTenant):
        return FakeTenantSession(tenant, teaching, enrolled)

    app.dependency_overrides[get_tenant_session] = fake_tenant_session
    client = TestClient(app)

    def call(method, who, course):
        return client.request(
            method,
            f"/api/v1/test-courses/{course}/materials",
            headers=auth(make_token(who.id)),
        ).status_code

    return call, teacher, student, admin


def test_api_teacher_uploads_only_to_their_own_course(api):
    call, teacher, _, _ = api
    assert call("POST", teacher, COURSE_A) == 200
    assert call("POST", teacher, COURSE_B) == 403


def test_api_student_sees_only_enrolled_course_materials(api):
    call, _, student, _ = api
    assert call("GET", student, COURSE_A) == 200
    assert call("GET", student, COURSE_B) == 403


def test_api_role_refusals_come_before_ownership(api):
    call, _, student, admin = api
    assert call("POST", student, COURSE_A) == 403
    assert call("POST", admin, COURSE_A) == 403
    assert call("GET", admin, COURSE_B) == 200
