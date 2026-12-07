#!/usr/bin/env python3
"""Offline checks for the parameter differential's verdicts and tables."""
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("parameter_diff", Path(__file__).with_name("hamlib-parameter-diff.py"))
parameter_diff = importlib.util.module_from_spec(spec)
spec.loader.exec_module(parameter_diff)

FRAME = ["FE FE 94 E0 1A 05 00 23 01 FD"]


class ParameterDiffTests(unittest.TestCase):
    def test_identical_frames_match(self):
        self.assertEqual(parameter_diff.classify(FRAME, list(FRAME)), "MATCH")

    def test_different_frames_differ(self):
        self.assertEqual(parameter_diff.classify(FRAME, ["FE FE 94 E0 1A 05 00 23 00 FD"]), "DIFF")

    def test_both_refusing_is_not_compared_by_text(self):
        self.assertEqual(parameter_diff.classify(["ERROR Protocol error"], ["ERROR RPRT -8"]), "BOTH-REFUSE")

    def test_one_side_refusing_differs(self):
        self.assertEqual(parameter_diff.classify(["ERROR Protocol error"], FRAME), "DIFF")
        self.assertEqual(parameter_diff.classify(FRAME, ["ERROR RPRT -8"]), "DIFF")

    def test_commands_cover_every_parameter_once_per_value(self):
        names = [name for name, _ in parameter_diff.PARAMETERS]
        self.assertEqual(len(names), len(set(names)))
        self.assertEqual(len(parameter_diff.MODELS), len({m[0] for m in parameter_diff.MODELS}))


if __name__ == "__main__":
    unittest.main()
