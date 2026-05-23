import gevent
from app.config import SUPPORTED_LANGUAGES
from app.helpers import validate_args, authorize_household, RequiredRights
from flask import jsonify, Blueprint
from app.errors import NotFoundRequest
from flask_jwt_extended import current_user, jwt_required
from app.models import Household, HouseholdMember, Shoppinglist, User
from app.service.import_language import importLanguage
from app.service.file_has_access_or_download import file_has_access_or_download
from .schemas import AddHousehold, UpdateHousehold, UpdateHouseholdMember
from app import socketio, db

household = Blueprint("household", __name__)


@household.route("", methods=["GET"])
@jwt_required()
def getUserHouseholds():
    return jsonify(
        [
            e.household.obj_to_dict()
            for e in HouseholdMember.find_by_user(current_user.id)
        ]
    )


@household.route("/<int:household_id>", methods=["GET"])
@jwt_required()
def getHousehold(household_id):
    household = Household.find_by_id(household_id)
    if not household:
        raise NotFoundRequest()

    if current_user:
        member = HouseholdMember.find_by_ids(household_id, current_user.id)
        if current_user.admin or member:
            return jsonify(household.obj_to_dict())

    return jsonify(household.obj_to_public_dict())


@household.route("", methods=["POST"])
@jwt_required()
@validate_args(AddHousehold)
def addHousehold(args: AddHousehold):
    household = Household()
    household.name = args.name
    if args.photo is not None and args.photo != household.photo:
        household.photo = file_has_access_or_download(args.photo, household.photo)
    if args.language and args.language in SUPPORTED_LANGUAGES:
        household.language = args.language
    if args.currency is not None:
        household.currency = args.currency
    if args.planner_feature is not None:
        household.planner_feature = args.planner_feature
    if args.expenses_feature is not None:
        household.expenses_feature = args.expenses_feature
    if args.view_ordering is not None:
        household.view_ordering = args.view_ordering
    if args.link is not None:
        household.link = args.link
    if args.description is not None:
        household.description = args.description

    household.save()

    member = HouseholdMember()
    member.household_id = household.id
    member.user_id = current_user.id
    member.owner = True
    member.save()

    if args.member:
        for uid in args.member:
            if uid == current_user.id:
                continue
            if not User.find_by_id(uid):
                continue
            member = HouseholdMember()
            member.household_id = household.id
            member.user_id = uid
            member.save()

    Shoppinglist(name="Default", household_id=household.id).save()

    if household.language:
        gevent.spawn(importLanguage, household.id, household.language, True)

    return jsonify(household.obj_to_dict())


@household.route("/<int:household_id>", methods=["POST"])
@jwt_required()
@authorize_household(required=RequiredRights.ADMIN)
@validate_args(UpdateHousehold)
def updateHousehold(args: UpdateHousehold, household_id):
    household = Household.find_by_id(household_id)
    if not household:
        raise NotFoundRequest()

    if args.name:
        household.name = args.name
    if args.photo is not None and args.photo != household.photo:
        household.photo = file_has_access_or_download(args.photo, household.photo)
    if (
        args.language
        and not household.language
        and args.language in SUPPORTED_LANGUAGES
    ):
        household.language = args.language
        gevent.spawn(importLanguage, household.id, household.language)
    if args.currency is not None:
        household.currency = args.currency
    if args.planner_feature is not None:
        household.planner_feature = args.planner_feature
    if args.expenses_feature is not None:
        household.expenses_feature = args.expenses_feature
    if args.view_ordering is not None:
        household.view_ordering = args.view_ordering
    if args.link is not None:
        household.link = args.link.strip()[:255]
    if args.description is not None:
        household.description = args.description.strip()[:255]

    household.save()
    return jsonify(household.obj_to_dict())


@household.route("/<int:household_id>", methods=["DELETE"])
@jwt_required()
@authorize_household(required=RequiredRights.ADMIN)
def deleteHouseholdById(household_id: int):
    hms = HouseholdMember.find_by_household(household_id)
    for hm in hms:
        db.session.delete(hm)
    db.session.commit()
    socketio.close_room("household/" + str(household_id))
    return jsonify({"msg": "DONE"})


@household.route("/<int:household_id>/member/<int:user_id>", methods=["PUT"])
@jwt_required()
@authorize_household(required=RequiredRights.ADMIN)
@validate_args(UpdateHouseholdMember)
def putHouseholdMember(args: UpdateHouseholdMember, household_id: int, user_id: int):
    hm = HouseholdMember.find_by_ids(household_id, user_id)
    if not hm:
        household = Household.find_by_id(household_id)
        if not household:
            raise NotFoundRequest()
        hm = HouseholdMember()
        hm.household_id = household_id
        hm.user_id = user_id

    if args.admin is not None:
        hm.admin = args.admin

    hm.save()

    return jsonify(hm.obj_to_user_dict())


@household.route("/<int:household_id>/member/<int:user_id>", methods=["DELETE"])
@jwt_required()
@authorize_household(required=RequiredRights.ADMIN_OR_SELF)
def deleteHouseholdMember(household_id: int, user_id: int):
    hm = HouseholdMember.find_by_ids(household_id, user_id)
    if hm:
        hm.delete()
    return jsonify({"msg": "DONE"})
