from functools import wraps

from pydantic import BaseModel, ValidationError

from app.errors import InvalidUsage
from app.helpers.validators import format_validation_error


def validate_socket_args(schema_cls: type[BaseModel]):
    def validate(func):
        @wraps(func)
        def func_wrapper(*args, **kwargs):
            if not schema_cls:
                raise Exception("Invalid usage. Schema class missing")

            try:
                # socket.io already decodes the payload to a dict
                arguments = schema_cls.model_validate(args[0] if args else None)
            except ValidationError as exc:
                raise InvalidUsage(format_validation_error(exc))

            return func(arguments, **kwargs)

        return func_wrapper

    return validate
