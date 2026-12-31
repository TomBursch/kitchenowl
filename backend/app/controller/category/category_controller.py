from app.helpers import validate_args, authorize_household
from flask import current_app, jsonify, Blueprint
from app.errors import InvalidUsage, NotFoundRequest
from flask_jwt_extended import jwt_required
from app.config import db
from app.models import Category
from app.service import item_categorization
from .schemas import (
    AddCategory,
    DeleteCategory,
    SetItemCategories,
    SuggestCategories,
    UpdateCategory,
)

category = Blueprint("category", __name__)
categoryHousehold = Blueprint("category", __name__)


def _setParent(category: Category, parent_id: int | None) -> None:
    if parent_id is None:
        category.parent = None
        return
    parent = Category.find_by_id(parent_id)
    if not parent or not category.canHaveParent(parent):
        raise InvalidUsage("Invalid parent category")
    category.parent = parent


@categoryHousehold.route("", methods=["GET"])
@jwt_required()
@authorize_household()
def getAllCategories(household_id):
    return jsonify([e.obj_to_dict() for e in Category.all_by_ordering(household_id)])


@category.route("/<int:id>", methods=["GET"])
@jwt_required()
def getCategory(id):
    category = Category.find_by_id(id)
    if not category:
        raise NotFoundRequest()
    category.checkAuthorized()
    return jsonify(category.obj_to_dict())


@categoryHousehold.route("", methods=["POST"])
@jwt_required()
@authorize_household()
@validate_args(AddCategory)
def addCategory(args, household_id):
    category = Category()
    category.name = args["name"]
    category.household_id = household_id
    category.ordering = Category.next_ordering(household_id)
    if args.get("parent_id"):
        _setParent(category, args["parent_id"])
    category.save()
    return jsonify(category.obj_to_dict())


@category.route("/<int:id>", methods=["POST", "PATCH"])
@jwt_required()
@validate_args(UpdateCategory)
def updateCategory(args, id):
    category = Category.find_by_id(id)
    if not category:
        raise NotFoundRequest()
    category.checkAuthorized()

    if "name" in args:
        category.rename(args["name"])
    if "parent_id" in args and args["parent_id"] != category.parent_id:
        _setParent(category, args["parent_id"])
        db.session.flush()
    if "ordering" in args and category.ordering != args["ordering"]:
        category.reorder(args["ordering"])
    category.save()

    if "merge_category_id" in args and args["merge_category_id"] != id:
        mergeCategory = Category.find_by_id(args["merge_category_id"])
        if mergeCategory:
            category.merge(mergeCategory)

    return jsonify(category.obj_to_dict())


@category.route("/<int:id>", methods=["DELETE"])
@jwt_required()
def deleteCategoryById(id):
    category = Category.find_by_id(id)
    if not category:
        raise NotFoundRequest()
    category.checkAuthorized()

    category.delete()
    return jsonify({"msg": "DONE"})


@categoryHousehold.route("", methods=["DELETE"])
@jwt_required()
@authorize_household()
@validate_args(DeleteCategory)
def deleteCategoryByName(args, household_id):
    if "name" in args:
        category = Category.find_by_name(household_id, args["name"])
        if category:
            category.delete()
            return jsonify({"msg": "DONE"})
    raise NotFoundRequest()


@categoryHousehold.route("/suggest", methods=["POST"])
@jwt_required()
@authorize_household()
@validate_args(SuggestCategories)
def suggestItemCategories(args, household_id):
    if not item_categorization.LLM_CATEGORIZATION_MODEL:
        raise NotFoundRequest()
    try:
        suggestions = item_categorization.suggestNewCategories(
            household_id, args["items"]
        )
    except Exception:
        current_app.logger.exception("Category suggestion failed")
        return "Category suggestion failed", 400
    return jsonify([{"id": k, "category_id": v} for k, v in suggestions.items()])


@categoryHousehold.route("/items", methods=["POST"])
@jwt_required()
@authorize_household()
@validate_args(SetItemCategories)
def setItemCategories(args, household_id):
    updated = item_categorization.setCategories(
        household_id, {e["id"]: e["category_id"] for e in args["items"]}
    )
    return jsonify({"updated": updated})
