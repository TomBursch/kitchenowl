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


def _get_lists(client, household_id):
    response = client.get(f"/api/household/{household_id}/shoppinglist")
    assert response.status_code == 200
    return response.get_json()


def _add_list(client, household_id, name):
    response = client.post(
        f"/api/household/{household_id}/shoppinglist", json={"name": name}
    )
    assert response.status_code == 200
    return response.get_json()["id"]


def test_shoppinglist_new_list_is_appended(
    user_client_with_household, household_id, shoppinglist_id
):
    new_id = _add_list(user_client_with_household, household_id, "Second")
    data = _get_lists(user_client_with_household, household_id)
    assert [s["id"] for s in data] == [shoppinglist_id, new_id]
    assert all("ordering" in s for s in data)
    assert data[0]["ordering"] < data[1]["ordering"]


def test_shoppinglist_reorder(
    user_client_with_household, household_id, shoppinglist_id
):
    second_id = _add_list(user_client_with_household, household_id, "Second")
    third_id = _add_list(user_client_with_household, household_id, "Third")
    data = _get_lists(user_client_with_household, household_id)
    assert [s["id"] for s in data] == [shoppinglist_id, second_id, third_id]

    response = user_client_with_household.post(
        f"/api/household/{household_id}/shoppinglist/reorder",
        json={"ids": [third_id, second_id, shoppinglist_id]},
    )
    assert response.status_code == 200
    assert response.get_json() == {"msg": "DONE"}

    data = _get_lists(user_client_with_household, household_id)
    assert [s["id"] for s in data] == [third_id, second_id, shoppinglist_id]
    assert [s["ordering"] for s in data] == [0, 1, 2]


def test_shoppinglist_reorder_invalid(
    user_client_with_household, household_id, shoppinglist_id
):
    second_id = _add_list(user_client_with_household, household_id, "Second")

    # A second household with its own list
    response = user_client_with_household.post(
        "/api/household", json={"name": "otherhousehold"}
    )
    assert response.status_code == 200
    other_household_id = response.get_json()["id"]
    other_list_id = _get_lists(user_client_with_household, other_household_id)[0]["id"]

    invalid_bodies = [
        # missing id
        [shoppinglist_id],
        # duplicate id
        [shoppinglist_id, shoppinglist_id],
        [shoppinglist_id, second_id, second_id],
        # list of another household
        [shoppinglist_id, other_list_id],
        [shoppinglist_id, second_id, other_list_id],
        # nonexistent id
        [shoppinglist_id, 999999],
    ]
    for ids in invalid_bodies:
        response = user_client_with_household.post(
            f"/api/household/{household_id}/shoppinglist/reorder", json={"ids": ids}
        )
        assert response.status_code == 400, ids

    # Order is unchanged after the rejected requests
    data = _get_lists(user_client_with_household, household_id)
    assert [s["id"] for s in data] == [shoppinglist_id, second_id]


def test_shoppinglist_new_list_after_reorder_is_appended(
    user_client_with_household, household_id, shoppinglist_id
):
    second_id = _add_list(user_client_with_household, household_id, "Second")
    response = user_client_with_household.post(
        f"/api/household/{household_id}/shoppinglist/reorder",
        json={"ids": [second_id, shoppinglist_id]},
    )
    assert response.status_code == 200

    third_id = _add_list(user_client_with_household, household_id, "Third")
    data = _get_lists(user_client_with_household, household_id)
    assert [s["id"] for s in data] == [second_id, shoppinglist_id, third_id]
    orderings = [s["ordering"] for s in data]
    assert orderings == sorted(orderings)
    assert len(set(orderings)) == 3


def _default_ids(client, household_id):
    return [s["id"] for s in _get_lists(client, household_id) if s["is_default"]]


def test_shoppinglist_new_household_has_default(
    user_client_with_household, household_id, shoppinglist_id
):
    assert _default_ids(user_client_with_household, household_id) == [
        shoppinglist_id
    ]
    second_id = _add_list(user_client_with_household, household_id, "Second")
    lists = {s["id"]: s for s in _get_lists(user_client_with_household, household_id)}
    assert lists[second_id]["is_default"] is False

    response = user_client_with_household.delete(f"/api/shoppinglist/{shoppinglist_id}")
    assert response.status_code == 400


def test_shoppinglist_set_default(
    user_client_with_household, household_id, shoppinglist_id
):
    second_id = _add_list(user_client_with_household, household_id, "Second")

    response = user_client_with_household.post(f"/api/shoppinglist/{second_id}/default")
    assert response.status_code == 200
    data = response.get_json()
    assert data["id"] == second_id
    assert data["is_default"] is True
    assert _default_ids(user_client_with_household, household_id) == [second_id]

    # Setting it again changes nothing
    response = user_client_with_household.post(f"/api/shoppinglist/{second_id}/default")
    assert response.status_code == 200
    assert _default_ids(user_client_with_household, household_id) == [second_id]

    # The new default is protected, the old one can be deleted
    response = user_client_with_household.delete(f"/api/shoppinglist/{second_id}")
    assert response.status_code == 400
    response = user_client_with_household.delete(f"/api/shoppinglist/{shoppinglist_id}")
    assert response.status_code == 200
    assert [s["id"] for s in _get_lists(user_client_with_household, household_id)] == [
        second_id
    ]


def test_shoppinglist_set_default_not_found(user_client_with_household):
    response = user_client_with_household.post("/api/shoppinglist/999999/default")
    assert response.status_code == 404


def test_shoppinglist_default_falls_back_to_lowest_id(
    user_client_with_household, household_id, shoppinglist_id
):
    from app import db
    from app.models import Shoppinglist

    second_id = _add_list(user_client_with_household, household_id, "Second")
    # Data without any flagged list (e.g. lists created before the flag existed)
    for shoppinglist in Shoppinglist.all_from_household(household_id):
        shoppinglist.is_default = False
    db.session.commit()

    assert Shoppinglist.getDefault(household_id).id == shoppinglist_id
    assert Shoppinglist.find_by_id(shoppinglist_id).isDefault()
    assert not Shoppinglist.find_by_id(second_id).isDefault()
    response = user_client_with_household.delete(f"/api/shoppinglist/{shoppinglist_id}")
    assert response.status_code == 400
    response = user_client_with_household.delete(f"/api/shoppinglist/{second_id}")
    assert response.status_code == 200


def test_shoppinglist_set_default_non_member(
    user_client_with_household, household_id, shoppinglist_id
):
    # A second household the user leaves afterwards
    response = user_client_with_household.post(
        "/api/household", json={"name": "otherhousehold"}
    )
    assert response.status_code == 200
    other_household_id = response.get_json()["id"]
    other_default_id = _get_lists(user_client_with_household, other_household_id)[0][
        "id"
    ]
    other_second_id = _add_list(
        user_client_with_household, other_household_id, "Other second"
    )

    user_id = user_client_with_household.get("/api/user").get_json()["id"]
    response = user_client_with_household.delete(
        f"/api/household/{other_household_id}/member/{user_id}"
    )
    assert response.status_code == 200

    response = user_client_with_household.post(
        f"/api/shoppinglist/{other_second_id}/default"
    )
    assert response.status_code == 403

    from app.models import Shoppinglist

    assert Shoppinglist.getDefault(other_household_id).id == other_default_id
    # The user's own household is untouched
    assert _default_ids(user_client_with_household, household_id) == [
        shoppinglist_id
    ]


def test_household_reports_flagged_default_list(
    user_client_with_household, household_id, shoppinglist_id
):
    def reported_default_id():
        response = user_client_with_household.get(f"/api/household/{household_id}")
        assert response.status_code == 200
        return response.get_json()["default_shopping_list"]["id"]

    second_id = _add_list(user_client_with_household, household_id, "Second")
    assert reported_default_id() == shoppinglist_id

    response = user_client_with_household.post(f"/api/shoppinglist/{second_id}/default")
    assert response.status_code == 200
    assert reported_default_id() == second_id

    response = user_client_with_household.post(
        f"/api/shoppinglist/{shoppinglist_id}/default"
    )
    assert response.status_code == 200
    assert reported_default_id() == shoppinglist_id
