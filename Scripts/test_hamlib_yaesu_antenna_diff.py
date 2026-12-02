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

    def test_ftdx3000_three_choices_preserve_menu_without_set_echo(self):
        radio = antenna_diff.AntennaRadio(b"0462", 1, 2)
        radio.start()
        self.addCleanup(radio.stop)
        for choice in (1, 2, 3):
            self.assertEqual(radio.reply(f"AN0{choice};".encode()), b"")
            self.assertEqual(radio.reply(b"AN0;"), f"AN0{choice}0;".encode())
            self.assertEqual(radio.reply(b"EX032;"), b"EX0322;")
        self.assertEqual(radio.reply(b"ID;"), b"ID0462;")

    def test_third_choice_is_not_inherited_by_two_antenna_fixture(self):
        self.assertEqual(self.radio.reply(b"AN03;"), b"")
        self.assertEqual(self.radio.reply(b"AN0;"), b"AN010;")
        self.assertEqual(self.radio.reply(b"EX032;"), b"")

    def test_ft2000_reply_has_independent_rx_flag(self):
        radio = antenna_diff.AntennaRadio(b"0251", 2, rx_only=True)
        radio.start()
        self.addCleanup(radio.stop)
        self.assertEqual(radio.reply(b"ID;"), b"ID0251;")
        self.assertEqual(radio.reply(b"AN0;"), b"AN021;")
        self.assertEqual(radio.reply(b"EX029;"), b"EX0291;")
        radio.rx_only = False
        self.assertEqual(radio.reply(b"AN0;"), b"AN020;")
        # No assumed RX-on setter transition; differential setters use RX off.
        self.assertEqual(radio.reply(b"AN01;"), b"")
        self.assertEqual(radio.reply(b"AN0;"), b"AN010;")


if __name__ == "__main__":
    unittest.main()
