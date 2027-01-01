import asyncio
import uuid

import pytest
from fastapi.routing import APIRoute
from sqlalchemy import text

from app.core.access import get_signed_in_account
from app.core.config import Settings
from app.core.errors import ApiError
from app.core.tenant import TenantContext, TenantSession, get_tenant_context, get_tenant_session
from app.db.database import get_session
from app.main import create_app
from tests.test_auth import DSU, ETU, SECRET, STUDENT, SUPABASE_URL

TENANT = TenantContext(
    university_id=DSU.id, university_code="DSU", user_id=STUDENT.id, role="student"
)

# Routes that may read the database as its owner (no row-level security), and why.
# Everything else reads data through TenantDb (app.core.tenant).
OWNER_ACCESS = {
    "/api/v1/universities/lookup": "public, before sign-in: returns only code and name",
    "/api/v1/auth/sign-in": "public, before sign-in: the lockout table is per email",
    "/api/v1/me": "reads only the caller's own profile and assignments, by the token's user id",
    "/api/v1/me/password": "changes only the caller's own login and must_change_password flag",
}


def test_context_comes_from_the_stored_account():
    tenant = asyncio.run(get_tenant_context(STUDENT))
    assert tenant == TenantContext(
        university_id=STUDENT.university.id,
        university_code="DSU",
        user_id=STUDENT.id,
        role="student",
    )


def test_own_university_resource_is_allowed():
    TENANT.ensure_same_university(DSU.id)


@pytest.mark.parametrize("other", [ETU.id, uuid.uuid4(), None])
def test_other_university_resource_looks_like_it_does_not_exist(other):
    with pytest.raises(ApiError) as error:
        TENANT.ensure_same_university(other)
    assert error.value.status_code == 404
    assert error.value.code == "not_found"


class _RecordingSession:
    def __init__(self):
        self.calls = []

    async def execute(self, statement, params):
        self.calls.append(params)

    async def scalar(self, statement, params):
        self.calls.append(params)


def test_university_id_is_always_the_callers():
    raw = _RecordingSession()
    db = TenantSession(raw, TENANT)
    asyncio.run(db.execute(text("select 1"), {"course": "SE-101"}))
    asyncio.run(db.scalar(text("select 1")))
    assert raw.calls == [
        {"course": "SE-101", "university_id": DSU.id},
        {"university_id": DSU.id},
    ]


def test_asking_for_another_universitys_rows_is_refused():
    db = TenantSession(_RecordingSession(), TENANT)
    with pytest.raises(ApiError) as error:
        asyncio.run(db.execute(text("select 1"), {"university_id": ETU.id}))
    assert error.value.status_code == 404


def test_endpoints_cannot_commit_early():
    db = TenantSession(_RecordingSession(), TENANT)
    assert not hasattr(db, "commit")
    assert not hasattr(db, "rollback")


def _owner_sessions(dependant) -> bool:
    """True if the route reaches get_session outside account loading, the permission
    check (RBAC-02, reads the caller's own assignments) and TenantDb."""
    for sub in dependant.dependencies:
        if sub.call in (get_signed_in_account, get_tenant_session):
            continue
        if hasattr(sub.call, "capability"):
            continue
        if sub.call is get_session or _owner_sessions(sub):
            return True
    return False


def test_routes_read_data_through_the_tenant_session():
    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    owner = {
        route.path
        for route in app.routes
        if isinstance(route, APIRoute)
        and route.path.startswith("/api/v1")
        and _owner_sessions(route.dependant)
    }
    unexplained = owner - set(OWNER_ACCESS)
    assert not unexplained, (
        f"Read data with TenantDb (app.core.tenant) in {unexplained}, or explain in "
        "OWNER_ACCESS why the route must bypass row-level security."
    )


def test_a_normal_endpoint_passes_the_guard():
    """Permission check plus TenantDb is the pattern for every new endpoint."""
    from fastapi import APIRouter, Depends

    from app.core.tenant import TenantDb
    from app.rbac.permissions import Capability, Permission, require

    router = APIRouter()

    @router.get("/api/v1/test-courses")
    async def courses(
        db: TenantDb,
        permission: Permission = Depends(require(Capability.VIEW_COURSES)),  # noqa: B008
    ):
        return {}

    app = create_app(
        Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=SECRET)
    )
    app.include_router(router)
    route = next(r for r in app.routes if getattr(r, "path", "") == "/api/v1/test-courses")
    assert not _owner_sessions(route.dependant)
