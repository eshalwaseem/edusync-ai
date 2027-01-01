from fastapi import APIRouter

from app.api.v1 import auth, dashboard, health, me, password, sign_in_policy, universities

api_router = APIRouter()
api_router.include_router(health.router)
api_router.include_router(universities.router)
api_router.include_router(auth.router)
api_router.include_router(me.router)
api_router.include_router(password.router)
api_router.include_router(sign_in_policy.router)
api_router.include_router(dashboard.router)
