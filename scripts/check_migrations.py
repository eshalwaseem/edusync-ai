"""Checks the versioned migrations in supabase/migrations (NFR-023, DEVOPS-01).

    python scripts/check_migrations.py [--base origin/main]

- Every file is named <YYYYMMDDHHMMSS>_<what_it_does>.sql, with a unique version.
- With --base: migrations already on that branch are unchanged, and new ones have
  a later version, so they run last on every database.
"""

import argparse
import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path

FOLDER = "supabase/migrations"
NAME = re.compile(r"^(\d{14})_[a-z0-9]+(?:_[a-z0-9]+)*\.sql$")


def check_names(names: list[str]) -> list[str]:
    problems = []
    seen: dict[str, str] = {}
    for name in sorted(names):
        match = NAME.match(name)
        if not match:
            problems.append(f"{name}: must be named <YYYYMMDDHHMMSS>_<what_it_does>.sql")
            continue
        version = match.group(1)
        try:
            datetime.strptime(version, "%Y%m%d%H%M%S")
        except ValueError:
            problems.append(f"{name}: {version} is not a real date and time")
        if version in seen:
            problems.append(f"{name}: same version as {seen[version]}")
        seen[version] = name
    return problems


def check_history(names: list[str], base: list[str], changed: list[str]) -> list[str]:
    """`changed`: migrations of the base branch that were edited, renamed or deleted."""
    problems = [
        f"{name}: already on the base branch, so never change it; add a new migration"
        for name in sorted(changed)
    ]
    newest = max(base, default="")
    problems += [
        f"{name}: must have a later version than {newest}"
        for name in sorted(set(names) - set(base))
        if name[:14] <= newest[:14]
    ]
    return problems


def _git(root: Path, *args: str) -> list[str]:
    result = subprocess.run(
        ["git", *args], cwd=root, check=True, capture_output=True, text=True, encoding="utf-8"
    )
    return result.stdout.splitlines()


def check(root: Path, base: str | None) -> list[str]:
    names = [path.name for path in (root / FOLDER).iterdir()]
    if not names:
        return [f"{FOLDER} has no migrations"]
    problems = check_names(names)
    if base:
        start = _git(root, "merge-base", base, "HEAD")[0]
        on_base = _git(root, "ls-tree", "--name-only", start, f"{FOLDER}/")
        changed = _git(
            root, "diff", "--name-only", "--no-renames", "--diff-filter=a", start, "--", FOLDER
        )
        problems += check_history(
            names, [Path(p).name for p in on_base], [Path(p).name for p in changed]
        )
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description="Check the versioned migrations.")
    parser.add_argument("--base", help="branch or commit to compare with, e.g. origin/main")
    args = parser.parse_args()
    problems = check(Path(__file__).resolve().parents[1], args.base)
    for problem in problems:
        print(f"FAIL {problem}")
    if not problems:
        print("Migrations OK")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
