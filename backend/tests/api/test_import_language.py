import pytest

from app.config import db
from app.models import Category, Household, Item
from app.service.import_language import importLanguage


@pytest.fixture
def household(user_client_with_household):
    return Household(name="Import").save().id


def categoryOf(household_id, key):
    db.session.expire_all()
    item = Item.find_by_default_key(household_id, key)
    return item.category.full_name if item.category else None


def test_new_household(household):
    importLanguage(household, "en", bulkSave=True)

    names = [e.full_name for e in Category.all_by_ordering(household)]
    assert names[:4] == [
        "🥬 Fruits and vegetables",
        "🥬 Fruits and vegetables > Fruit",
        "🥬 Fruits and vegetables > Vegetables",
        "🥬 Fruits and vegetables > Fresh herbs",
    ]
    assert categoryOf(household, "turmeric") == "🧂 Spices and sauces > Spices"
    assert categoryOf(household, "flour") == "🧁 Baking"


def test_untranslated_subcategories_use_parent(household):
    importLanguage(household, "fr", bulkSave=True)

    assert not any(e.parent_id for e in Category.all_by_ordering(household))
    assert categoryOf(household, "turmeric") == "🧂 Épices et sauces"


def test_upgrade_keeps_existing_household(household):
    old = Category.create_by_name(household, "🥫 Preserved goods", True, "canned")
    own = Category.create_by_name(household, "Own")
    for key, name, category in (
        ("salt", "Salt", old),
        ("flour", "Flour", own),
        ("canned_beans", "Canned beans", None),
        ("chicken", "Chicken", None),
    ):
        item = Item(name=name, default=True, default_key=key, household_id=household)
        item.category = category
        item.save(keepDefault=True)

    for _ in range(2):
        importLanguage(household, "en", bulkSave=True, createCategories=False)

    assert len(Category.all_by_ordering(household)) == 2
    assert categoryOf(household, "salt") == "🥫 Preserved goods"
    assert categoryOf(household, "flour") == "Own"
    assert categoryOf(household, "canned_beans") == "🥫 Preserved goods"
    assert categoryOf(household, "chicken") is None


def test_upgrade_falls_back_to_parent(household):
    fruits = Category.create_by_name(household, "Fruits", True, "fruits_vegetables")
    importLanguage(household, "en", bulkSave=True, createCategories=False)

    assert categoryOf(household, "apple") == fruits.name
