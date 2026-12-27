import uuid
from dataclasses import dataclass
from typing import Annotated

from pydantic import BeforeValidator, Field, StringConstraints, field_validator, model_validator

from app.core.validation import EmailAddress, PersonName, RequestModel, ShortText, UniversityCode


def _trim_upper(value: object) -> object:
    return value.strip().upper() if isinstance(value, str) else value


def _trim_lower(value: object) -> object:
    return value.strip().lower().rstrip(".") if isinstance(value, str) else value


CountryCode = Annotated[
    str,
    BeforeValidator(_trim_upper),
    StringConstraints(pattern=r"^[A-Z]{2}$"),
]

EmailDomain = Annotated[
    str,
    BeforeValidator(_trim_lower),
    StringConstraints(max_length=253, pattern=r"^[a-z0-9-]+(\.[a-z0-9-]+)+$"),
]


def email_domain_allowed(email: str, domains: list[str]) -> bool:
    """True if the email's domain is one of the domains or a subdomain of one."""
    email_domain = email.rsplit("@", 1)[-1].lower()
    return any(email_domain == d or email_domain.endswith("." + d) for d in domains)


class ProvisionRequest(RequestModel):
    """What the platform owner gives to create a university (FR-015)."""

    name: Annotated[ShortText, StringConstraints(min_length=2)]
    code: UniversityCode
    country: CountryCode = Field(description="ISO 3166-1 alpha-2, e.g. PK")
    domains: list[EmailDomain] = Field(min_length=1, max_length=20)
    admin_email: EmailAddress
    admin_full_name: PersonName

    @field_validator("domains")
    @classmethod
    def _unique_domains(cls, domains: list[str]) -> list[str]:
        # Keep the order (the first is the primary domain), drop repeats.
        return list(dict.fromkeys(domains))

    @model_validator(mode="after")
    def _admin_uses_allowed_domain(self) -> "ProvisionRequest":
        if not email_domain_allowed(self.admin_email, self.domains):
            raise ValueError("admin_email must use one of the university's allowed domains")
        return self


@dataclass(frozen=True)
class ProvisionedUniversity:
    university_id: uuid.UUID
    code: str
    name: str
    admin_user_id: uuid.UUID
    admin_email: str
    # Shown once to the platform owner, never stored or logged (FR-037).
    temporary_password: str


class ProvisioningError(Exception):
    """A provisioning request that cannot be completed, with a safe message."""

    def __init__(self, code: str, message: str, field: str | None = None) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.field = field


def duplicate(field: str) -> ProvisioningError:
    messages = {
        "name": "A university with this name already exists.",
        "code": "A university with this code already exists.",
        "domains": "One of these email domains already belongs to another university.",
        "admin_email": "An account with this email address already exists.",
    }
    return ProvisioningError("duplicate", messages[field], field)
