#!/usr/bin/env python3
"""Offline checks for the fake SmartSDR server used by hamlib-smartsdr-diff.py."""
import importlib.util
from pathlib import Path
import socket
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("smartsdr_diff", Path(__file__).with_name("hamlib-smartsdr-diff.py"))
smartsdr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(smartsdr)


class FakeServerTests(unittest.TestCase):
    def setUp(self):
        self.server = smartsdr.FakeSmartSDR(2)
        self.addCleanup(self.server.stop)
        self.sock = socket.create_connection(("127.0.0.1", self.server.port), timeout=2)
        self.addCleanup(self.sock.close)
        self.file = self.sock.makefile("rb")
        self.assertEqual(self.file.readline(), b"V1.4.0.0\n")
        self.assertTrue(self.file.readline().startswith(b"H"))

    def send(self, line, expect_status=True):
        self.sock.sendall(line.encode() + b"\n")
        lines = []
        while True:
            reply = self.file.readline().decode().strip()
            lines.append(reply)
            if reply.startswith("R"):
                return lines

    def test_subscribe_reports_slice_state(self):
        reply = self.send("C0|sub slice 2")
        self.assertIn("RF_frequency=14.074000", reply[0])
        self.assertIn("mode=USB", reply[0])
        self.assertEqual(reply[-1], "R0|0|")

    def test_tune_and_mode_update_state(self):
        self.send("C0|sub slice 2")
        self.assertIn("RF_frequency=7.074000", self.send("C1|slice tune 2 7.074000 autopan=1")[0])
        self.assertIn("mode=DIGU", self.send("C2|slice set 2 mode=DIGU")[0])

    def test_mode_outside_mode_list_is_rejected(self):
        reply = self.send("C1|slice set 2 mode=FMN")
        self.assertEqual(reply, ["R1|50000016|"])
        self.assertEqual(self.server.mode, "USB")

    def test_xmit_reports_interlock_state(self):
        self.assertIn("state=TRANSMITTING", self.send("C1|xmit 1")[0])
        self.assertIn("state=READY", self.send("C2|xmit 0")[0])

    def test_log_records_commands_by_label(self):
        self.server.label = "step"
        self.send("C5|slice set 2 tx=1")
        self.assertEqual(smartsdr.commands_for(self.server, "step", skip_open=False), ["slice set 2 tx=1"])

    def test_open_subscribe_is_skipped_for_hamlib(self):
        self.server.label = "step"
        self.send("C0|sub slice 2")
        self.send("C1|xmit 1")
        self.assertEqual(smartsdr.commands_for(self.server, "step", skip_open=True), ["xmit 1"])


if __name__ == "__main__":
    unittest.main()
