"""Run with: python -m unittest discover -s scripts"""

import subprocess
import tempfile
import unittest
from pathlib import Path

from check_migrations import FOLDER, check, check_names

FIRST = "20260101000000_first.sql"
SECOND = "20260201000000_second.sql"


class NamesTest(unittest.TestCase):
    def test_good_names(self):
        self.assertEqual(check_names([FIRST, SECOND]), [])

    def test_bad_names(self):
        for name in ("first.sql", "001_first.sql", "20261399000000_x.sql", "20260101000000_A.sql"):
            with self.subTest(name):
                self.assertEqual(len(check_names([name])), 1)

    def test_duplicate_version(self):
        self.assertEqual(len(check_names([FIRST, "20260101000000_other.sql"])), 1)


class HistoryTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.folder = self.root / FOLDER
        self.folder.mkdir(parents=True)
        self.git("init", "-q", "-b", "main")
        self.add(SECOND)
        self.commit()
        self.git("switch", "-q", "-c", "work")

    def git(self, *args):
        identity = ["-c", "user.name=Test", "-c", "user.email=test@example.com"]
        subprocess.run(["git", *identity, *args], cwd=self.root, check=True, capture_output=True)

    def add(self, name, text="select 1;\n"):
        (self.folder / name).write_text(text, encoding="utf-8")

    def commit(self):
        self.git("add", ".")
        self.git("commit", "-q", "-m", "change")

    def test_new_later_migration_is_allowed(self):
        self.add("20260301000000_third.sql")
        self.commit()
        self.assertEqual(check(self.root, "main"), [])

    def test_new_earlier_migration_is_refused(self):
        self.add(FIRST)
        self.commit()
        self.assertEqual(len(check(self.root, "main")), 1)

    def test_edited_migration_is_refused(self):
        self.add(SECOND, "select 2;\n")
        self.commit()
        self.assertEqual(len(check(self.root, "main")), 1)

    def test_renamed_migration_is_refused(self):
        (self.folder / SECOND).rename(self.folder / "20260301000000_second.sql")
        self.commit()
        self.assertEqual(len(check(self.root, "main")), 1)


if __name__ == "__main__":
    unittest.main()
