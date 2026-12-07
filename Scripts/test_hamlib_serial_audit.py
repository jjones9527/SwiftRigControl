#!/usr/bin/env python3
"""Offline checks for the serial framing audit's parsing and comparison."""
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("serial_audit", Path(__file__).with_name("hamlib-serial-audit.py"))
serial_audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(serial_audit)

DUMP = """Model name:\tFTDX-101D
Port type:\tRS-232
Serial speed: 4800..38400 baud, 8N2, ctrl=CTS/RTS
Write delay: 0ms, timeout 2000ms, 3 retry
Post write delay: 5ms
"""


class SerialAuditTests(unittest.TestCase):
    def test_parses_serial_line(self):
        info = serial_audit.parse_hamlib(DUMP)
        self.assertEqual((info["min_baud"], info["max_baud"], info["stop_bits"]), (4800, 38400, 2))
        self.assertTrue(info["hardware"])
        self.assertFalse(info["software"])
        self.assertEqual((info["timeout_ms"], info["retry"], info["post_write_delay_ms"]), (2000, 3, 5))

    def test_network_rig_has_no_serial_line(self):
        info = serial_audit.parse_hamlib("Port type:\tNetwork link\n")
        self.assertNotIn("min_baud", info)
        self.assertEqual(serial_audit.compare({"stopBits": 1}, info), [])

    def test_matching_definition_has_no_differences(self):
        ours = {"stopBits": 2, "parity": "none", "hardwareFlowControl": True,
                "softwareFlowControl": False, "defaultBaud": 38400}
        self.assertEqual(serial_audit.compare(ours, serial_audit.parse_hamlib(DUMP)), [])

    def test_reports_each_kind_of_difference(self):
        ours = {"stopBits": 1, "parity": "even", "hardwareFlowControl": False,
                "softwareFlowControl": True, "defaultBaud": 1200}
        diffs = serial_audit.compare(ours, serial_audit.parse_hamlib(DUMP))
        self.assertEqual(len(diffs), 5)


if __name__ == "__main__":
    unittest.main()
