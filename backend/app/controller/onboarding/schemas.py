from typing import Annotated

from pydantic import AfterValidator, BaseModel, StringConstraints

from app.helpers.validators import validate_non_blank, validate_non_empty_no_at


class OnboardSchema(BaseModel):
    name: Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
    username: Annotated[str, AfterValidator(validate_non_empty_no_at)]
    password: Annotated[str, AfterValidator(validate_non_blank)]
    device: Annotated[
        str | None, StringConstraints(min_length=1, strip_whitespace=True)
    ] = None
