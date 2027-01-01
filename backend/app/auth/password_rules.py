MIN_LENGTH = 8
SYMBOLS = frozenset("!@#$%^&*()_+-=[]{};'\\:\"|<>?,./`~")

RULE = (
    f"Use at least {MIN_LENGTH} characters with an uppercase letter, a lowercase letter, "
    "a number and a special character (e.g. ! @ # $ %)."
)


def password_problem(password: str) -> str | None:
    """RULE when the password breaks it, else None."""
    ok = (
        len(password) >= MIN_LENGTH
        and any(c.isascii() and c.isupper() for c in password)
        and any(c.isascii() and c.islower() for c in password)
        and any(c.isascii() and c.isdigit() for c in password)
        and any(c in SYMBOLS for c in password)
    )
    return None if ok else RULE
