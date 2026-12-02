from flask import jsonify, Blueprint
from app.config import (
    BACKEND_VERSION,
    MIN_FRONTEND_VERSION,
    PRIVACY_POLICY_URL,
    TERMS_URL,
    OPEN_REGISTRATION,
    EMAIL_MANDATORY,
    DISABLE_USERNAME_PASSWORD_LOGIN,
)
from app.config import SUPPORTED_LANGUAGES, oidc_clients
from app.controller.mcp_oauth_controller import is_mcp_enabled
from app.service.recipe_generation import LLM_RECIPE_GENERATION

health = Blueprint("health", __name__)


@health.route("", methods=["GET"])
def get_health():
    info = {
        "msg": "OK",
        "version": BACKEND_VERSION,
        "min_frontend_version": MIN_FRONTEND_VERSION,
        "oidc_provider": list(oidc_clients.keys()),
    }
    if PRIVACY_POLICY_URL:
        info["privacy_policy"] = PRIVACY_POLICY_URL
    if TERMS_URL:
        info["terms"] = TERMS_URL
    if OPEN_REGISTRATION:
        info["open_registration"] = True
    if EMAIL_MANDATORY:
        info["email_mandatory"] = True
    if DISABLE_USERNAME_PASSWORD_LOGIN:
        info["disable_username_password_login"] = True
    if LLM_RECIPE_GENERATION:
        info["llm_recipe_generation"] = True
    if is_mcp_enabled():
        info["mcp_enabled"] = True
    return jsonify(info)


@health.route("/supported-languages", methods=["GET"])
def getSupportedLanguages():
    return jsonify(SUPPORTED_LANGUAGES)
