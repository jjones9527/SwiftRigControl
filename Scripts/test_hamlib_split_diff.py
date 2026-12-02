#!/usr/bin/env python3
"""Offline checks for the split fixture's state and missing-query behavior."""
import importlib.util
from pathlib import Path
import sys
import subprocess
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("split_diff", Path(__file__).with_name("hamlib-split-diff.py"))
split_diff = importlib.util.module_from_spec(spec)
spec.loader.exec_module(split_diff)


class SplitFixtureTests(unittest.TestCase):
    def setUp(self):
        self.radio = split_diff.SplitRadio(b"024", "ft_tb", receive=1)
        self.radio.start()
        self.addCleanup(self.radio.stop)

    def test_receive_selection_clears_split_then_ft_enables_it(self):
        self.radio.reply(b"FR0;")
        self.assertEqual(self.radio.reply(b"TB;"), b"TB0;")
        self.radio.reply(b"FT1;")
        self.assertEqual(self.radio.reply(b"TB;"), b"TB1;")
        self.assertEqual(self.radio.reply(b"FT;"), b"FT1;")

    def test_sp_toggles_without_selecting_receive(self):
        self.radio.reply(b"SP1;")
        self.assertEqual(self.radio.reply(b"FR;"), b"FR1;")
        self.assertEqual(self.radio.reply(b"FT;"), b"FT0;")
        self.radio.reply(b"SP0;")
        self.assertEqual(self.radio.reply(b"FT;"), b"FT1;")

    def test_identity_and_unknown_queries_are_not_generic_acks(self):
        self.assertEqual(self.radio.reply(b"ID;"), b"ID024;")
        self.assertEqual(self.radio.reply(b"ZZ;"), b"")

    def test_if_fields_keep_exact_positions(self):
        self.radio.reply(b"SP1;")
        reply = self.radio.reply(b"IF;")
        self.assertEqual(len(reply), 38)
        self.assertEqual((reply[28:29], reply[30:31], reply[32:33]), (b"0", b"1", b"1"))

    def test_ts990_tb_route_is_independent_of_cb(self):
        self.radio.style = "tb"
        self.radio.reply(b"CB1;")
        self.radio.reply(b"TB0;")
        self.assertEqual(self.radio.reply(b"FT;"), b"FT0;")
        self.radio.reply(b"TB1;")
        self.assertEqual(self.radio.reply(b"FT;"), b"FT1;")


class ReferenceResultTests(unittest.TestCase):
    def test_nonzero_exit_is_not_silently_successful(self):
        with patch.object(split_diff.subprocess, "run", return_value=SimpleNamespace(
                returncode=2, stdout="", stderr="")) as process:
            result = split_diff.run_reference(2039, "unused", "s")
        self.assertIn("exit=2", result["error"])
        self.assertIn("--set-conf=retry=1,timeout=400,cache_timeout=0", process.call_args.args[0])

    def test_timeout_is_an_error(self):
        with patch.object(split_diff.subprocess, "run", side_effect=subprocess.TimeoutExpired("rigctl", 30)):
            result = split_diff.run_reference(2039, "unused", "s")
        self.assertIsNotNone(result["error"])

    def test_empty_reference_trace_is_never_a_match(self):
        empty = {"exchanges": [], "values": [], "error": None}
        self.assertEqual(split_diff.compare_results("S 1 VFOB", empty, empty)["status"], "INCOMPLETE-TRACE")


if __name__ == "__main__":
    unittest.main()
