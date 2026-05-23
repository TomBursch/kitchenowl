import os
from flask import Blueprint
from app.config import app, api_spec
import app.controller as api
from app.controller.auth.schemas import (
    CreateLongLivedToken,
    Login,
    LoginOIDC,
    Signup,
)

# Register Endpoints
apiv1 = Blueprint("api", __name__)

api.household.register_blueprint(api.export, url_prefix="/<int:household_id>/export")
api.household.register_blueprint(api.importBP, url_prefix="/<int:household_id>/import")
api.household.register_blueprint(
    api.categoryHousehold, url_prefix="/<int:household_id>/category"
)
api.household.register_blueprint(
    api.plannerHousehold, url_prefix="/<int:household_id>/planner"
)
api.household.register_blueprint(
    api.expenseHousehold, url_prefix="/<int:household_id>/expense"
)
api.household.register_blueprint(
    api.itemHousehold, url_prefix="/<int:household_id>/item"
)
api.household.register_blueprint(
    api.recipeHousehold, url_prefix="/<int:household_id>/recipe"
)
api.household.register_blueprint(
    api.shoppinglistHousehold, url_prefix="/<int:household_id>/shoppinglist"
)
api.household.register_blueprint(api.tagHousehold, url_prefix="/<int:household_id>/tag")

apiv1.register_blueprint(
    api.health, url_prefix="/health/8M4F88S8ooi4sMbLBfkkV7ctWwgibW6V"
)
apiv1.register_blueprint(api.auth, url_prefix="/auth")
apiv1.register_blueprint(api.household, url_prefix="/household")
apiv1.register_blueprint(api.category, url_prefix="/category")
apiv1.register_blueprint(api.expense, url_prefix="/expense")
apiv1.register_blueprint(api.item, url_prefix="/item")
apiv1.register_blueprint(api.onboarding, url_prefix="/onboarding")
apiv1.register_blueprint(api.recipe, url_prefix="/recipe")
apiv1.register_blueprint(api.settings, url_prefix="/settings")
apiv1.register_blueprint(api.shoppinglist, url_prefix="/shoppinglist")
apiv1.register_blueprint(api.tag, url_prefix="/tag")
apiv1.register_blueprint(api.user, url_prefix="/user")
apiv1.register_blueprint(api.upload, url_prefix="/upload")
apiv1.register_blueprint(api.analytics, url_prefix="/analytics")
apiv1.register_blueprint(api.reportBlueprint, url_prefix="/report")

app.register_blueprint(apiv1, url_prefix="/api")

mcp_enabled = os.getenv("KITCHENOWL_MCP_ENABLED", "False").lower() == "true"
if mcp_enabled or app.config.get("TESTING", False):
    app.register_blueprint(api.mcp, url_prefix="/mcp")


# Request body schemas referenced by name in the endpoint docstrings
for model in (Login, Signup, LoginOIDC, CreateLongLivedToken):
    api_spec.components.schema(
        model.__name__,
        model.model_json_schema(ref_template="#/components/schemas/{model}"),
    )

with app.test_request_context():
    for rule in app.url_map.iter_rules():
        api_spec.path(view=app.view_functions[rule.endpoint])
