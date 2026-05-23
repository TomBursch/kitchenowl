from typing import Annotated, Self

from pydantic import (
    AfterValidator,
    BaseModel,
    StringConstraints,
    model_validator,
)

from app.config import EMAIL_MANDATORY
from app.helpers.validators import (
    Email,
    validate_non_blank,
    validate_non_empty_no_at,
)

NonBlankStr = Annotated[str, StringConstraints(min_length=1, strip_whitespace=True)]
# Passwords must be kept verbatim (no stripping), only blank ones are rejected
Password = Annotated[str, AfterValidator(validate_non_blank)]


class Login(BaseModel):
    username: NonBlankStr
    password: Password
    device: NonBlankStr | None = None


class Signup(BaseModel):
    username: Annotated[str, AfterValidator(validate_non_empty_no_at)]
    email: Email | None = None
    name: NonBlankStr
    password: Password
    device: NonBlankStr | None = None

    @model_validator(mode="after")
    def check_email_mandatory(self) -> Self:
        if EMAIL_MANDATORY and self.email is None:
            raise ValueError("email is required")
        return self


class CreateLongLivedToken(BaseModel):
    device: NonBlankStr


class GetOIDCLoginUrl(BaseModel):
    provider: NonBlankStr | None = None
    kitchenowl_scheme: bool = False


class LoginOIDC(BaseModel):
    state: NonBlankStr
    code: NonBlankStr
    name: NonBlankStr | None = None
    device: NonBlankStr | None = None
