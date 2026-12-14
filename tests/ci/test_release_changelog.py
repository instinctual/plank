"""Published history stays complete while ordinary builds can advance ahead."""
from pathlib import Path
import runpy
import unittest

ROOT = Path(__file__).resolve().parents[2]
CHECK = runpy.run_path(str(ROOT / "scripts/test/check-release-changelog.py"))
validate = CHECK["validate"]
ENTRY = "PLANK 1.2.05     October 30, 2026\n\n  Client\n    Choose a display.\n"


class ReleaseChangelogTests(unittest.TestCase):
    def test_published_history(self):
        text = (ROOT / "CHANGELOG.txt").read_text()
        validate(text, CHECK["released_versions"]())
        self.assertIn("](CHANGELOG.txt)", (ROOT / "README.md").read_text())
        self.assertIn("/v@VERSION@/CHANGELOG.txt", (ROOT / "docs/releases/template.md").read_text())

    def test_candidate_does_not_require_release_entry_until_publication(self):
        validate(ENTRY, {"1.2.05"})
        with self.assertRaisesRegex(ValueError, "1.2.06"):
            validate(ENTRY, {"1.2.05"}, "1.2.06")
        validate(ENTRY.replace("1.2.05", "1.2.06") + ENTRY, {"1.2.05"}, "1.2.06")

    def test_preserve_spelling_and_order(self):
        with self.assertRaisesRegex(ValueError, "Missing released versions"):
            validate(ENTRY.replace("1.2.05", "1.2.5"), {"1.2.05"})
        for text in (ENTRY + ENTRY, ENTRY + ENTRY.replace("1.2.05", "1.2.06")):
            with self.assertRaisesRegex(ValueError, "newest first"):
                validate(text, set())

    def test_plain_text_with_a_summary(self):
        with self.assertRaisesRegex(ValueError, "short summary"):
            validate(ENTRY.split("    Choose")[0], set())
        for markup in ("## Client", "**Client**", "[Client](example)", "`Client`", "| Client |"):
            with self.subTest(markup=markup), self.assertRaisesRegex(ValueError, "plain text"):
                validate(ENTRY.replace("Client", markup), set())
