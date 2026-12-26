from fastapi import APIRouter

from app.api.v1 import health, me, universities

api_router = APIRouter()
api_router.include_router(health.router)
api_router.include_router(universities.router)
api_router.include_router(me.router)
