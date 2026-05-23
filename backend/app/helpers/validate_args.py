import types
from functools import wraps
from typing import Any, Union, get_args, get_origin

from flask import request
from pydantic import BaseModel, ValidationError

from app.errors import InvalidUsage
from app.helpers.validators import format_validation_error


def _is_list_type(annotation: Any) -> bool:
    origin = get_origin(annotation)
    if origin is list:
        return True
    if origin is Union or origin is types.UnionType:
        return any(_is_list_type(a) for a in get_args(annotation))
    return annotation is list


def _query_to_dict(schema_cls: type[BaseModel]) -> dict[str, Any]:
    """
    Convert the (multi-value) query string into a plain dict. Keys that the schema
    declares as lists keep all of their values, every other key keeps the first one.
    """
    data: dict[str, Any] = {}
    for key in request.args.keys():
        field = schema_cls.model_fields.get(key)
        if field is not None and _is_list_type(field.annotation):
            data[key] = request.args.getlist(key)
        else:
            data[key] = request.args.get(key)
    return data


def validate_args(schema_cls: type[BaseModel]):
    def validate(func):
        @wraps(func)
        def func_wrapper(*args, **kwargs):
            try:
                if request.method == "GET":
                    arguments = schema_cls.model_validate(_query_to_dict(schema_cls))
                else:
                    arguments = schema_cls.model_validate_json(request.data)
            except ValidationError as exc:
                raise InvalidUsage(format_validation_error(exc))

            return func(arguments, *args, **kwargs)

        return func_wrapper

    return validate
