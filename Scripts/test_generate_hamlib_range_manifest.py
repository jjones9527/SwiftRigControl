#!/usr/bin/env python3
"""Offline checks for generate-hamlib-range-manifest.py (no Hamlib build needed)."""
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "range_manifest", Path(__file__).with_name("generate-hamlib-range-manifest.py"))
gen = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gen)

# `rigctl -m 2033 -u` at ba5c3640c, the blocks the generator reads.
THD72 = """Model name:\tTH-D72A
TX ranges #1 for TBD:
RX ranges #1 for TBD:
TX ranges #2 for TBD:
\t144000000 Hz - 148000000 Hz
\t\tVFO list: VFOA VFOB
\t\tMode list:  FM FMN
\t\tAntenna list: ANT_NONE
\t\tLow power: 0.05 W, High power: 5 W
\t430000000 Hz - 440000000 Hz
\t\tVFO list: VFOA VFOB
\t\tMode list:  FM FMN
\t\tAntenna list: ANT_NONE
\t\tLow power: 0.05 W, High power: 5 W
RX ranges #2 for TBD:
\t118000000 Hz - 174000000 Hz
\t\tVFO list: VFOA VFOB
\t\tMode list: AM FM FMN
\t\tAntenna list: ANT_NONE
\t320000000 Hz - 524000000 Hz
\t\tVFO list: VFOA VFOB
\t\tMode list: AM FM FMN
\t\tAntenna list: ANT_NONE
TX ranges #3 for TBD:
RX ranges #3 for TBD:
TX ranges #1 status for TBD:\tOK (0)
RX ranges #1 status for TBD:\tOK (0)
TX ranges #2 status for TBD:\tOK (0)
RX ranges #2 status for TBD:\tOK (0)
Tuning steps:
\t5.0000 kHz:   \tAM FM FMN
\t8.3300 kHz:   \tAM FM FMN
Tuning steps status:\tOK (0)
Filters:
"""

# A range_list1 radio with MEM in the VFO mask and two antennas (thf7.c shape).
THF7 = """TX ranges #1 for TBD:
\t144000000 Hz - 146000000 Hz
\t\tVFO list: VFOA MEM
\t\tMode list:  FM
\t\tAntenna list: ANT1
\t\tLow power: 0.05 W, High power: 5 W
RX ranges #1 for TBD:
\t100000 Hz - 470000000 Hz
\t\tVFO list: VFOB MEM
\t\tMode list: AM CW USB LSB FM WFM
\t\tAntenna list: ANT1 ANT2
TX ranges #2 for TBD:
\t1 Hz - 2 Hz
\t\tVFO list: VFOA
\t\tMode list:  FM
\t\tAntenna list: ANT1
\t\tLow power: 1 W, High power: 2 W
RX ranges #2 for TBD:
TX ranges #1 status for TBD:\tOK (0)
RX ranges #1 status for TBD:\tOK (0)
Tuning steps:
\t100.0000 kHz:   \tAM CW USB LSB FM WFM
\tANY:   \tFM
Tuning steps status:\tOK (0)
"""


class ParseCaps(unittest.TestCase):
    def test_empty_list1_falls_back_to_list2_as_declared(self):
        caps = gen.parse_caps(THD72)
        self.assertEqual(caps["list"], 2)
        self.assertEqual([(r["start"], r["modes"], r["low"], r["high"]) for r in caps["rx"]],
                         [(118000000, 0x200021, -1, -1), (320000000, 0x200021, -1, -1)])
        self.assertEqual([(r["start"], r["modes"], r["low"], r["high"], r["vfo"], r["ant"]) for r in caps["tx"]],
                         [(144000000, 0x200020, 50, 5000, 0x3, 0x0), (430000000, 0x200020, 50, 5000, 0x3, 0x0)])
        self.assertEqual(caps["steps"], [{"modes": 0x200021, "hz": 5000}, {"modes": 0x200021, "hz": 8330}])

    def test_list1_wins_and_masks_include_mem_and_antennas(self):
        caps = gen.parse_caps(THF7)
        self.assertEqual(caps["list"], 1)
        self.assertEqual(caps["tx"][0]["vfo"], 0x10000001)
        self.assertEqual(caps["rx"][0]["vfo"], 0x10000002)
        self.assertEqual(caps["rx"][0]["ant"], 0x3)
        self.assertEqual(caps["rx"][0]["modes"], 0x6f)
        self.assertEqual(caps["steps"][-1], {"modes": 0x20, "hz": 0})

    def test_unknown_names_and_bad_status_are_refused(self):
        with self.assertRaises(gen.CapsError):
            gen.parse_caps(THF7.replace("VFOB MEM", "VFOZ"))
        with self.assertRaises(gen.CapsError):
            gen.parse_caps(THF7.replace("Mode list:  FM\n", "Mode list:  XYZ\n", 1))
        with self.assertRaises(gen.CapsError):
            gen.parse_caps(THF7.replace("RX ranges #1 status for TBD:\tOK (0)",
                                        "RX ranges #1 status for TBD:\tBad (-3)"))

    def test_power_units(self):
        self.assertEqual(gen.power_mw("0.05", "W"), 50)
        self.assertEqual(gen.power_mw("-1000", "uW"), -1)
        self.assertEqual(gen.power_mw("100", "W"), 100000)
        with self.assertRaises(gen.CapsError):
            gen.power_mw("0.0005", "W")


class Render(unittest.TestCase):
    def test_entry_layout(self):
        text = gen.render([("Kenwood TH-D72A", 2033, gen.parse_caps(THD72))], "rigctl Hamlib test SHA=abc")
        self.assertIn("// rigctl Hamlib test SHA=abc\n", text)
        self.assertIn('        // Hamlib model 2033 (range_list2)\n        "Kenwood TH-D72A": Entry(\n            rangeList: 2,\n            capsRX: [\n', text)
        self.assertIn("                Range(start: 144000000, end: 148000000, modes: 0x200020, "
                      "lowPower: 50, highPower: 5000, vfo: 0x3, ant: 0x0),\n", text)
        self.assertIn("steps: [Step(modes: 0x200021, hz: 5000), Step(modes: 0x200021, hz: 8330)]),", text)
        self.assertTrue(text.endswith("    ]\n}\n"))

    def test_radio_list_is_explicit_and_sorted(self):
        names = [name for name, _ in gen.RADIOS]
        self.assertEqual(names, sorted(names))
        self.assertEqual(len(names), 8)


if __name__ == "__main__":
    unittest.main()
