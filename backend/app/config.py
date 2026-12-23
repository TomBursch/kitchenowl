from datetime import timedelta
from typing import cast
from celery import Celery, Task
from flask_socketio import SocketIO
from sqlalchemy.engine import URL
from sqlalchemy.event import listen
from apispec import APISpec
from apispec.ext.marshmallow import MarshmallowPlugin
from apispec_webframeworks.flask import FlaskPlugin
from prometheus_client import multiprocess
from prometheus_client.core import CollectorRegistry
from prometheus_flask_exporter import PrometheusMetrics
from werkzeug.exceptions import MethodNotAllowed
from app.errors import (
    NotFoundRequest,
    UnauthorizedRequest,
    ForbiddenRequest,
    InvalidUsage,
)
from app.util import KitchenOwlJSONProvider
from app.helpers.db_model_base import DbModelBase
from oic.oic import Client
from oic.oic.message import RegistrationResponse
from oic.utils.authn.client import CLIENT_AUTHN_METHOD
from flask import Flask, jsonify, request
from flask_basicauth import BasicAuth
from flask_migrate import Migrate
from flask_sqlalchemy import SQLAlchemy
from flask_bcrypt import Bcrypt
from flask_jwt_extended import JWTManager
from flask_apscheduler import APScheduler
import sqlite_icu
import os


def get_secret(env_var: str, default: str = None) -> str | None:
    """Returns secret from file if *_FILE env var is set, otherwise from the env var itself."""
    file_path = os.getenv(f"{env_var}_FILE")
    if file_path:
        try:
            with open(file_path, "r", encoding="utf-8") as f:
                return f.read().strip()
        except Exception as e:
            raise RuntimeError(f"Failed to read {env_var}_FILE: {e}")
    return os.getenv(env_var, default)


MIN_FRONTEND_VERSION = 71
BACKEND_VERSION = 128

APP_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(APP_DIR)

STORAGE_PATH = os.getenv("STORAGE_PATH", PROJECT_DIR)
UPLOAD_FOLDER = STORAGE_PATH + "/upload"
ALLOWED_FILE_EXTENSIONS = {"txt", "pdf", "png", "jpg", "jpeg", "gif", "webp", "jxl"}

FRONT_URL = os.getenv("FRONT_URL")

PRIVACY_POLICY_URL = os.getenv("PRIVACY_POLICY_URL")
TERMS_URL = os.getenv("TERMS_URL")
OPEN_REGISTRATION = os.getenv("OPEN_REGISTRATION", "False").lower() == "true"
DISABLE_USERNAME_PASSWORD_LOGIN = (
    os.getenv("DISABLE_USERNAME_PASSWORD_LOGIN", "False").lower() == "true"
)
EMAIL_MANDATORY = os.getenv("EMAIL_MANDATORY", "False").lower() == "true"
DISABLE_ONBOARDING = os.getenv("DISABLE_ONBOARDING", "False").lower() == "true"

COLLECT_METRICS = os.getenv("COLLECT_METRICS", "False").lower() == "true"

DB_URL = URL.create(
    os.getenv("DB_DRIVER", "sqlite"),
    username=get_secret("DB_USER"),
    password=get_secret("DB_PASSWORD"),
    host=os.getenv("DB_HOST"),
    port=int(cast(str, os.getenv("DB_PORT"))) if os.getenv("DB_PORT") else None,
    database=os.getenv("DB_NAME", STORAGE_PATH + "/database.db"),
)
_SQLITE_SYNCHRONOUS_MODES = {"OFF", "NORMAL", "FULL", "EXTRA"}
DB_SQLITE_SYNCHRONOUS = os.getenv("DB_SQLITE_SYNCHRONOUS", "FULL").upper()
if DB_SQLITE_SYNCHRONOUS not in _SQLITE_SYNCHRONOUS_MODES:
    DB_SQLITE_SYNCHRONOUS = "FULL"

MESSAGE_BROKER = os.getenv("MESSAGE_BROKER")

JWT_ACCESS_TOKEN_EXPIRES = timedelta(minutes=15)
JWT_REFRESH_TOKEN_EXPIRES = timedelta(
    days=int(os.getenv("JWT_REFRESH_TOKEN_EXPIRES", "30"))
)

OIDC_CLIENT_ID = os.getenv("OIDC_CLIENT_ID")
OIDC_CLIENT_SECRET = get_secret("OIDC_CLIENT_SECRET")
OIDC_ISSUER = os.getenv("OIDC_ISSUER")
OIDC_RFC_COMPLIANT_REDIRECT = (
    os.getenv("OIDC_RFC_COMPLIANT_REDIRECT", "True").lower() == "true"
)

GOOGLE_CLIENT_ID = os.getenv("GOOGLE_CLIENT_ID")
GOOGLE_CLIENT_SECRET = get_secret("GOOGLE_CLIENT_SECRET")

APPLE_CLIENT_ID = os.getenv("APPLE_CLIENT_ID")
APPLE_CLIENT_SECRET = get_secret("APPLE_CLIENT_SECRET")

SUPPORTED_LANGUAGES = {
    "en": "English",
    "en_AU": "Australian English",
    "ar": "اَلْعَرَبِيَّةُ",
    "bg": "български език",
    "bn": "বাংলা",
    "br": "Brezhoneg",
    "ca": "Catalan",
    "cs": "čeština",
    "da": "Dansk",
    "de": "Deutsch",
    "de_CH": "Deutsch (Schweiz)",
    "el": "Ελληνικά",
    "es": "Español",
    "et": "Eesti keel",
    "eu": "Euskara",
    "fa": "فارسی",
    "fi": "Suomi",
    "fr": "Français",
    "he": "עִבְרִית‎",
    "hr": "Hrvatski",
    "hu": "Magyar nyelv",
    "id": "Bahasa Indonesia",
    "it": "Italiano",
    "kab": "Taqbaylit",
    "ko": "한국어",
    "lt": "Lietuvių kalba",
    "lv": "Latviešu valoda",
    "nb_NO": "Bokmål",
    "nl": "Nederlands",
    "pl": "Polski",
    "pt": "Português",
    "pt_BR": "Português Brasileiro",
    "ro": "Română",
    "ru": "Русский язык",
    "sk": "Slovenčina",
    "sl": "Slovenščina",
    "sr": "Српски",
    "sv": "Svenska",
    "ta": "தமிழ்",
    "te": "తెలుగు",
    "tr": "Türkçe",
    "uk": "Українська",
    "zbl": "Blissymbols",
    "zh_Hans": "简化字",
    "zh_Hant": "繁體字",
}

Flask.json_provider_class = KitchenOwlJSONProvider

app = Flask(__name__)

jwt_secret = get_secret("JWT_SECRET_KEY", "super-secret")

app.config["UPLOAD_FOLDER"] = UPLOAD_FOLDER
app.config["MAX_CONTENT_LENGTH"] = 32 * 1000 * 1000  # 32MB max upload
app.config["SECRET_KEY"] = jwt_secret
# SQLAlchemy
app.config["SQLALCHEMY_DATABASE_URI"] = DB_URL
app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False
app.config["SQLALCHEMY_ENGINE_OPTIONS"] = {
    "pool_size": int(os.getenv("DB_POOL_SIZE", 5)),
    "max_overflow": int(os.getenv("DB_MAX_OVERFLOW", 10)),
    # Check connections before use so a database restart doesn't cause errors
    "pool_pre_ping": True,
}
# JWT
app.config["JWT_SECRET_KEY"] = jwt_secret
app.config["JWT_ACCESS_TOKEN_EXPIRES"] = JWT_ACCESS_TOKEN_EXPIRES
app.config["JWT_REFRESH_TOKEN_EXPIRES"] = JWT_REFRESH_TOKEN_EXPIRES
app.config["JWT_VERIFY_SUB"] = False
if COLLECT_METRICS:
    # BASIC_AUTH
    app.config["BASIC_AUTH_USERNAME"] = os.getenv("METRICS_USER", "kitchenowl")
    app.config["BASIC_AUTH_PASSWORD"] = get_secret("METRICS_PASSWORD", "ZqQtidgC5n3YXb")

convention = {
    "ix": "ix_%(column_0_label)s",
    "uq": "uq_%(table_name)s_%(column_0_name)s",
    "ck": "ck_%(table_name)s_%(constraint_name)s",
    "fk": "fk_%(table_name)s_%(column_0_name)s_%(referred_table_name)s",
    "pk": "pk_%(table_name)s",
}


db = SQLAlchemy(app, model_class=DbModelBase)
migrate = Migrate(app, db, render_as_batch=True)
bcrypt = Bcrypt(app)
jwt = JWTManager(app)


def is_allowed_socketio_origin(origin: str | None, environ: dict) -> bool:
    """Allow same-origin requests and the FRONT_URL origin."""
    if FRONT_URL and origin == FRONT_URL.removesuffix("/"):
        return True
    # Same-origin check as in python-engineio's default when
    # cors_allowed_origins is unset.
    if "wsgi.url_scheme" not in environ or "HTTP_HOST" not in environ:
        return False
    allowed_origins = [f"{environ['wsgi.url_scheme']}://{environ['HTTP_HOST']}"]
    if "HTTP_X_FORWARDED_PROTO" in environ or "HTTP_X_FORWARDED_HOST" in environ:
        scheme = environ.get("HTTP_X_FORWARDED_PROTO", environ["wsgi.url_scheme"])
        host = environ.get("HTTP_X_FORWARDED_HOST", environ["HTTP_HOST"])
        allowed_origins.append(
            f"{scheme.split(',')[0].strip()}://{host.split(',')[0].strip()}"
        )
    return origin in allowed_origins


socketio = SocketIO(
    app,
    json=app.json,
    logger=app.logger,
    cors_allowed_origins=is_allowed_socketio_origin,
    message_queue=MESSAGE_BROKER,
)
api_spec = APISpec(
    title="KitchenOwl",
    version="v" + str(BACKEND_VERSION),
    openapi_version="3.0.2",
    info={
        "description": "WIP KitchenOwl API documentation",
        "termsOfService": "https://kitchenowl.org/privacy/",
        "contact": {
            "name": "API Support",
            "url": "https://kitchenowl.org/imprint/",
            "email": "support@kitchenowl.org",
        },
        "license": {
            "name": "AGPL 3.0",
            "url": "https://github.com/TomBursch/kitchenowl/blob/main/LICENSE",
        },
    },
    servers=[
        {
            "url": "https://app.kitchenowl.org/api",
            "description": "Official KitchenOwl server instance",
        }
    ],
    externalDocs={
        "description": "Find more info at the official documentation",
        "url": "https://docs.kitchenowl.org",
    },
    plugins=[FlaskPlugin(), MarshmallowPlugin()],
)
api_spec.components.security_scheme(
    "bearerAuth", {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}
)
api_spec.components.security_scheme(
    "bearerRefreshToken", {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}
)

oidc_clients: dict[str, Client] = {}
if FRONT_URL:
    if OIDC_CLIENT_ID and OIDC_CLIENT_SECRET and OIDC_ISSUER:
        oidc_client = Client(client_authn_method=CLIENT_AUTHN_METHOD)
        oidc_client.provider_config(OIDC_ISSUER)
        oidc_client.store_registration_info(
            RegistrationResponse(
                client_id=OIDC_CLIENT_ID, client_secret=OIDC_CLIENT_SECRET
            )
        )
        oidc_clients["custom"] = oidc_client
    if GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET:
        oidc_client = Client(client_authn_method=CLIENT_AUTHN_METHOD)
        oidc_client.provider_config("https://accounts.google.com/")
        oidc_client.store_registration_info(
            RegistrationResponse(
                client_id=GOOGLE_CLIENT_ID,
                client_secret=GOOGLE_CLIENT_SECRET,
            )
        )
        oidc_clients["google"] = oidc_client
    if APPLE_CLIENT_ID and APPLE_CLIENT_SECRET:
        oidc_client = Client(client_authn_method=CLIENT_AUTHN_METHOD)
        oidc_client.provider_config("https://appleid.apple.com/")
        oidc_client.store_registration_info(
            RegistrationResponse(
                client_id=APPLE_CLIENT_ID,
                client_secret=APPLE_CLIENT_SECRET,
            )
        )
        oidc_clients["apple"] = oidc_client


if COLLECT_METRICS:
    basic_auth = BasicAuth(app)
    registry = CollectorRegistry()
    multiprocess.MultiProcessCollector(registry, path="/tmp")
    metrics = PrometheusMetrics(
        app,
        registry=registry,
        path="/metrics/",
        metrics_decorator=basic_auth.required,
        group_by="endpoint",
    )
    metrics.info("app_info", "Application info", version=BACKEND_VERSION)

scheduler = None
celery_app = None
if not MESSAGE_BROKER:
    scheduler = APScheduler()
    scheduler.api_enabled = False
    scheduler.init_app(app)
    scheduler.start()
else:

    class FlaskTask(Task):
        def __call__(self, *args: object, **kwargs: object) -> object:
            with app.app_context():
                return self.run(*args, **kwargs)

    celery_app = Celery(
        app.name + "_tasks",
        broker=MESSAGE_BROKER,
        task_cls=FlaskTask,
        task_ignore_result=True,
    )
    celery_app.set_default()
    app.extensions["celery"] = celery_app


# Load ICU extension and enable WAL for sqlite
if DB_URL.drivername == "sqlite":
    from app.util.normalize_item_name import unaccent

    def on_sqlite_connect(conn, unused):
        conn.enable_load_extension(True)
        conn.load_extension(cast(str, sqlite_icu.extension_path()).replace(".so", ""))
        conn.enable_load_extension(False)
        conn.create_function("unaccent", 1, unaccent)

        cursor = conn.cursor()
        cursor.execute("PRAGMA journal_mode=WAL")
        cursor.execute(f"PRAGMA synchronous={DB_SQLITE_SYNCHRONOUS}")
        cursor.execute("PRAGMA busy_timeout=5000")
        cursor.close()

    with app.app_context():
        listen(db.engine, "connect", on_sqlite_connect)

# Dates are stored as UTC in columns without a time zone. PostgreSQL converts them
# to the time zone of the session, so the session has to use UTC
if DB_URL.get_backend_name() == "postgresql":

    def on_postgres_connect(conn, unused):
        cursor = conn.cursor()
        cursor.execute("SET TIME ZONE 'UTC'")
        cursor.close()
        # Without the commit, the next rollback would undo the setting
        conn.commit()

    with app.app_context():
        listen(db.engine, "connect", on_postgres_connect)


@app.after_request
def add_cors_headers(response):
    if not request.referrer:
        return response
    r = request.referrer[:-1]
    if app.debug or FRONT_URL and r == FRONT_URL:
        response.headers.add("Access-Control-Allow-Origin", r)
        response.headers.add("Access-Control-Allow-Credentials", "true")
        response.headers.add("Access-Control-Allow-Headers", "Content-Type")
        response.headers.add("Access-Control-Allow-Headers", "Cache-Control")
        response.headers.add("Access-Control-Allow-Headers", "X-Requested-With")
        response.headers.add("Access-Control-Allow-Headers", "Authorization")
        response.headers.add(
            "Access-Control-Allow-Methods", "GET, POST, OPTIONS, PUT, DELETE"
        )
    return response


@app.errorhandler(Exception)
def unhandled_exception(e: Exception):
    if type(e) is NotFoundRequest:
        app.logger.info(e)
        return "Requested resource not found", 404
    if type(e) is ForbiddenRequest:
        app.logger.warning(e)
        return "Request forbidden", 403
    if type(e) is InvalidUsage:
        app.logger.warning(e)
        return "Request invalid", 400
    if type(e) is UnauthorizedRequest:
        app.logger.warning(e)
        return "Request unauthorized", 401
    if type(e) is MethodNotAllowed:
        app.logger.warning(e)
        return "The method is not allowed for the requested URL", 405
    app.logger.error(e, exc_info=e)
    return "Something went wrong", 500


@app.errorhandler(404)
def not_found(error):
    return "Requested resource not found", 404


@socketio.on_error_default
def default_socket_error_handler(e):
    app.logger.error(e)


@app.route("/api/openapi", methods=["GET"])
def swagger():
    return jsonify(api_spec.to_dict())
