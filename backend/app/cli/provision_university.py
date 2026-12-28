"""TEN-02: create a university and its first University Administrator.

Platform owner only. Needs DATABASE_URL (Supabase connection string),
SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in backend/.env or the environment.

    python -m app.cli.provision_university \\
        --name "DHA Suffa University" --code DSU --country PK \\
        --domain dsu.edu.pk --domain cs.dsu.edu.pk \\
        --admin-email admin@dsu.edu.pk --admin-name "Ayesha Khan"

Prints the administrator's temporary password once. They must change it at
first sign-in (FR-006).
"""

import argparse
import asyncio
import sys

from pydantic import ValidationError

from app.core.config import Settings
from app.db.database import Database
from app.provisioning.models import ProvisionedUniversity, ProvisioningError, ProvisionRequest
from app.provisioning.service import provision_university
from app.provisioning.store import SqlProvisioningStore
from app.provisioning.supabase_admin import AuthAdminError, SupabaseAuthAdmin

EXIT_OK = 0
EXIT_REJECTED = 1
EXIT_CONFIG = 2


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="python -m app.cli.provision_university",
        description="Create a university and its first University Administrator (TEN-02).",
    )
    parser.add_argument(
        "--name", required=True, help='University name, e.g. "DHA Suffa University"'
    )
    parser.add_argument("--code", required=True, help="Unique short code, e.g. DSU")
    parser.add_argument("--country", required=True, help="ISO country code, e.g. PK")
    parser.add_argument(
        "--domain",
        dest="domains",
        action="append",
        required=True,
        help="Allowed email domain; repeat for more. The first is the primary domain.",
    )
    parser.add_argument("--admin-email", required=True, help="First administrator's email")
    parser.add_argument("--admin-name", required=True, help="First administrator's full name")
    return parser.parse_args(argv)


def build_request(args: argparse.Namespace) -> ProvisionRequest:
    return ProvisionRequest(
        name=args.name,
        code=args.code,
        country=args.country,
        domains=args.domains,
        admin_email=args.admin_email,
        admin_full_name=args.admin_name,
    )


def missing_settings(settings: Settings) -> list[str]:
    missing = []
    if settings.async_database_url is None:
        missing.append("DATABASE_URL")
    if not settings.supabase_auth_url:
        missing.append("SUPABASE_URL")
    if settings.supabase_service_role_key is None:
        missing.append("SUPABASE_SERVICE_ROLE_KEY")
    return missing


async def run(request: ProvisionRequest, settings: Settings) -> ProvisionedUniversity:
    database = Database(settings.async_database_url, settings.database_connect_timeout_seconds)
    auth = SupabaseAuthAdmin(
        settings.supabase_auth_url, settings.supabase_service_role_key.get_secret_value()
    )
    try:
        async with database.sessionmaker() as session:
            return await provision_university(request, auth, SqlProvisioningStore(session))
    finally:
        await auth.aclose()
        await database.dispose()


def print_result(result: ProvisionedUniversity) -> None:
    print("University created.")
    print(f"  Name:               {result.name}")
    print(f"  Code:               {result.code}")
    print(f"  University id:      {result.university_id}")
    print(f"  Administrator:      {result.admin_email}")
    print(f"  Temporary password: {result.temporary_password}")
    print()
    print("Give the password to the administrator securely. It is not shown again;")
    print("they must change it at first sign-in.")


def main(argv: list[str] | None = None, settings: Settings | None = None) -> int:
    args = parse_args(argv)
    try:
        request = build_request(args)
    except ValidationError as exc:
        print("Invalid details:", file=sys.stderr)
        for error in exc.errors():
            field = ".".join(str(part) for part in error["loc"]) or "request"
            print(f"  {field}: {error['msg']}", file=sys.stderr)
        return EXIT_REJECTED

    settings = settings or Settings()
    missing = missing_settings(settings)
    if missing:
        print(f"Missing settings: {', '.join(missing)} (set them in backend/.env)", file=sys.stderr)
        return EXIT_CONFIG

    try:
        result = asyncio.run(run(request, settings))
    except ProvisioningError as exc:
        print(f"Not created: {exc.message}", file=sys.stderr)
        return EXIT_REJECTED
    except AuthAdminError as exc:
        print(f"Not created: {exc}", file=sys.stderr)
        return EXIT_CONFIG

    print_result(result)
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
