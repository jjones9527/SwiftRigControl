#!/usr/bin/env python3
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("antenna_diff", Path(__file__).with_name("hamlib-yaesu-antenna-diff.py"))
antenna_diff = importlib.util.module_from_spec(spec)
spec.loader.exec_module(antenna_diff)


class AntennaFixtureTests(unittest.TestCase):
    def setUp(self):
        self.radio = antenna_diff.AntennaRadio(b"0310", 1)
        self.radio.start()
        self.addCleanup(self.radio.stop)

    def test_fixed_selector_and_trailing_zero(self):
        self.assertEqual(self.radio.reply(b"AN0;"), b"AN010;")
        self.assertEqual(self.radio.reply(b"AN02;"), b"")
        self.assertEqual(self.radio.reply(b"AN0;"), b"AN020;")
        self.radio.reply(b"AN01;")
        self.assertEqual(self.radio.reply(b"AN0;"), b"AN010;")

    def test_explicit_startup_and_unknown_query(self):
        self.assertEqual(self.radio.reply(b"ID;"), b"ID0310;")
        self.assertEqual(self.radio.reply(b"EX027;"), b"EX0271;")
        self.assertEqual(self.radio.reply(b"VS;"), b"VS0;")
        self.assertEqual(self.radio.reply(b"ZZ;"), b"")


if __name__ == "__main__":
    unittest.main()
