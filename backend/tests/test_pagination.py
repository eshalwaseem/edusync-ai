"""PLT-02: paginated list envelope (default 20, maximum 100) and its errors."""

import pytest
from fastapi import APIRouter
from fastapi.testclient import TestClient
from pydantic import BaseModel

from app.core.config import Settings
from app.core.pagination import (
    DEFAULT_PAGE_SIZE,
    MAX_PAGE_SIZE,
    Page,
    PageParams,
    Pagination,
)
from app.main import create_app

ALL_ITEMS = [{"n": i} for i in range(1, 135)]  # 134 items


class Item(BaseModel):
    n: int


@pytest.fixture
def client():
    # A small list endpoint used only by these tests.
    router = APIRouter()

    @router.get("/api/v1/test-items", response_model=Page[Item])
    async def list_items(pagination: Pagination) -> Page[Item]:
        rows = ALL_ITEMS[pagination.offset : pagination.offset + pagination.limit]
        return Page.of([Item(**r) for r in rows], pagination, total=len(ALL_ITEMS))

    app = create_app(Settings(_env_file=None))
    app.include_router(router)
    return TestClient(app)


def test_defaults_to_the_first_page_of_20(client):
    body = client.get("/api/v1/test-items").json()

    assert body["page"] == 1
    assert body["page_size"] == DEFAULT_PAGE_SIZE == 20
    assert body["total"] == 134
    assert [i["n"] for i in body["items"]] == list(range(1, 21))


def test_envelope_has_exactly_the_four_fields(client):
    assert set(client.get("/api/v1/test-items").json()) == {"items", "page", "page_size", "total"}


def test_asks_for_a_later_page(client):
    body = client.get("/api/v1/test-items", params={"page": 3, "page_size": 50}).json()

    assert [i["n"] for i in body["items"]] == list(range(101, 135))  # last 34 items
    assert (body["page"], body["page_size"], body["total"]) == (3, 50, 134)


def test_maximum_page_size_is_100(client):
    body = client.get("/api/v1/test-items", params={"page_size": 100}).json()
    assert len(body["items"]) == MAX_PAGE_SIZE == 100


def test_a_page_past_the_end_is_empty_but_keeps_the_total(client):
    body = client.get("/api/v1/test-items", params={"page": 9}).json()
    assert body["items"] == []
    assert body["total"] == 134


@pytest.mark.parametrize(
    ("params", "field"),
    [
        ({"page_size": 101}, "page_size"),
        ({"page_size": 0}, "page_size"),
        ({"page": 0}, "page"),
        ({"page": -1}, "page"),
        ({"page": "two"}, "page"),
    ],
)
def test_invalid_paging_gets_the_standard_422(client, params, field):
    response = client.get("/api/v1/test-items", params=params)

    assert response.status_code == 422
    body = response.json()
    assert body["code"] == "validation_failed"
    assert any(f["field"] == field for f in body["details"]["fields"])
    assert body["request_id"]


def test_offset_and_limit_for_database_queries():
    assert (PageParams(1, 20).offset, PageParams(1, 20).limit) == (0, 20)
    assert (PageParams(3, 50).offset, PageParams(3, 50).limit) == (100, 50)
