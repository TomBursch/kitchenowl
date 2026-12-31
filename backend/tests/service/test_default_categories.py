import json

import pytest

from app.config import APP_DIR

with open(f"{APP_DIR}/../templates/attributes.json", encoding="utf-8") as f:
    ATTRIBUTES = json.load(f)
with open(f"{APP_DIR}/../templates/l10n/en.json", encoding="utf-8") as f:
    ENGLISH = json.load(f)


def test_every_category_exists():
    categories = ATTRIBUTES["categories"]
    assert categories.keys() == ENGLISH["categories"].keys()
    for item in ATTRIBUTES["items"].values():
        assert item.get("category") is None or item["category"] in categories


@pytest.mark.parametrize("key", ATTRIBUTES["categories"])
def test_category_tree(key):
    categories = ATTRIBUTES["categories"]
    parent = categories[key].get("parent")
    if parent:
        assert "parent" not in categories[parent]
        assert categories[parent]["ordering"] < categories[key]["ordering"]


def test_ordering_is_unique():
    orderings = [e["ordering"] for e in ATTRIBUTES["categories"].values()]
    assert len(set(orderings)) == len(orderings)
