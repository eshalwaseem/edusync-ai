import pytest

from app.auth.password_rules import RULE, SYMBOLS, password_problem


@pytest.mark.parametrize(
    "password", ["Passw0rd!", "My-Own-Password-2027", "a1B@aaaa", "Temp-Pass-9x!Q"]
)
def test_accepted(password):
    assert password_problem(password) is None


@pytest.mark.parametrize(
    ("password", "missing"),
    [
        ("Pa1!", "8 characters"),
        ("password1!", "uppercase"),
        ("PASSWORD1!", "lowercase"),
        ("Password!!", "number"),
        ("Password11", "special character"),
        ("Pässwörd1", "special character (ä is not one)"),
        ("Password1 ", "special character (a space is not one)"),
    ],
)
def test_refused(password, missing):
    assert password_problem(password) == RULE, missing


def test_the_rule_names_every_requirement():
    for word in ("8 characters", "uppercase", "lowercase", "number", "special character"):
        assert word in RULE


def test_generated_temporary_passwords_follow_the_rule():
    from app.provisioning.service import generate_temporary_password

    for _ in range(200):
        assert password_problem(generate_temporary_password()) is None


def test_symbols_match_supabase():
    assert set("!@#$%^&*()_+-=[]{};'\\:\"|<>?,./`~") == SYMBOLS
