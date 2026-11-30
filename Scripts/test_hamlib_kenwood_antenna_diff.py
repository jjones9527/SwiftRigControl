#!/usr/bin/env python3
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("antenna_diff", Path(__file__).with_name("hamlib-kenwood-antenna-diff.py"))
antenna_diff = importlib.util.module_from_spec(spec)
spec.loader.exec_module(antenna_diff)


class AntennaFixtureTests(unittest.TestCase):
    def setUp(self):
        self.radio = antenna_diff.AntennaRadio(b"019", 0)
        self.radio.start()
        self.addCleanup(self.radio.stop)

    def test_fixed_band_zero_and_selectable_antenna_transitions(self):
        self.assertEqual(self.radio.reply(b"AN;"), b"AN0;")
        self.assertEqual(self.radio.reply(b"AN2;"), b"")
        self.assertEqual(self.radio.reply(b"AN;"), b"AN2;")
        self.radio.reply(b"AN1;")
        self.assertEqual(self.radio.reply(b"AN;"), b"AN1;")

    def test_model_identity_and_control_receiver_reply(self):
        self.assertEqual(self.radio.reply(b"ID;"), b"ID019;")
        self.assertEqual(self.radio.reply(b"DC;"), b"DC00;")
        self.assertEqual(self.radio.reply(b"ZZ;"), b"")


if __name__ == "__main__":
    unittest.main()
