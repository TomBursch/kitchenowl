import time
from app.config import app
from app.models import Household
from app.service.importServices import (
    importItem,
    importRecipe,
    importExpense,
    importShoppinglist,
)
from app.service.recalculate_balances import recalculateBalances
from .schemas import ImportSchema
from app.helpers import validate_args, authorize_household
from flask import jsonify, Blueprint
from flask_jwt_extended import jwt_required
from pydantic import BaseModel

importBP = Blueprint("import", __name__)


def _dump_keep_explicit_nulls(model: BaseModel) -> dict:
    """
    Drop fields that were not sent and default to None, but keep explicit nulls:
    when overwriting an existing recipe they clear the stored value (e.g. photo, time).
    """
    return {
        k: v
        for k, v in model.model_dump().items()
        if v is not None or k in model.model_fields_set
    }


@importBP.route("", methods=["POST"])
@jwt_required()
@authorize_household()
@validate_args(ImportSchema)
def importData(args: ImportSchema, household_id):
    household = Household.find_by_id(household_id)
    if not household:
        return

    app.logger.info("Starting import...")

    t0 = time.time()
    if args.items:
        for item in args.items:
            importItem(household, item.model_dump(exclude_none=True))

    if args.recipes:
        for recipe in args.recipes:
            importRecipe(
                household_id,
                _dump_keep_explicit_nulls(recipe),
                args.recipe_overwrite,
            )

    if args.expenses:
        for expense in args.expenses:
            importExpense(household, expense.model_dump(exclude_none=True))
        recalculateBalances(household.id)

    if args.shoppinglists:
        for shoppinglist in args.shoppinglists:
            importShoppinglist(household, shoppinglist)

    app.logger.info(f"Import took: {(time.time() - t0):.3f}s")
    return jsonify({"msg": "DONE"})
