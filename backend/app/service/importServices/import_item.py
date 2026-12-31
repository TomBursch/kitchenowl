from app.models import Household, Item, Category


def importItem(household: Household, args: dict):
    item = Item.find_by_name(household.id, args["name"])
    if not item:
        item = Item()
        item.name = args["name"]
        item.household = household
    if "icon" in args:
        item.icon = args["icon"]
    if "category" in args and not item.category_id:
        item.category = Category.find_or_create_by_full_name(
            household.id, args["category"]
        )
    item.save()
