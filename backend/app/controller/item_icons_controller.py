from pathlib import Path

from flask import Blueprint, jsonify
from flask_jwt_extended import current_user, jwt_required
from marshmallow import Schema, fields
from PIL import Image
from sqlalchemy.exc import IntegrityError

from app.config import UPLOAD_FOLDER
from app.errors import InvalidUsage, NotFoundRequest
from app.helpers import authorize_household, validate_args
from app.models import File, Household, ItemIcon

item_icons = Blueprint("item_icons", __name__)
MAX_ICON_PIXELS = 16_000_000


class AddItemIcon(Schema):
    name = fields.String(
        required=True, validate=lambda value: 0 < len(value.strip()) <= 128
    )
    filename = fields.String(required=True)


def validate_image(filename: str):
    path = Path(UPLOAD_FOLDER) / filename
    try:
        with Image.open(path, formats=["PNG", "JPEG", "GIF", "WEBP"]) as image:
            if image.format != Image.registered_extensions().get(path.suffix.lower()):
                raise InvalidUsage("Image format does not match the filename")
            if image.width * image.height > MAX_ICON_PIXELS:
                raise InvalidUsage("Icon exceeds 16 megapixels")
            image.verify()
        with Image.open(path) as image:
            image.load()
    except (OSError, ValueError, SyntaxError, Image.DecompressionBombError) as error:
        raise InvalidUsage("Expected a PNG, JPEG, GIF or WebP image") from error


@item_icons.get("")
@jwt_required()
@authorize_household()
def list_item_icons(household_id):
    return jsonify(
        [
            icon.to_item_dict()
            for icon in ItemIcon.all_from_household_by_name(household_id)
        ]
    )


@item_icons.post("")
@jwt_required()
@authorize_household()
@validate_args(AddItemIcon)
def add_item_icon(args, household_id):
    if not Household.find_by_id(household_id):
        raise NotFoundRequest()

    name = args["name"].strip()
    filename = args["filename"]
    named_icon = ItemIcon.query.filter_by(household_id=household_id, name=name)
    existing = named_icon.first()
    if existing and existing.filename == filename:
        return jsonify(existing.to_item_dict())
    if existing:
        return jsonify({"msg": "An icon with this name already exists"}), 409

    upload = File.find(filename)
    if not upload or upload.created_by != current_user.id or not upload.isUnused():
        raise InvalidUsage("Choose a new image upload")
    validate_image(upload.filename)
    # The catalog owns the upload, including after its creator leaves the household.
    upload.created_by = None
    icon = ItemIcon(household_id=household_id, name=name, filename=upload.filename)
    try:
        icon.save()
    except IntegrityError:
        # A concurrent request may already have claimed this name or upload.
        existing = named_icon.first()
        if existing and existing.filename == filename:
            return jsonify(existing.to_item_dict())
        return jsonify({"msg": "Icon name or upload already in use"}), 409
    return jsonify(icon.to_item_dict())
