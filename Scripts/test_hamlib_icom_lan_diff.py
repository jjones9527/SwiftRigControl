#!/usr/bin/env python3
"""Offline regressions for the Icom LAN differential's packet classification and masking."""
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True

spec = importlib.util.spec_from_file_location("lan", Path(__file__).with_name("hamlib-icom-lan-diff.py"))
lan = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lan)


def packet(length, kind=0, sequence=0, sent=0, received=0, fill=0):
    body = bytearray([fill]) * length
    body[0:4] = length.to_bytes(4, "little")
    body[4:6] = kind.to_bytes(2, "little")
    body[6:8] = sequence.to_bytes(2, "little")
    body[8:12] = sent.to_bytes(4, "big")
    body[12:16] = received.to_bytes(4, "big")
    return bytes(body)


class ClassificationTests(unittest.TestCase):
    def test_bare_control_opcodes(self):
        for kind, name in ((0, "idle"), (3, "probe"), (4, "present"), (5, "disconnect"), (6, "ready")):
            self.assertEqual(lan.classify(packet(0x10, kind), "control"), name)

    def test_timing_noise_is_named_so_it_can_be_ignored(self):
        self.assertEqual(lan.classify(packet(0x15, 7), "civ"), "ping")
        self.assertEqual(lan.classify(packet(0x10, 1), "civ"), "retransmit")
        self.assertLessEqual({"idle", "ping", "retransmit"}, lan.NOISE)

    def test_handshake_packets_by_length(self):
        self.assertEqual(lan.classify(packet(0x80), "control"), "login")
        self.assertEqual(lan.classify(packet(0x90), "control"), "connection-info")
        self.assertEqual(lan.classify(packet(0x16), "civ"), "open-close")


class MaskingTests(unittest.TestCase):
    def test_header_sequence_and_ids_are_masked(self):
        a = packet(0x40, sequence=1, sent=11, received=22)
        b = packet(0x40, sequence=9, sent=33, received=44)
        self.assertEqual(lan.masked(a, "token"), lan.masked(b, "token"))

    def test_only_the_named_fields_are_masked(self):
        base = bytearray(packet(0x80))
        other = bytearray(base)
        other[0x60:0x70] = b"SwiftRigControl\x00"       # client name: masked
        self.assertEqual(lan.masked(bytes(base), "login"), lan.masked(bytes(other), "login"))
        other = bytearray(base)
        other[0x20] ^= 0xff                                # anything else: a difference
        self.assertNotEqual(lan.masked(bytes(base), "login"), lan.masked(bytes(other), "login"))

    def test_a_close_packets_send_sequence_is_compared(self):
        a, b = bytearray(packet(0x16)), bytearray(packet(0x16))
        b[0x14] = 6
        self.assertNotEqual(lan.masked(bytes(a), "open-close"), lan.masked(bytes(b), "open-close"))


if __name__ == "__main__":
    unittest.main()
