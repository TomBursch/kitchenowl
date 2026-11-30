from app.models import Household, Shoppinglist


def importShoppinglist(household: Household, name: str):
    if any(shoppinglist.name == name for shoppinglist in household.shoppinglists):
        return
    Shoppinglist(name=name, household_id=household.id).save()
