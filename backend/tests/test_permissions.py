import uuid

import pytest
from fastapi import APIRouter, Depends
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.errors import ApiError
from app.db.accounts import get_account_repository
from app.main import create_app
from app.rbac.permissions import (
    MATRIX,
    Access,
    Actor,
    Capability,
    Permission,
    access_for,
    actors_for,
    require,
)
from app.rbac.roles import (
    NO_ASSIGNMENTS,
    Assignments,
    DepartmentAssignment,
    EventStaffAssignment,
    SocietyAssignment,
)
from tests.test_auth import SECRET, SUPABASE_URL, FakeAccounts, _account, auth, make_token

# SRS v1.0, Section 2.3, Table 4, copied a second time on purpose: a typo in MATRIX
# then shows up here. Columns: UA, ES, DH, T, S, SP/SO, EST ("-" = No).
TABLE_4 = {
    "Manage university structure and profile": "Yes - - - - - -",
    "Create and manage users and roles": "Yes - - - - - -",
    "Appoint department heads, Events Supervisor": "Yes - - - - - -",
    "Create courses, assign teachers, enroll students": "Yes - - - - - -",
    "View courses": "Yes Own Own Own Own Own -",
    "Upload and manage materials": "- - - Own - - -",
    "View and download materials": "Yes Own Own Own Own Own -",
    "Ask the AI Course Assistant": "- - - - Own Own -",
    "Mark classroom attendance": "- - - Own - - -",
    "View own attendance and portfolio": "- - - - Own Own -",
    "Create and submit events": "- - Own - - Own -",
    "Approve, reject, request changes on events": "- Yes - - - - -",
    "Publish events, assign staff, submit report": "- - Own - - Own -",
    "Register for events and view own tickets": "Yes Yes Yes Yes Yes Yes Yes",
    "Confirm payment of tickets": "- - Own - - Own -",
    "Check in tickets": "- - - - - - Own",
    "University reports": "Yes - - - - - -",
}
COLUMNS = [
    Actor.UNIVERSITY_ADMIN,
    Actor.EVENTS_SUPERVISOR,
    Actor.DEPARTMENT_HEAD,
    Actor.TEACHER,
    Actor.STUDENT,
    Actor.SOCIETY_LEAD,
    Actor.EVENT_STAFF,
]
CELL = {"Yes": Access.YES, "Own": Access.OWN, "-": Access.NO}

PUBLIC_ROUTES = {"/api/v1/health", "/api/v1/universities/lookup", "/api/v1/auth/sign-in"}

DEPT = DepartmentAssignment(uuid.uuid4(), "SE", "Software Engineering")
SOCIETY = SocietyAssignment(uuid.uuid4(), "Coding Society", "president")
EVENT = EventStaffAssignment(uuid.uuid4(), "Tech Week")

# One test user per kind of person in the matrix.
PERSONAS = {
    "admin": ("university_admin", NO_ASSIGNMENTS),
    "teacher": ("teacher", NO_ASSIGNMENTS),
    "student": ("student", NO_ASSIGNMENTS),
    "department head": ("teacher", Assignments(department_head_of=(DEPT,))),
    "events supervisor": ("teacher", Assignments(events_supervisor=True)),
    "society president": ("student", Assignments(societies=(SOCIETY,))),
    "student event staff": ("student", Assignments(event_staff_for=(EVENT,))),
    "teacher event staff": ("teacher", Assignments(event_staff_for=(EVENT,))),
}


# --- the matrix is Table 4 ------------------------------------------------------------


def test_matrix_is_table_4():
    matrix_rows = {c.value: row for c, row in MATRIX.items() if c is not Capability.OWN_ACCOUNT}
    assert set(matrix_rows) == set(TABLE_4)
    for capability, cells in TABLE_4.items():
        expected = {actor: CELL[cell] for actor, cell in zip(COLUMNS, cells.split(), strict=True)}
        row = matrix_rows[capability]
        assert {a: row.get(a, Access.NO) for a in COLUMNS} == expected, capability


def test_every_account_can_use_its_own_profile():
    row = MATRIX[Capability.OWN_ACCOUNT]
    assert {row[Actor.UNIVERSITY_ADMIN], row[Actor.TEACHER], row[Actor.STUDENT]} == {Access.YES}


# --- who is which column --------------------------------------------------------------


@pytest.mark.parametrize(
    ("persona", "expected"),
    [
        ("admin", {Actor.UNIVERSITY_ADMIN}),
        ("teacher", {Actor.TEACHER}),
        ("department head", {Actor.TEACHER, Actor.DEPARTMENT_HEAD}),
        ("events supervisor", {Actor.TEACHER, Actor.EVENTS_SUPERVISOR}),
        ("society president", {Actor.STUDENT, Actor.SOCIETY_LEAD}),
        ("student event staff", {Actor.STUDENT, Actor.EVENT_STAFF}),
    ],
)
def test_columns_come_from_role_and_assignments(persona, expected):
    role, assignments = PERSONAS[persona]
    assert actors_for(role, assignments) == expected


def test_a_responsibility_a_role_cannot_hold_gives_nothing():
    # A student listed as department head (bad data) does not become one.
    assert actors_for("student", Assignments(department_head_of=(DEPT,))) == {Actor.STUDENT}


@pytest.mark.parametrize(
    ("persona", "capability", "expected"),
    [
        # R-04: the administrator manages the university, not teaching or events.
        ("admin", Capability.MANAGE_MATERIALS, Access.NO),
        ("admin", Capability.MARK_ATTENDANCE, Access.NO),
        ("admin", Capability.REVIEW_EVENTS, Access.NO),
        ("admin", Capability.CHECK_IN_TICKETS, Access.NO),
        ("admin", Capability.MANAGE_COURSES, Access.YES),
        # Responsibilities add to the role.
        ("teacher", Capability.SUBMIT_EVENTS, Access.NO),
        ("department head", Capability.SUBMIT_EVENTS, Access.OWN),
        ("department head", Capability.MANAGE_MATERIALS, Access.OWN),
        ("events supervisor", Capability.REVIEW_EVENTS, Access.YES),
        ("student", Capability.SUBMIT_EVENTS, Access.NO),
        ("society president", Capability.SUBMIT_EVENTS, Access.OWN),
        ("student", Capability.CHECK_IN_TICKETS, Access.NO),
        ("student event staff", Capability.CHECK_IN_TICKETS, Access.OWN),
        ("teacher event staff", Capability.CHECK_IN_TICKETS, Access.OWN),
        ("teacher", Capability.ASK_AI_ASSISTANT, Access.NO),
        ("student", Capability.MANAGE_COURSES, Access.NO),
    ],
)
def test_access_follows_the_matrix(persona, capability, expected):
    role, assignments = PERSONAS[persona]
    assert access_for(actors_for(role, assignments), capability) is expected


# --- ownership for "Own" cells (used by RBAC-03) ---------------------------------------


def _permission(access):
    account = _account(role="teacher")
    return Permission(Capability.MANAGE_MATERIALS, access, account, frozenset(), NO_ASSIGNMENTS)


def test_own_cells_need_ownership():
    own = _permission(Access.OWN)
    own.ensure_owner(True)
    with pytest.raises(ApiError) as error:
        own.ensure_owner(False)  # another teacher's course, a non-enrolled course
    assert error.value.status_code == 403
    assert error.value.code == "forbidden"


def test_yes_cells_skip_the_ownership_check():
    _permission(Access.YES).ensure_owner(False)


# --- every endpoint, every kind of user (AC-RBAC-2) -------------------------------------


def _declared(route):
    """The capability an endpoint declares with require(...), or None."""
    found = []

    def walk(dependant):
        for sub in dependant.dependencies:
            if hasattr(sub.call, "capability"):
                found.append(sub.call.capability)
            walk(sub)

    walk(route.dependant)
    return found


def _app(extra_router=None):
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    if extra_router is not None:
        app.include_router(extra_router)
    return app


def _api_routes(app):
    return [r for r in app.routes if isinstance(r, APIRoute) and r.path.startswith("/api/v1")]


def test_every_endpoint_declares_exactly_one_permission():
    problems = {}
    for route in _api_routes(_app()):
        if route.path in PUBLIC_ROUTES:
            continue
        declared = _declared(route)
        if len(declared) != 1:
            problems[route.path] = declared
    assert (
        problems == {}
    ), f"Add `Depends(require(Capability...))` (app.rbac.permissions) to: {problems}"


def _calls(app):
    """(method, path, capability) for every protected endpoint of `app`."""
    calls = []
    for route in _api_routes(app):
        if route.path in PUBLIC_ROUTES:
            continue
        path = route.path
        for name in route.param_convertors:
            path = path.replace("{" + name + "}", str(uuid.uuid4()))
        for method in route.methods:
            calls.append((method, path, _declared(route)[0]))
    return calls


def _check_all(app):
    """Calls every protected endpoint as every persona; returns mismatches."""
    personas = {}
    assignments = {}
    for name, (role, held) in PERSONAS.items():
        account = _account(role=role)
        personas[name] = account
        assignments[account.id] = held
    fake = FakeAccounts(list(personas.values()), assignments)
    app.dependency_overrides[get_account_repository] = lambda: fake
    client = TestClient(app)

    mismatches = []
    for method, path, capability in _calls(app):
        for name, account in personas.items():
            role, held = PERSONAS[name]
            allowed = access_for(actors_for(role, held), capability) is not Access.NO
            response = client.request(method, path, headers=auth(make_token(account.id)), json={})
            refused = response.status_code == 403 and response.json()["code"] == "forbidden"
            if allowed == refused:
                mismatches.append((method, path, name, response.status_code))
    return mismatches


def test_every_endpoint_answers_every_user_as_the_matrix_says():
    assert _check_all(_app()) == []


def test_the_check_refuses_and_allows_across_the_whole_matrix():
    # One stand-in endpoint per capability, so every row of the matrix is exercised
    # end to end now, before the course, material and event endpoints exist.
    router = APIRouter()
    for capability in Capability:

        async def endpoint(permission: Permission = Depends(require(capability))):  # noqa: B008
            return {"access": permission.access.name}

        router.add_api_route(f"/api/v1/test-permissions/{capability.name.lower()}", endpoint)
    app = _app(router)
    calls = [c for c in _calls(app) if "/test-permissions/" in c[1]]
    assert len(calls) == len(Capability)
    assert _check_all(app) == []


def test_refusal_is_generic():
    router = APIRouter()

    @router.get("/api/v1/test-permissions/reports")
    async def reports(permission: Permission = Depends(require(Capability.UNIVERSITY_REPORTS))):  # noqa: B008
        return {}

    app = _app(router)
    student = _account(role="student")
    app.dependency_overrides[get_account_repository] = lambda: FakeAccounts([student])
    response = TestClient(app).get(
        "/api/v1/test-permissions/reports", headers=auth(make_token(student.id))
    )
    assert response.status_code == 403
    assert response.json()["code"] == "forbidden"
    assert response.json()["message"] == "You do not have permission to do this."
