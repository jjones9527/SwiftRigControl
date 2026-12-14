import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location(
    "release_notes", pathlib.Path(__file__).with_name("release-notes.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

CHANGELOG = """## [Unreleased]

## [1.5.0] - 2026-12-10

- new

## [1.4.1] - 2026-11-07

- old
"""


class ReleaseNotesTests(unittest.TestCase):
    def test_returns_only_the_tagged_section(self):
        self.assertEqual(module.release_notes(CHANGELOG, "v1.5.0"), "- new\n")

    def test_last_section_runs_to_end_of_file(self):
        self.assertEqual(module.release_notes(CHANGELOG, "v1.4.1"), "- old\n")

    def test_missing_version_fails(self):
        with self.assertRaises(ValueError):
            module.release_notes(CHANGELOG, "v1.6.0")


if __name__ == "__main__":
    unittest.main()
