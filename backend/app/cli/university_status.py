"""TEN-03: suspend or reactivate a university.

Platform owner only. Needs DATABASE_URL (Supabase connection string) in
backend/.env or the environment.

    python -m app.cli.university_status suspend --code DSU
    python -m app.cli.university_status reactivate --code DSU
"""

import argparse
import asyncio
import sys

from pydantic import TypeAdapter, ValidationError

from app.core.config import Settings
from app.core.validation import UniversityCode
from app.db.database import Database
from app.provisioning.models import ProvisioningError
from app.provisioning.status import StatusChange, UniversityStatus, set_university_status

EXIT_OK = 0
EXIT_REJECTED = 1
EXIT_CONFIG = 2

_ACTIONS: dict[str, UniversityStatus] = {"suspend": "inactive", "reactivate": "active"}


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="python -m app.cli.university_status",
        description="Suspend or reactivate a university (TEN-03).",
    )
    parser.add_argument("action", choices=list(_ACTIONS))
    parser.add_argument("--code", required=True, help="University code, e.g. DSU")
    return parser.parse_args(argv)


async def run(code: str, status: UniversityStatus, settings: Settings) -> StatusChange:
    database = Database(settings.async_database_url, settings.database_connect_timeout_seconds)
    try:
        async with database.sessionmaker() as session:
            return await set_university_status(session, code, status)
    finally:
        await database.dispose()


def print_result(change: StatusChange) -> None:
    state = "active" if change.status == "active" else "suspended"
    if not change.changed:
        print(f"{change.name} is already {state}. Nothing changed.")
    elif state == "active":
        print(f"{change.name} is active again. Its users can sign in.")
    else:
        print(f"{change.name} is suspended. Its users are refused from their next request.")


def main(argv: list[str] | None = None, settings: Settings | None = None) -> int:
    args = parse_args(argv)
    try:
        code = TypeAdapter(UniversityCode).validate_python(args.code)
    except ValidationError:
        print("Invalid code: use 2 to 10 letters or digits, e.g. DSU", file=sys.stderr)
        return EXIT_REJECTED

    settings = settings or Settings()
    if settings.async_database_url is None:
        print("Missing setting: DATABASE_URL (set it in backend/.env)", file=sys.stderr)
        return EXIT_CONFIG

    try:
        change = asyncio.run(run(code, _ACTIONS[args.action], settings))
    except ProvisioningError as exc:
        print(f"Not changed: {exc.message}", file=sys.stderr)
        return EXIT_REJECTED

    print_result(change)
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
