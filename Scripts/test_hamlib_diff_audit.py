#!/usr/bin/env python3
"""Offline checks for how hamlib-diff-audit.py reads rigctl's output."""
import importlib.util
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("diff_audit", Path(__file__).with_name("hamlib-diff-audit.py"))
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)


def rigctl(stdout):
    return lambda args, **_: subprocess.CompletedProcess(args, 1, stdout, "")


class RigctlOutputTests(unittest.TestCase):
    def test_a_value_is_a_value(self):
        with patch.object(audit.subprocess, "run", rigctl("14074000\n")):
            result = audit.run_hamlib(3073, "/dev/null", "f")
        self.assertEqual((result["values"], result["error"]), (["14074000"], None))

    def test_inline_error_text(self):
        with patch.object(audit.subprocess, "run", rigctl("set_func: error = Feature not available\n")):
            result = audit.run_hamlib(3073, "/dev/null", "U NR 1")
        self.assertEqual(result["values"], [])
        self.assertEqual(result["error"], "set_func: error = Feature not available")

    def test_bare_error_line_with_trace_after_it(self):
        # rigctl puts recent debug lines between "error =" and the text; these
        # were read as values before 2026-12-07.
        out = "error =\n***3:frame.c(237):icom_one_transaction entered\nCommunication timed out\n"
        with patch.object(audit.subprocess, "run", rigctl(out)):
            result = audit.run_hamlib(3073, "/dev/null", "U NR 1")
        self.assertEqual(result["values"], [])
        self.assertEqual(result["error"], "Communication timed out")

class RowDocumentTests(unittest.TestCase):
    def test_one_row_per_command_with_repeat_cases(self):
        report = {"radio": "Icom IC-7300", "hamlib_model": 3073, "simulator": "simic7300",
                  "open_ours": [], "results": [
                      {"command": "f", "status": "MATCH"},
                      {"command": "V VFOB", "status": "DIFF"},
                      {"command": "f", "status": "VALUE-DIFF"}]}
        doc = audit.row_document([report], "ba5c3640c", "rigctl Hamlib 5.0.0~git")
        self.assertEqual(doc["reference"], "ba5c3640c")
        rows = doc["results"]
        self.assertEqual([r["command"] for r in rows], ["f", "V VFOB", "f"])
        self.assertEqual([r.get("case") for r in rows], [None, None, "2"])
        self.assertEqual({r["radio"] for r in rows}, {"Icom IC-7300"})
        self.assertEqual(rows[2]["status"], "VALUE-DIFF")


if __name__ == "__main__":
    unittest.main()
