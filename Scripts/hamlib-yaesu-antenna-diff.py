#!/usr/bin/env python3
"""Measure mapped fixed-selector Yaesu antenna profiles against pinned Hamlib.

Uses the split harness's explicit startup fixture, reference failure guards,
and cache controls. This compares software frames/values, not RF hardware.
"""
import argparse
import importlib.util
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("split_fixture", HERE / "hamlib-split-diff.py")
split = importlib.util.module_from_spec(spec)
spec.loader.exec_module(split)
MODELS = {
    "Yaesu FTDX-5000": (1032, b"0362"),
    "Yaesu FTDX-9000": (1030, b"0101"),
    "Yaesu FTDX-101D": (1040, b"0681"),
    "Yaesu FTDX-101MP": (1044, b"0682"),
    "Yaesu FT-2000": (1029, b"0251"),
    "Yaesu FTDX-3000": (1037, b"0462"),
    "Yaesu FT-950": (1028, b"0310"),
    "Yaesu FTDX-1200": (1034, b"0583"),
}


class AntennaRadio(split.matrix.AckRadio):
    def __init__(self, identity, antenna, menu=0, rx_only=False, target=0):
        super().__init__("text")
        self.identity = identity
        self.antenna = antenna
        self.menu = menu
        self.rx_only = rx_only
        self.target = target

    def reply(self, frame):
        if frame == b"AN0;" or (frame == b"AN1;" and self.identity in (b"0362", b"0101", b"0681", b"0682")):
            flag = int(self.rx_only) if self.identity in (b"0251", b"0362", b"0101") else 0
            return b"AN" + frame[2:3] + f"{self.antenna}{flag};".encode()
        if frame == b"VS;":
            return f"VS{self.target};".encode()
        if frame == b"EX030103;" and self.identity in (b"0681", b"0682"):
            return f"EX030103{self.menu};".encode()
        if frame == b"EX032;" and self.identity == b"0462":
            return b"EX032" + str(self.menu).encode() + b";"
        choices = (b"AN01;", b"AN02;", b"AN03;") if self.identity == b"0462" else (b"AN01;", b"AN02;")
        targeted = self.identity in (b"0362", b"0101", b"0681", b"0682")
        count = 4 if self.identity in (b"0362", b"0101") else 3
        if targeted and len(frame) == 5 and frame[:2] == b"AN" and frame[2:3] in (b"0", b"1") and frame[3:4] in [str(i).encode() for i in range(1, count + 1)]:
            self.antenna = int(frame[3:4])
            return b""
        if frame in choices:
            self.antenna = int(frame[3:4])
            return b""
        queries = {b"ID;": b"ID" + self.identity + b";",
                   b"AI;": b"AI0;", b"PS;": b"PS1;", b"VS;": b"VS0;", b"FT;": b"FT0;", b"MD0;": b"MD02;",
                   b"FA;": b"FA014074000;", b"FB;": b"FB014074000;",
                   b"EX027;": b"EX0271;", b"EX029;": b"EX0291;"}
        return queries.get(frame, b"")


def run_case(name, command, initial, menu=0, rx_only=False, target=0):
    model, identity = MODELS[name]
    reference = AntennaRadio(identity, initial, menu, rx_only, target)
    reference.start()
    try:
        hamlib = split.run_reference(model, reference.port, command.removeprefix("\\"),
                                     vfo_mode=any(token in ("Main", "Sub") for token in command.split()))
    finally:
        reference.stop()
    radio = AntennaRadio(identity, initial, menu, rx_only, target)
    radio.start()
    try:
        client = split.audit.SwiftClient(name, radio.port, radio)
        try:
            ours = client.run(command, command)
        finally:
            client.stop()
    finally:
        radio.stop()
    report = split.compare_results(command, hamlib, ours)
    report.update(radio=name, model=model, initial_antenna=initial, initial_menu=menu, initial_rx_only=rx_only, initial_receiver=target)
    print(f"{name}: AN={initial} menu={menu} rx_only={rx_only} {command}: {report['status']}", flush=True)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--radio", action="append", choices=MODELS)
    parser.add_argument("--json", required=True)
    args = parser.parse_args()
    head = subprocess.run(["git", "-C", split.audit.BUILD, "rev-parse", "HEAD"],
                          capture_output=True, text=True, check=True).stdout.strip()
    version = subprocess.run([split.audit.RIGCTL, "--version"], capture_output=True,
                             text=True, check=True).stdout.strip()
    if head != split.PIN or split.PIN[:7] not in version:
        parser.error("Reference source/build is not the pinned Hamlib revision")
    results = []
    for name in args.radio or MODELS:
        if name in ("Yaesu FTDX-5000", "Yaesu FTDX-9000", "Yaesu FTDX-101D", "Yaesu FTDX-101MP"):
            rx_flag = name in ("Yaesu FTDX-5000", "Yaesu FTDX-9000")
            for command, target, initial, rx_only in [
                ("\\get_ant Main 0", 0, 1, False),
                ("\\get_ant Sub 0", 1, 2, rx_flag),
                ("\\set_ant Main 2 0", 0, 1, False),
                ("\\set_ant Sub 3 0", 1, 1, False),
                ("\\get_ant 0", 1, 2, False),
            ]:
                results.append(run_case(name, command, initial, rx_only=rx_only, target=target))
            continue
        if name == "Yaesu FT-2000":
            cases = [("\\get_ant 0", antenna, 0, flag) for antenna in (1, 2) for flag in (False, True)]
            cases += [(f"\\set_ant {antenna} 0", 3 - antenna, 0, False) for antenna in (1, 2)]
        elif name == "Yaesu FTDX-3000":
            cases = [("\\get_ant 0", antenna, menu, False) for antenna in (1, 2, 3) for menu in (0, 1, 2)]
            cases += [(f"\\set_ant {antenna} 0", 1, 0, False) for antenna in (1, 2, 3)]
        else:
            cases = [("\\get_ant 0", 1, 0, False), ("\\get_ant 0", 2, 0, False),
                     ("\\set_ant 1 0", 2, 0, False), ("\\set_ant 2 0", 1, 0, False)]
        results += [run_case(name, command, initial, menu, flag) for command, initial, menu, flag in cases]
    Path(args.json).write_text(json.dumps({"reference": head, "version": version,
        "fixture": "Explicit Yaesu AN0 replies, FT-2000 RX flag, conditional EX032 and startup replies; cache_timeout=0; pause=1s; no RF/hardware validation",
        "results": results}, indent=2) + "\n")


if __name__ == "__main__":
    main()
