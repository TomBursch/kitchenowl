from io import BytesIO

import pytest
from PIL import Image

from app.controller import item_icons_controller
from app.controller.upload import upload_controller
from app.models import (
    File,
    Household,
    HouseholdMember,
    Item,
    Shoppinglist,
    ShoppinglistItems,
    User,
)
from app.service.import_language import importLanguage


def upload(client, filename="tea.png", contents=None):
    if contents is None:
        contents = BytesIO()
        Image.new("RGB", (4, 4), "green").save(contents, format="PNG")
        contents.seek(0)
    response = client.post("/api/upload", data={"file": (contents, filename)})
    assert response.status_code == 200
    return response.get_json()["filename"]


@pytest.fixture(autouse=True)
def image_directory(tmp_path, monkeypatch):
    monkeypatch.setattr(upload_controller, "UPLOAD_FOLDER", tmp_path)
    monkeypatch.setattr(item_icons_controller, "UPLOAD_FOLDER", tmp_path)


@pytest.fixture
def icon(user_client_with_household, household_id):
    client = user_client_with_household
    filename = upload(client)
    response = client.post(
        f"/api/household/{household_id}/item-icons",
        json={"name": " Green tea ", "filename": filename},
    )
    assert response.status_code == 200
    icon = response.get_json()
    assert icon == {"id": icon["id"], "name": "Green tea", "filename": filename}
    return icon


@pytest.fixture
def member_client(user_client_with_household, household_id):
    member = User.create("member", "password", "Household member")
    HouseholdMember(household_id=household_id, user_id=member.id, admin=False).save()
    client = user_client_with_household.application.test_client()
    auth = client.post(
        "/api/auth", json={"username": member.username, "password": "password"}
    )
    client.environ_base["HTTP_AUTHORIZATION"] = (
        f"Bearer {auth.get_json()['access_token']}"
    )
    return client


def test_only_uploader_can_bind_an_unclaimed_file(
    user_client_with_household, household_id, member_client
):
    creator = user_client_with_household
    url = f"/api/household/{household_id}/item-icons"
    payload = {"name": "Tea", "filename": upload(creator)}
    assert member_client.post(url, json=payload).status_code == 400
    assert member_client.get(url).get_json() == []
    assert creator.post(url, json=payload).status_code == 200
    assert member_client.get(url).get_json()[0]["name"] == "Tea"


def test_catalog_reuse_and_legacy_edit(user_client_with_household, household_id, icon):
    client = user_client_with_household
    path = f"/api/household/{household_id}"
    assert client.get(f"{path}/item-icons").get_json() == [icon]
    assert client.get(f"/api/upload/{icon['filename']}").status_code == 200
    retry = {"name": icon["name"], "filename": icon["filename"]}
    assert client.post(f"{path}/item-icons", json=retry).get_json() == icon
    assert (
        client.post(
            f"{path}/item-icons", json={**retry, "filename": upload(client)}
        ).status_code
        == 409
    )

    for name in ("Loose tea", "Tea bags"):
        item = client.post(
            f"{path}/item",
            json={"name": name, "icon": "tea", "custom_icon_id": icon["id"]},
        ).get_json()
        assert item["custom_icon"] == icon
    item_path = f"/api/item/{item['id']}"
    updated = client.post(item_path, json={"name": "Tea bag", "icon": "tea"}).get_json()
    assert updated["custom_icon"] == icon
    reset = client.post(item_path, json={"custom_icon_id": None}).get_json()
    assert "custom_icon" not in reset
    assert reset["icon"] == "tea"
    assert not File.find(icon["filename"]).isUnused()


def test_household_boundaries_and_uploader_leaves(
    user_client_with_household, household_id, icon
):
    client = user_client_with_household
    other = Household(name="Other household").save()
    user_id = client.get("/api/user").get_json()["id"]
    HouseholdMember(household_id=other.id, user_id=user_id).save()
    item = Item(household_id=other.id, name="Other tea").save()
    forbidden_assignment = client.post(
        f"/api/item/{item.id}", json={"custom_icon_id": icon["id"]}
    )
    assert forbidden_assignment.status_code == 404

    HouseholdMember.find_by_ids(household_id, user_id).delete()
    assert client.get(f"/api/household/{household_id}/item-icons").status_code == 403
    assert client.get(f"/api/household/{other.id}/item-icons").get_json() == []
    assert client.get(f"/api/upload/{icon['filename']}").status_code == 403
    assert (
        client.get(
            f"/api/upload/{icon['filename']}", headers={"Authorization": ""}
        ).status_code
        == 401
    )
    assert not File.find(icon["filename"]).isUnused()
    Household.find_by_id(household_id).delete()
    assert File.find(icon["filename"]).isUnused()


def test_foreign_items_never_serialize_their_icon_in_a_shopping_list(
    user_client_with_household, household_id, icon
):
    client = user_client_with_household
    source = client.post(
        f"/api/household/{household_id}/item",
        json={"name": "A house item", "icon": "tea", "custom_icon_id": icon["id"]},
    ).get_json()
    other = Household(name="Other").save()
    user_id = client.get("/api/user").get_json()["id"]
    HouseholdMember(household_id=other.id, user_id=user_id).save()
    shoppinglist = Shoppinglist(name="Other list", household_id=other.id).save()
    route = f"/api/shoppinglist/{shoppinglist.id}"
    suggestions = client.get(f"{route}/suggested-items").get_json()
    assert all("custom_icon" not in item for item in suggestions)

    # Existing list entries can refer to an ingredient from another household.
    ShoppinglistItems(shoppinglist_id=shoppinglist.id, item_id=source["id"]).save()
    ingredient = client.get(f"{route}/items").get_json()[0]
    assert ingredient["icon"] == "tea"
    assert "custom_icon" not in ingredient


def test_invalid_image(user_client_with_household, household_id):
    client = user_client_with_household
    filename = upload(client, contents=BytesIO(b"not an image"))
    url = f"/api/household/{household_id}/item-icons"
    assert (
        client.post(url, json={"name": "Bad", "filename": filename}).status_code == 400
    )
    truncated = BytesIO()
    Image.new("RGB", (100, 100)).save(truncated, format="JPEG")
    filename = upload(client, "truncated.jpg", BytesIO(truncated.getvalue()[:-20]))
    assert (
        client.post(url, json={"name": "Incomplete", "filename": filename}).status_code
        == 400
    )
    assert client.get(url).get_json() == []


def test_image_dimensions_are_limited(
    user_client_with_household, household_id, monkeypatch
):
    monkeypatch.setattr(item_icons_controller, "MAX_ICON_PIXELS", 15)
    client = user_client_with_household
    response = client.post(
        f"/api/household/{household_id}/item-icons",
        json={"name": "Large", "filename": upload(client)},
    )
    assert response.status_code == 400


def test_export_import_maps_only_by_household_name(
    user_client_with_household, household_id, icon
):
    client = user_client_with_household
    path = f"/api/household/{household_id}"
    item = {"name": "House blend", "icon": "tea", "custom_icon_id": icon["id"]}
    client.post(f"{path}/item", json=item)
    exported = client.get(f"{path}/export/items").get_json()
    entry = next(i for i in exported["items"] if i["name"] == item["name"])
    assert entry == {
        "name": "House blend",
        "icon": "tea",
        "custom_icon_name": icon["name"],
    }

    other = Household(name="Other").save()
    user_id = client.get("/api/user").get_json()["id"]
    HouseholdMember(household_id=other.id, user_id=user_id).save()
    target = f"/api/household/{other.id}"
    assert client.post(f"{target}/import", json={"items": [entry]}).status_code == 200
    imported = Item.find_by_name(other.id, entry["name"])
    assert imported.custom_icon is None
    assert imported.icon == "tea"
    matching = client.post(
        f"{target}/item-icons", json={"name": icon["name"], "filename": upload(client)}
    ).get_json()
    assert matching["id"] != icon["id"]
    assert client.post(f"{target}/import", json={"items": [entry]}).status_code == 200
    assert Item.find_by_name(other.id, entry["name"]).custom_icon_id == matching["id"]


def test_public_recipe_uses_bundled_fallback(
    user_client_with_household, household_id, icon
):
    client = user_client_with_household
    path = f"/api/household/{household_id}"
    client.post(
        f"{path}/item",
        json={
            "name": "Mint from the garden",
            "icon": "tea",
            "custom_icon_id": icon["id"],
        },
    )
    recipe = client.post(
        f"{path}/recipe",
        json={
            "name": "Mint tea",
            "description": "",
            "visibility": 2,
            "tags": ["herbs"],
            "items": [{"name": "Mint from the garden", "description": "2 leaves"}],
        },
    ).get_json()
    assert recipe["items"][0]["custom_icon"] == icon
    public = client.get(
        f"/api/recipe/{recipe['id']}", headers={"Authorization": ""}
    ).get_json()
    ingredient = public["items"][0]
    assert ingredient["icon"] == "tea"
    assert "custom_icon" not in ingredient
    assert "custom_icon_id" not in ingredient

    destination = Household(name="Recipe import").save()
    user_id = client.get("/api/user").get_json()["id"]
    HouseholdMember(household_id=destination.id, user_id=user_id).save()
    source = {"url": f"kitchenowl:///recipe/{recipe['id']}"}
    scraped = client.post(f"/api/household/{destination.id}/recipe/scrape", json=source)
    assert scraped.status_code == 200
    assert all("custom_icon" not in row for row in scraped.get_json()["items"].values())

    planner = f"/api/household/{destination.id}/planner"
    assert (
        client.post(f"{planner}/recipe", json={"recipe_id": recipe["id"]}).status_code
        == 200
    )
    HouseholdMember.find_by_ids(household_id, user_id).delete()
    for url in ("/api/recipe/search?query=Mint", "/api/recipe/search-tag?tag=herbs"):
        matches = client.get(url).get_json()
        match = next(row for row in matches if row["id"] == recipe["id"])
        assert "custom_icon" not in match["items"][0]

    planned = client.get(planner).get_json()[0]["recipe"]
    assert planned["items"][0]["icon"] == "tea"
    assert "custom_icon" not in planned["items"][0]
    assert (
        "custom_icon" not in client.get(f"{planner}/recipes").get_json()[0]["items"][0]
    )


def test_second_member_reuses_icon_after_creator_leaves(
    user_client_with_household, household_id, icon, member_client
):
    first_client = user_client_with_household
    creator_id = first_client.get("/api/user").get_json()["id"]
    path = f"/api/household/{household_id}"
    assert member_client.get(f"{path}/item-icons").get_json() == [icon]

    item = member_client.post(
        f"{path}/item", json={"name": "House matcha", "custom_icon_id": icon["id"]}
    ).get_json()
    HouseholdMember.find_by_ids(household_id, creator_id).delete()
    assert member_client.get(f"/api/upload/{icon['filename']}").status_code == 200
    assert (
        member_client.get(f"/api/item/{item['id']}").get_json()["custom_icon"] == icon
    )
    assert first_client.get(f"/api/upload/{icon['filename']}").status_code == 403


def test_default_item_refresh_and_merge(user_client_with_household, household_id, icon):
    client = user_client_with_household
    original = Item(
        name="Tea",
        household_id=household_id,
        icon="tea",
        default=True,
        default_key="tea",
    ).save(keepDefault=True)
    response = client.post(
        f"/api/item/{original.id}", json={"custom_icon_id": icon["id"]}
    )
    assert response.get_json()["default"] is False
    importLanguage(household_id, "en", bulkSave=True)
    merged = Item(name="Loose leaf tea", household_id=household_id).save()
    response = client.post(
        f"/api/item/{merged.id}", json={"merge_item_id": original.id}
    )
    assert response.get_json()["custom_icon"] == icon
    assert response.get_json()["icon"] == "tea"
