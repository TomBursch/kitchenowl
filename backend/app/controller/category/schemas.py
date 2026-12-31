from marshmallow import fields, Schema, validate, EXCLUDE

from app.service.item_categorization import CATEGORIZATION_BATCH_SIZE


class AddCategory(Schema):
    class Meta:
        unknown = EXCLUDE

    name = fields.String(required=True, validate=lambda a: a and not a.isspace())
    parent_id = fields.Integer(validate=lambda a: a > 0, allow_none=True)


class UpdateCategory(Schema):
    name = fields.String(validate=lambda a: a and not a.isspace())
    ordering = fields.Integer(validate=lambda i: i >= 0)

    # makes this a subcategory, null moves it to the top level
    parent_id = fields.Integer(validate=lambda a: a > 0, allow_none=True)

    # if set this merges the specified category into this category thus combining them to one
    merge_category_id = fields.Integer(
        validate=lambda a: a > 0,
        allow_none=True,
    )


class DeleteCategory(Schema):
    name = fields.String(required=True, validate=lambda a: a and not a.isspace())


class SuggestCategories(Schema):
    # ids of the items, clients split larger requests to show the progress
    items = fields.List(
        fields.Integer(),
        required=True,
        validate=validate.Length(1, CATEGORIZATION_BATCH_SIZE),
    )


class SetItemCategories(Schema):
    class ItemCategory(Schema):
        id = fields.Integer(required=True)
        category_id = fields.Integer(required=True)

    items = fields.List(fields.Nested(ItemCategory), required=True)
