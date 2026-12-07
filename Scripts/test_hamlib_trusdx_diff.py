#!/usr/bin/env python3
"""Offline checks for the (tr)uSDX differential's frame handling and verdicts."""
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("trusdx_diff", Path(__file__).with_name("hamlib-trusdx-diff.py"))
trusdx = importlib.util.module_from_spec(spec)
spec.loader.exec_module(trusdx)


class TruSDXDiffTests(unittest.TestCase):
    def test_chunks_split_into_frames(self):
        self.assertEqual(trusdx.frames(["FA;MD", "1;"]), ["FA;", "MD1;"])

    def test_start_up_chatter_is_removed_only_when_it_leads(self):
        self.assertEqual(trusdx.without_prefix(["ID;", "FA;", "MD;"], ["ID;", "FA;"]), ["MD;"])
        self.assertEqual(trusdx.without_prefix(["MD;"], ["ID;"]), ["MD;"])

    def test_fake_radio_keeps_what_was_set(self):
        radio = trusdx.FakeTruSDX()
        try:
            self.assertEqual(radio.reply(b"ID;"), b"ID020;")
            radio.reply(b"MD1;")
            self.assertEqual(radio.reply(b"MD;"), b"MD1;")
        finally:
            radio.running = False

    def test_verdicts(self):
        self.assertEqual(trusdx.classify("m", ["MD;"], None, ["MD;"], None), "MATCH")
        self.assertEqual(trusdx.classify("M X 0", ["MD;"], "e", [], "e"), "BOTH-REFUSE")
        self.assertEqual(trusdx.classify("M X 0", ["MD9;"], "e", [], "e"), "DIFF")
        self.assertEqual(trusdx.classify("T 1", ["TX;"], None, [], "e"), "DIFF")


if __name__ == "__main__":
    unittest.main()
