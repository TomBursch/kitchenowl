from app.models import Household, Item, ItemIcon, Category


def importItem(household: Household, args: dict):
    item = Item.find_by_name(household.id, args["name"])
    if not item:
        item = Item()
        item.name = args["name"]
        item.household = household
    if "icon" in args:
        item.icon = args["icon"]
    if "custom_icon_name" in args:
        icon = ItemIcon.query.filter_by(
            household_id=household.id, name=args["custom_icon_name"]
        ).first()
        if icon:
            item.custom_icon = icon
    if "category" in args and not item.category_id:
        category = Category.find_by_name(household.id, args["category"])
        if not category:
            category = Category.create_by_name(household.id, args["category"])
        item.category = category
    item.save()
