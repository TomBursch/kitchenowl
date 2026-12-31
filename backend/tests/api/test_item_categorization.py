import json
from types import SimpleNamespace

import pytest

from app.models import Category, Item
from app.service import item_categorization
from app.service.item_categorization import categorizeItems


class _LLM:
    """Answers with the category name configured for an item name."""

    def __init__(self, answers):
        self.answers = answers
        self.calls = []
        self.before_answer = lambda: None

    def __call__(self, **kwargs):
        items = json.loads(kwargs["messages"][1]["content"])
        self.calls.append(list(items.values()))
        self.before_answer()
        result = [
            {"item": int(id), "category": self.answers.get(name)}
            for id, name in items.items()
        ]
        content = "```json\n" + json.dumps({"items": result}) + "\n```"
        return SimpleNamespace(
            choices=[SimpleNamespace(message=SimpleNamespace(content=content))]
        )


@pytest.fixture
def categories(household_id):
    return {
        name: Category.create_by_name(household_id, name).id
        for name in ("Dairy", "Drinks")
    }


@pytest.fixture
def llm(monkeypatch, categories):
    llm = _LLM({"Skyr": categories["Dairy"], "Mate": categories["Drinks"]})
    monkeypatch.setattr(item_categorization, "completion", llm)
    return llm


@pytest.fixture
def scheduled(monkeypatch):
    scheduled = []
    monkeypatch.setattr(item_categorization, "LLM_CATEGORIZATION_MODEL", "test/model")
    monkeypatch.setattr(item_categorization, "_pending", {})
    monkeypatch.setattr(
        item_categorization.gevent,
        "spawn_later",
        lambda _delay, fn, *args: scheduled.append(lambda: fn(*args)),
    )
    return scheduled


def _category_id(item_id):
    return Item.query.filter(Item.id == item_id).populate_existing().one().category_id


def test_disabled_by_default(household_id, scheduled, monkeypatch):
    monkeypatch.setattr(item_categorization, "LLM_CATEGORIZATION_MODEL", None)
    Item.create_by_name(household_id, "Skyr")
    assert scheduled == []


def test_new_items_are_categorized_in_one_request(
    household_id, categories, llm, scheduled
):
    skyr = Item.create_by_name(household_id, "Skyr").id
    mate = Item.create_by_name(household_id, "Mate").id
    unknown = Item.create_by_name(household_id, "Thingy").id
    assert len(scheduled) == 1
    assert llm.calls == []

    scheduled[0]()

    assert llm.calls == [["Skyr", "Mate", "Thingy"]]
    assert _category_id(skyr) == categories["Dairy"]
    assert _category_id(mate) == categories["Drinks"]
    assert _category_id(unknown) is None

    # Items created afterwards start a new round
    Item.create_by_name(household_id, "Later")
    assert len(scheduled) == 2


def test_item_added_to_shoppinglist_updates_clients(
    user_client_with_household, shoppinglist_id, categories, llm, scheduled, monkeypatch
):
    events = []
    monkeypatch.setattr(
        item_categorization.socketio,
        "emit",
        lambda event, data, to: events.append((event, data["shoppinglist"]["id"], to)),
    )
    res = user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}/add-item-by-name", json={"name": "Skyr"}
    )
    assert res.status_code == 200
    events.clear()
    scheduled[0]()

    household_id = res.get_json()["household_id"]
    assert events == [
        ("shoppinglist:update", shoppinglist_id, f"household/{household_id}")
    ]
    items = user_client_with_household.get(
        f"/api/shoppinglist/{shoppinglist_id}/items"
    ).get_json()
    assert items[0]["category"]["name"] == "Dairy"


def test_item_route_only_queues_without_explicit_category(
    user_client_with_household, household_id, categories, scheduled
):
    url = f"/api/household/{household_id}/item"
    for data in (
        {"name": "A", "category": None},
        {"name": "B", "category": {"id": categories["Dairy"]}},
    ):
        assert user_client_with_household.post(url, json=data).status_code == 200
    assert scheduled == []
    assert user_client_with_household.post(url, json={"name": "C"}).status_code == 200
    assert len(scheduled) == 1


def test_category_picked_by_user_meanwhile_is_kept(household_id, categories, llm):
    item_id = Item.create_by_name(household_id, "Skyr").id

    def pick():
        Item.query.filter(Item.id == item_id).update(
            {"category_id": categories["Drinks"]}
        )
        item_categorization.db.session.commit()

    llm.before_answer = pick
    assert categorizeItems(household_id, {item_id}) == 0
    assert _category_id(item_id) == categories["Drinks"]


def test_invalid_category_is_ignored(household_id, categories, llm):
    item_id = Item.create_by_name(household_id, "Skyr").id
    llm.answers["Skyr"] = 9999
    assert categorizeItems(household_id, {item_id}) == 0
    assert _category_id(item_id) is None


def test_llm_failure_leaves_item_uncategorized(household_id, llm, scheduled):
    item_id = Item.create_by_name(household_id, "Skyr").id

    def fail():
        raise TimeoutError

    llm.before_answer = fail
    scheduled[0]()
    assert _category_id(item_id) is None


def test_large_batches_are_split(household_id, llm, monkeypatch):
    monkeypatch.setattr(item_categorization, "CATEGORIZATION_BATCH_SIZE", 2)
    ids = {Item.create_by_name(household_id, name).id for name in ("a", "b", "c")}
    categorizeItems(household_id, ids)
    assert [len(call) for call in llm.calls] == [2, 1]
