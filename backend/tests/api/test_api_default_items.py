"""Changes to default items survive the import which runs at every server start."""

import pytest

from app import db
from app.models import Category, Item
from app.service.import_language import importLanguage


def _import_default_items(household_id):
    """What upgrade_default_items.py does at every server start"""
    db.session.commit()
    importLanguage(household_id, "en", bulkSave=True)
    db.session.expire_all()


@pytest.fixture
def default_category(user_client_with_household, household_id):
    """A category created by the default item import, with its default items"""
    _import_default_items(household_id)
    category = Category.query.filter(
        Category.household_id == household_id,
        Category.default_key.isnot(None),
    ).first()
    item_ids = [
        i.id for i in Item.query.filter(Item.category_id == category.id).all()
    ]
    assert item_ids
    return {"id": category.id, "name": category.name, "item_ids": item_ids}


def _assert_stays_deleted(household_id, category):
    _import_default_items(household_id)
    assert Category.find_by_name(household_id, category["name"]) is None
    for item_id in category["item_ids"]:
        item = Item.find_by_id(item_id)
        assert item.default is False
        assert item.category_id is None


def test_deleted_category_stays_deleted(
    user_client_with_household, household_id, default_category
):
    res = user_client_with_household.delete(f"/api/category/{default_category['id']}")
    assert res.status_code == 200
    _assert_stays_deleted(household_id, default_category)


def test_category_deleted_by_name_stays_deleted(
    user_client_with_household, household_id, default_category
):
    res = user_client_with_household.delete(
        f"/api/household/{household_id}/category",
        json={"name": default_category["name"]},
    )
    assert res.status_code == 200
    _assert_stays_deleted(household_id, default_category)


def test_merged_category_stays_merged(
    user_client_with_household, household_id, default_category
):
    target = Category.create_by_name(household_id, "My own category").id
    res = user_client_with_household.post(
        f"/api/category/{target}",
        json={"merge_category_id": default_category["id"]},
    )
    assert res.status_code == 200

    _import_default_items(household_id)
    assert Category.find_by_name(household_id, default_category["name"]) is None
    for item_id in default_category["item_ids"]:
        item = Item.find_by_id(item_id)
        assert item.default is False
        assert item.category_id == target


def test_import_leaves_edited_items_alone(
    user_client_with_household, household_id, default_category
):
    item = Item.find_by_id(default_category["item_ids"][0])
    item.name = "renamed by the user"
    item.icon = None
    item.category = None
    item.save()
    item_id = item.id

    _import_default_items(household_id)
    item = Item.find_by_id(item_id)
    assert (item.name, item.icon, item.category_id) == (
        "renamed by the user",
        None,
        None,
    )
