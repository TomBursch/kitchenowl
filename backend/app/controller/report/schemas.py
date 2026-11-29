from typing import Annotated

from pydantic import AfterValidator, BaseModel


def _not_whitespace_only(value: str | None) -> str | None:
    # an empty description is fine, a blank (whitespace-only) one is not
    if value and value.isspace():
        raise ValueError("Value must not be just whitespace")
    return value


class AddReport(BaseModel):
    description: Annotated[str | None, AfterValidator(_not_whitespace_only)] = None
    recipe_id: int | None = None
    user_id: int | None = None
