from typing import Annotated, Literal

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import text

from app.core.tenant import TenantDb
from app.rbac.permissions import Access, Capability, Permission, access_for, require

router = APIRouter(tags=["Dashboard"])


class UniversityRef(BaseModel):
    code: str
    name: str


class CourseItem(BaseModel):
    id: str
    code: str
    title: str


class TeacherCourseItem(CourseItem):
    enrolled_students: int


class MaterialItem(BaseModel):
    id: str
    title: str
    course_code: str
    uploaded_at: str


class StudentDashboard(BaseModel):
    """FR-051: enrolled courses, recent materials, shortcut to the AI Course Assistant."""

    role: Literal["student"] = "student"
    university: UniversityRef
    enrolled_courses: list[CourseItem]
    recent_materials: list[MaterialItem]
    ai_assistant_available: bool


class TeacherDashboard(BaseModel):
    """FR-053: assigned courses with enrolled students, recently uploaded materials."""

    role: Literal["teacher"] = "teacher"
    university: UniversityRef
    assigned_courses: list[TeacherCourseItem]
    recent_materials: list[MaterialItem]


class Totals(BaseModel):
    students: int
    teachers: int
    courses: int


class DepartmentItem(BaseModel):
    id: str
    code: str
    name: str


class FacultyItem(BaseModel):
    id: str
    name: str
    departments: list[DepartmentItem]


class AdminDashboard(BaseModel):
    """FR-055: totals of students, teachers and courses; faculties and departments."""

    role: Literal["university_admin"] = "university_admin"
    university: UniversityRef
    totals: Totals
    faculties: list[FacultyItem]


Dashboard = Annotated[
    StudentDashboard | TeacherDashboard | AdminDashboard, Field(discriminator="role")
]

_PEOPLE = text(
    "select count(*) filter (where role = 'student') as students, "
    "count(*) filter (where role = 'teacher') as teachers "
    "from public.profiles where university_id = :university_id"
)


@router.get(
    "/dashboard",
    response_model=Dashboard,
    summary="The caller's role dashboard, with data of their own university only",
    responses={403: {"description": "access_denied, or password_change_required"}},
)
async def get_dashboard(
    permission: Annotated[Permission, Depends(require(Capability.OWN_ACCOUNT))],
    db: TenantDb,
) -> StudentDashboard | TeacherDashboard | AdminDashboard:
    account = permission.account
    university = UniversityRef(code=account.university.code, name=account.university.name)

    if account.role == "university_admin":
        people = (await db.execute(_PEOPLE)).one()
        return AdminDashboard(
            university=university,
            totals=Totals(students=people.students, teachers=people.teachers, courses=0),
            faculties=[],
        )
    if account.role == "teacher":
        return TeacherDashboard(university=university, assigned_courses=[], recent_materials=[])
    return StudentDashboard(
        university=university,
        enrolled_courses=[],
        recent_materials=[],
        ai_assistant_available=access_for(permission.actors, Capability.ASK_AI_ASSISTANT)
        is not Access.NO,
    )
