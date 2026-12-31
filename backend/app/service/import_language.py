import time
from app.config import app, APP_DIR, SUPPORTED_LANGUAGES, db
from os.path import exists
from typing import cast
import json

from app.errors import NotFoundRequest
from app.models import Item, Category


def _importCategories(
    household_id: int,
    names: dict[str, str],
    attributes: dict[str, dict],
    createCategories: bool,
) -> dict[str, Category]:
    """Returns the household's categories by default key. Without a translation or if the category
    doesn't exist, subcategories fall back to their parent."""
    categories: dict[str, Category] = {}
    # Parents come before their subcategories
    for key, attribute in sorted(
        attributes.items(), key=lambda e: e[1].get("ordering", 0)
    ):
        parent = categories.get(attribute.get("parent", ""))
        category = Category.find_by_default_key(household_id, key)
        if not category and key in names and (parent or "parent" not in attribute):
            category = Category.query.filter(
                Category.household_id == household_id,
                Category.name == names[key],
                Category.parent_id == (parent.id if parent else None),
            ).first()
            if category and not category.default_key:  # migrate to new system
                category.default_key = key
                category.save()
            if not category and createCategories:
                category = Category.create_by_name(
                    household_id,
                    names[key],
                    True,
                    key,
                    parent_id=parent.id if parent else None,
                )
        if category or parent:
            categories[key] = cast(Category, category or parent)
    return categories


def importLanguage(
    household_id: int,
    lang: str,
    bulkSave: bool = False,
    createCategories: bool = True,
):
    """Adds the default items and categories to a household. Existing items keep their category."""
    with app.app_context():
        file_path = f"{APP_DIR}/../templates/l10n/{lang}.json"
        if lang not in SUPPORTED_LANGUAGES or not exists(file_path):
            raise NotFoundRequest("Language code not supported")
        with open(file_path, "r", encoding="utf-8") as f:
            data = json.load(f)
        with open(
            f"{APP_DIR}/../templates/attributes.json", "r", encoding="utf-8"
        ) as f:
            attributes = json.load(f)

        t0 = time.time()
        categories = _importCategories(
            household_id,
            data.get("categories", {}),
            attributes["categories"],
            createCategories,
        )
        models: list[Item] = []
        for key, name in data["items"].items():
            item = Item.find_by_default_key(household_id, key) or Item.find_by_name(
                household_id, name
            )
            if not item:
                # needed to filter out duplicate names
                if bulkSave and any(i.name == name for i in models):
                    continue
                item = Item()
                item.name = name.strip()
                item.household_id = household_id
                item.default = True
                item.default_key = key

            if not item.default_key:  # migrate to new system
                item.default_key = key

            if item.default:
                if (
                    item.name != name.strip()
                    and not Item.find_by_name(household_id, name)
                    and not any(i.name == name for i in models)
                ):
                    item.name = name.strip()

                if key in attributes["items"] and "icon" in attributes["items"][key]:
                    item.icon = attributes["items"][key]["icon"]

                category = categories.get(
                    attributes["items"].get(key, {}).get("category")
                )
                if category and not item.category_id:
                    item.category = category
                if not bulkSave:
                    item.save(keepDefault=True)
                else:
                    models.append(item)

        if bulkSave:
            try:
                db.session.add_all(models)
                db.session.commit()
            except Exception as e:
                db.session.rollback()
                raise e
        app.logger.info(f"Import took: {(time.time() - t0):.3f}s")
