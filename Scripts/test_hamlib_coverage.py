#!/usr/bin/env python3
"""Offline regressions for direction-aware parity reporting."""
import importlib.util
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True

spec = importlib.util.spec_from_file_location("coverage", Path(__file__).with_name("hamlib-coverage.py"))
coverage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(coverage)

CAPS = """Model name: IC-7100
Mfg name: Icom
Hamlib version: pinned
Backend version: test
Can set Frequency: Y
Can get Frequency: Y
Can get Channel: E
Can get PTT: N
Set level: AF(0.0..1.0/0.1)
Get level: AF(0.0..1.0/0.1) SWR(0.0..5.0/0.1)
Set functions: NB
Get functions: NB LOCK
Set parameters: BEEP(0..1/1)
Get parameters: BEEP(0..1/1)
"""


class NetworkTwinTests(unittest.TestCase):
    def test_the_six_icom_network_models_map_to_catalog_radios(self):
        self.assertEqual(sorted(coverage.NETWORK_TWINS.values()), list(range(3095, 3101)))
        for name in coverage.NETWORK_TWINS:
            self.assertIn(name, coverage.MODEL_MAP)


class CoverageTests(unittest.TestCase):
    def caps(self):
        with patch.object(coverage.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, CAPS)):
            return coverage.hamlib_caps(3070)

    def test_directions_preserve_distinct_reads_and_writes(self):
        items = coverage.items(self.caps(), directions=True)
        self.assertIn(("core", "set_freq", coverage.CORE[0][2]), items)
        self.assertIn(("core_get", "get_freq", ["f"]), items)
        self.assertIn(("level", "AF", ["L AF 0.5"]), items)
        self.assertIn(("level_get", "AF", ["l AF"]), items)
        self.assertIn(("meter", "SWR", ["l SWR"]), items)
        self.assertEqual(sum(item == "SWR" for _, item, _ in items), 1)
        self.assertIn(("func_get", "LOCK", ["u LOCK"]), items)
        self.assertIn(("param_set", "BEEP", ["P BEEP 1"]), items)
        self.assertIn(("param_get", "BEEP", ["p BEEP"]), items)
        self.assertIn(("core_get", "get_channel", None), items)
        self.assertFalse(any(item == "get_ptt" for _, item, _ in items))

    def test_historical_mode_does_not_add_getter_categories(self):
        self.assertFalse(any(category.endswith(("_get", "_set"))
                             for category, _, _ in coverage.items(self.caps())))

    def test_dcd_plan_and_band_status_fixture(self):
        caps = self.caps()
        caps["can"]["Can get DCD"] = True
        self.assertIn(("core", "get_dcd", ["\\get_dcd"]), coverage.items(caps))
        # Avoid opening a pty: reply is a pure framing helper.
        radio = object.__new__(coverage.Radio)
        radio.framing = "cr"
        self.assertEqual(radio.reply(b"BY 1\r"), b"BY 1,0\r")
        self.assertEqual(radio.reply(b"BY 0\r"), b"BY 0,0\r")
        self.assertEqual(radio.reply(b"BC 0\r"), b"BC 0\r")

    def test_success_without_wire_io_is_distinct(self):
        self.assertEqual(coverage.classify({"error": None, "exchanges": []}), "local")
        self.assertEqual(coverage.classify({"error": None, "exchanges": [("TX", b"f")]}), "yes")
        self.assertEqual(coverage.classify({"error": "RPRT -5", "exchanges": [("TX", b"f")]}), "attempt")
        self.assertEqual(coverage.classify({"error": "RPRT -11", "exchanges": []}), "no")
        self.assertEqual(coverage.classify({"error": "RPRT -5", "exchanges": []}), "no")

    def test_invalid_caps_cannot_become_zero_item_success(self):
        with patch.object(coverage.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "")):
            with self.assertRaises(RuntimeError):
                coverage.hamlib_caps(999999)

    def test_inventory_retains_tcp_exclusions_and_proxy_notes(self):
        with patch.object(coverage, "hamlib_caps", return_value=self.caps()), \
             patch.object(coverage.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "pinned")):
            report = coverage.inventory([
                ("FlexRadio SmartSDR Slice H", "FlexSmartSDRProtocol"),
                ("Icom ID-52", "IcomCIVProtocol"),
                ("Ten-Tec Orion II (TT-599)", "TenTecOrionProtocol")])
        self.assertEqual(report["radios"][0]["model"], 23012)
        self.assertEqual(report["radios"][0]["probe_status"], "tcp-diff-harness")
        self.assertTrue(report["radios"][1]["notes"])
        self.assertTrue(report["radios"][2]["notes"])
        self.assertTrue(report["radios"][0]["operations"])

    def test_markdown_keeps_direction_columns(self):
        report = coverage.markdown([{"radio": "Example", "protocol": "Example", "items": [
            ("core_get", "get_freq", "local", ""), ("param_get", "BEEP", "bridge", "")]}])
        self.assertIn("core_get", report)
        self.assertIn("param_get", report)
        self.assertIn("50%", report)


if __name__ == "__main__":
    unittest.main()
