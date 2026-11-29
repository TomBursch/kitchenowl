from typing import Annotated

from pydantic import AfterValidator, ValidationError


def validate_non_empty_no_at(value: str) -> str:
    """Pydantic AfterValidator: non-blank string without an '@'."""
    if not value or value.isspace() or "@" in value:
        raise ValueError(
            "Value must be non-empty, not just whitespace, and must not contain '@'"
        )
    return value


def validate_non_blank(value: str) -> str:
    """Pydantic AfterValidator: non-blank string that is kept verbatim (e.g. passwords)."""
    if not value or value.isspace():
        raise ValueError("Value must be non-empty and not just whitespace")
    return value


def validate_email_address(value: str) -> str:
    """
    Pydantic AfterValidator: deliberately lenient email check (non-blank, contains '@').

    EmailStr is not used on purpose: it rejects addresses on special-use domains such as
    localhost/.local/.test that self-hosted instances use, and it normalizes the domain
    case, which breaks exact-match lookups of already stored addresses.
    """
    if not value or value.isspace() or "@" not in value:
        raise ValueError("Value must be a valid email address")
    return value


Email = Annotated[str, AfterValidator(validate_email_address)]


def format_validation_error(exc: ValidationError) -> str:
    """
    Compact, log-safe description of a validation error.

    str(ValidationError) embeds the offending input (e.g. the whole request body
    including passwords), so only locations and messages are reported.
    """
    return "; ".join(
        "{}: {}".format(".".join(str(p) for p in e["loc"]) or "<root>", e["msg"])
        for e in exc.errors(
            include_input=False, include_url=False, include_context=False
        )
    )
