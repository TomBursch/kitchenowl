import pytest


def test_get_shopping_lists(user_client_with_household, household_id):
    response = user_client_with_household.get(
        f"/api/household/{household_id}/shoppinglist",
    )
    assert response.status_code == 200
    data = response.get_json()
    assert len(data) == 1
    assert "household_id" in data[0]
    assert data[0]["household_id"] == household_id
    assert "id" in data[0]
    assert "name" in data[0]


def test_add_item_by_name(user_client_with_household, shoppinglist_id, item_name):
    data = {"name": item_name}
    response = user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}/add-item-by-name", json=data
    )
    assert response.status_code == 200


def test_get_items(user_client_with_household, shoppinglist_id_with_item, item_name):
    response = user_client_with_household.get(
        f"/api/shoppinglist/{shoppinglist_id_with_item}/items"
    )
    assert response.status_code == 200
    data = response.get_json()
    assert len(data) == 1
    assert "name" in data[0]
    assert data[0]["name"] == item_name


def test_remove_item(user_client_with_household, shoppinglist_id_with_item, item_id):
    data = {"item_id": item_id}
    response = user_client_with_household.delete(
        f"/api/shoppinglist/{shoppinglist_id_with_item}/item", json=data
    )
    assert response.status_code == 200
    response = user_client_with_household.get(
        f"/api/shoppinglist/{shoppinglist_id_with_item}/items"
    )
    assert response.status_code == 200
    data = response.get_json()
    assert len(data) == 0


def test_shoppinglist_locations(user_client_with_household, household_id):
    response = user_client_with_household.post(
        f"/api/household/{household_id}/shoppinglist",
        json={
            "name": "Hardware store",
            "locations": [
                {"name": "Store A", "latitude": 48.137, "longitude": 11.575},
                {"latitude": 48.2, "longitude": 11.6, "radius": 300},
            ],
        },
    )
    assert response.status_code == 200
    data = response.get_json()
    assert len(data["locations"]) == 2
    assert data["locations"][0]["name"] == "Store A"
    assert data["locations"][0]["radius"] == 150
    assert data["locations"][1]["name"] is None
    assert data["locations"][1]["radius"] == 300
    shoppinglist_id = data["id"]

    response = user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}",
        json={
            "locations": [{"name": "Store B", "latitude": -33.86, "longitude": 151.2}]
        },
    )
    assert response.status_code == 200
    data = response.get_json()
    assert data["name"] == "Hardware store"
    assert len(data["locations"]) == 1
    assert data["locations"][0]["name"] == "Store B"

    response = user_client_with_household.get(
        f"/api/household/{household_id}/shoppinglist",
    )
    lists = {s["id"]: s for s in response.get_json()}
    assert len(lists[shoppinglist_id]["locations"]) == 1

    # Renaming keeps locations
    response = user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}", json={"name": "DIY"}
    )
    assert len(response.get_json()["locations"]) == 1

    response = user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}", json={"locations": []}
    )
    assert response.get_json()["locations"] == []

    # Deleting a list with locations works
    user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}",
        json={"locations": [{"latitude": 1, "longitude": 1}]},
    )
    response = user_client_with_household.delete(f"/api/shoppinglist/{shoppinglist_id}")
    assert response.status_code == 200


@pytest.mark.parametrize(
    "location",
    [
        {"latitude": 91, "longitude": 0},
        {"latitude": 0, "longitude": -181},
        {"latitude": 0, "longitude": 0, "radius": 10},
        {"longitude": 0},
    ],
)
def test_shoppinglist_locations_invalid(
    user_client_with_household, shoppinglist_id, location
):
    response = user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}", json={"locations": [location]}
    )
    assert response.status_code == 400


def _llm_response(content):
    from types import SimpleNamespace

    return SimpleNamespace(
        choices=[SimpleNamespace(message=SimpleNamespace(content=content))]
    )


def test_parse_items(
    user_client_with_household, shoppinglist_id_with_item, item_name, monkeypatch
):
    from app.controller.shoppinglist import shoppinglist_controller
    from app.service import item_parsing

    content = """```json
{"items": [
  {"name": "ITEM", "description": "2"},
  {"name": "Toilet Paper", "description": ""},
  {"name": "toilet paper", "description": "big pack"},
  {"name": "  ", "description": "nothing"}]}
```""".replace("ITEM", item_name.upper())
    calls = []

    def fake_completion(**kwargs):
        calls.append(kwargs)
        return _llm_response(content)

    monkeypatch.setattr(item_parsing, "completion", fake_completion)
    url = f"/api/shoppinglist/{shoppinglist_id_with_item}/parse-items"
    text = f"two {item_name} and toilet paper"

    monkeypatch.setattr(shoppinglist_controller, "LLM_ITEM_PARSING", False)
    assert user_client_with_household.post(url, json={"text": text}).status_code == 404

    monkeypatch.setattr(shoppinglist_controller, "LLM_ITEM_PARSING", True)
    response = user_client_with_household.post(url, json={"text": text})
    assert response.status_code == 200
    items = response.get_json()
    assert len(items) == 2  # duplicate and empty name removed
    assert items[0]["name"] == item_name and "id" in items[0]  # existing item reused
    assert items[0]["description"] == "2"
    assert items[1] == {"name": "Toilet Paper", "description": ""}

    # the text goes to the LLM as user message, existing items are in the prompt
    messages = calls[-1]["messages"]
    assert messages[-1] == {"role": "user", "content": text}
    assert item_name in messages[0]["content"]

    # parsing does not add anything to the list
    listed = user_client_with_household.get(
        f"/api/shoppinglist/{shoppinglist_id_with_item}/items"
    ).get_json()
    assert [i["name"] for i in listed] == [item_name]


def test_parse_items_invalid_text(
    user_client_with_household, shoppinglist_id, monkeypatch
):
    from app.controller.shoppinglist import shoppinglist_controller

    calls = []
    monkeypatch.setattr(shoppinglist_controller, "LLM_ITEM_PARSING", True)
    monkeypatch.setattr(
        shoppinglist_controller,
        "parseItemsFromText",
        lambda *args: calls.append(args) or [],
    )
    url = f"/api/shoppinglist/{shoppinglist_id}/parse-items"
    assert user_client_with_household.post(url, json={"text": "   "}).status_code == 400
    assert user_client_with_household.post(url, json={}).status_code == 400
    assert (
        user_client_with_household.post(url, json={"text": "a" * 2001}).status_code
        == 400
    )
    # rejected by validation, never sent to the LLM
    assert calls == []


def test_parse_items_llm_error(
    user_client_with_household, shoppinglist_id, monkeypatch
):
    from app.controller.shoppinglist import shoppinglist_controller
    from app.service import item_parsing

    def broken_completion(**kwargs):
        raise RuntimeError("provider down")

    monkeypatch.setattr(item_parsing, "completion", broken_completion)
    monkeypatch.setattr(shoppinglist_controller, "LLM_ITEM_PARSING", True)
    response = user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}/parse-items", json={"text": "milk"}
    )
    assert response.status_code == 400


def test_parse_items_unknown_list(user_client_with_household, monkeypatch):
    from app.controller.shoppinglist import shoppinglist_controller

    monkeypatch.setattr(shoppinglist_controller, "LLM_ITEM_PARSING", True)
    response = user_client_with_household.post(
        "/api/shoppinglist/9999/parse-items", json={"text": "milk"}
    )
    assert response.status_code == 404


def test_health_llm_item_parsing_flag(client, monkeypatch):
    from app.controller import health_controller

    url = "/api/health/8M4F88S8ooi4sMbLBfkkV7ctWwgibW6V"
    monkeypatch.setattr(health_controller, "LLM_ITEM_PARSING", False)
    assert "llm_item_parsing" not in client.get(url).get_json()
    monkeypatch.setattr(health_controller, "LLM_ITEM_PARSING", True)
    assert client.get(url).get_json()["llm_item_parsing"] is True
