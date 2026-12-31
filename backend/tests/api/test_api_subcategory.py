import pytest

from app.models import Category, Household, Item


@pytest.fixture
def api(user_client_with_household, household_id):
    class Api:
        def add(self, name, parent_id=None, status=200):
            res = user_client_with_household.post(
                f"/api/household/{household_id}/category",
                json={"name": name, "parent_id": parent_id},
            )
            assert res.status_code == status
            return res.get_json()["id"] if status == 200 else None

        def update(self, id, status=200, **kwargs):
            res = user_client_with_household.post(f"/api/category/{id}", json=kwargs)
            assert res.status_code == status
            return res.get_json() if status == 200 else None

        def delete(self, id):
            res = user_client_with_household.delete(f"/api/category/{id}")
            assert res.status_code == 200

        def all(self):
            return user_client_with_household.get(
                f"/api/household/{household_id}/category"
            ).get_json()

        def names(self):
            return [e["name"] for e in self.all()]

    # Start without the default categories
    for e in Category.all_by_ordering(household_id):
        e.delete()
    return Api()


def test_subcategory_has_full_and_short_name(api):
    drinks = api.add("Drinks")
    api.add("Tea", drinks)

    top, sub = api.all()
    assert (top["name"], top["short_name"], top["parent_id"]) == (
        "Drinks",
        "Drinks",
        None,
    )
    assert (sub["name"], sub["short_name"], sub["parent_id"]) == (
        "Drinks > Tea",
        "Tea",
        drinks,
    )


def test_only_one_level(api):
    drinks = api.add("Drinks")
    tea = api.add("Tea", drinks)
    food = api.add("Food")

    api.add("Green tea", tea, status=400)
    api.update(food, parent_id=tea, status=400)
    api.update(drinks, parent_id=food, status=400)
    api.update(drinks, parent_id=drinks, status=400)
    api.update(tea, parent_id=9999, status=400)


def test_parent_of_other_household(api):
    other = Household(name="Other").save()
    foreign = Category.create_by_name(other.id, "Foreign")

    api.add("Tea", foreign.id, status=400)
    api.update(api.add("Drinks"), parent_id=foreign.id, status=400)


def test_change_parent(api):
    drinks = api.add("Drinks")
    food = api.add("Food")
    tea = api.add("Tea", drinks)

    assert api.update(tea, parent_id=food)["name"] == "Food > Tea"
    assert api.update(tea, name="Snacks")["parent_id"] == food
    assert api.update(tea, parent_id=None)["name"] == "Snacks"


def test_rename_with_full_name(api):
    tea = api.add("Tea", api.add("Drinks"))

    # What an app that doesn't know about subcategories sends
    assert api.update(tea, name="Drinks > Tea", ordering=1)["short_name"] == "Tea"
    assert api.update(tea, name="Drinks > Coffee")["short_name"] == "Coffee"
    assert api.update(tea, name="Juice")["short_name"] == "Juice"


def test_subcategories_stay_with_parent(api):
    a, b = api.add("A"), api.add("B")
    a1, _ = api.add("A1", a), api.add("A2", a)
    api.add("B1", b)
    assert api.names() == ["A", "A > A1", "A > A2", "B", "B > B1"]

    api.update(b, ordering=0)
    assert api.names() == ["B", "B > B1", "A", "A > A1", "A > A2"]
    assert [e["ordering"] for e in api.all()] == [0, 1, 2, 3, 4]

    api.update(a1, ordering=4)
    assert api.names() == ["B", "B > B1", "A", "A > A2", "A > A1"]


def test_delete_parent_keeps_subcategories(api):
    drinks = api.add("Drinks")
    tea = api.add("Tea", drinks)
    api.delete(drinks)

    assert [(e["id"], e["name"]) for e in api.all()] == [(tea, "Tea")]


def test_merge_moves_subcategories(api, household_id):
    drinks, food = api.add("Drinks"), api.add("Food")
    tea = api.add("Tea", drinks)
    item = Item.create_by_name(household_id, "Unknown thing")
    item.category_id = tea
    item.save()

    api.update(food, merge_category_id=drinks)
    assert api.names() == ["Food", "Food > Tea"]

    # A category into its own subcategory
    api.update(tea, merge_category_id=food)
    assert api.names() == ["Tea"]

    # A category into the subcategory of another one
    a, b = api.add("A"), api.add("B")
    a1, _ = api.add("A1", a), api.add("B1", b)
    api.update(a1, merge_category_id=b)
    assert set(api.names()) == {"Tea", "A", "A > A1", "A > B1"}
    assert Item.find_by_id(item.id).category_id == tea


def test_find_by_name(api, household_id):
    drinks, food = api.add("Drinks"), api.add("Food")
    api.add("Other", drinks)
    food_other = api.add("Other", food)

    def find(name):
        category = Category.find_by_name(household_id, name)
        return category.id if category else None

    assert find("Food > Other") == food_other
    assert find("Food > Tea") is None
    top = api.add("Other")
    assert find("Other") == top


def test_export_import(api, user_client_with_household, household_id):
    tea = api.add("Tea", api.add("Drinks"))
    item = Item.create_by_name(household_id, "Darjeeling")
    item.category_id = tea
    item.save()
    exported = item.obj_to_export_dict()
    assert exported["category"] == "Drinks > Tea"

    item.delete()
    for e in Category.all_by_ordering(household_id):
        e.delete()
    res = user_client_with_household.post(
        f"/api/household/{household_id}/import", json={"items": [exported]}
    )
    assert res.status_code == 200
    assert api.names() == ["Drinks", "Drinks > Tea"]
