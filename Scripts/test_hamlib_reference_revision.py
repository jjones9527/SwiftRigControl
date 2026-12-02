#!/usr/bin/env python3
"""Offline checks for the shared Hamlib reference-revision helper."""
import importlib.util
import io
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("diff_audit", Path(__file__).with_name("hamlib-diff-audit.py"))
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)

VERSION = "rigctl Hamlib 5.0.0~git 2026-11-28T04:40:08Z SHA=49d0aeb 64-bit"


def runner(version, head, head_code=0):
    def run(args, **_):
        if args[0] == "git":
            return subprocess.CompletedProcess(args, head_code, head, "")
        return subprocess.CompletedProcess(args, 0, version, "")
    return run


class ReferenceRevisionTests(unittest.TestCase):
    def test_any_upstream_revision_is_accepted_and_recorded(self):
        with patch.object(audit.subprocess, "run", runner(VERSION, "49d0aeb3d6c6\n")), \
             patch("sys.stderr", new_callable=io.StringIO) as err:
            self.assertEqual(audit.reference_revision("rigctl", "/build"), ("49d0aeb", VERSION))
        self.assertEqual(err.getvalue(), "")

    def test_stale_build_warns_without_failing(self):
        with patch.object(audit.subprocess, "run", runner(VERSION, "9199f8a00000\n")), \
             patch("sys.stderr", new_callable=io.StringIO) as err:
            self.assertEqual(audit.reference_revision("rigctl", "/build")[0], "49d0aeb")
        self.assertIn("rebuild", err.getvalue())

    def test_missing_source_checkout_is_not_an_error(self):
        with patch.object(audit.subprocess, "run", runner(VERSION, "", head_code=128)):
            self.assertEqual(audit.reference_revision("rigctl", "/build")[0], "49d0aeb")

    def test_unidentifiable_build_is_rejected(self):
        with patch.object(audit.subprocess, "run", runner("rigctl Hamlib 4.5", "")):
            with self.assertRaises(SystemExit):
                audit.reference_revision("rigctl", "/build")


if __name__ == "__main__":
    unittest.main()
