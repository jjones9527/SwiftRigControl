#!/usr/bin/env python3
"""Measure two fixed-selector Yaesu antenna profiles against pinned Hamlib.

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
    "Yaesu FT-950": (1028, b"0310"),
    "Yaesu FTDX-1200": (1034, b"0583"),
}


class AntennaRadio(split.matrix.AckRadio):
    def __init__(self, identity, antenna):
        super().__init__("text")
        self.identity = identity
        self.antenna = antenna

    def reply(self, frame):
        if frame == b"AN0;":
            return b"AN0" + str(self.antenna).encode() + b"0;"
        if frame in (b"AN01;", b"AN02;"):
            self.antenna = int(frame[3:4])
            return b""
        queries = {b"ID;": b"ID" + self.identity + b";",
                   b"AI;": b"AI0;", b"PS;": b"PS1;", b"VS;": b"VS0;", b"FT;": b"FT0;", b"MD0;": b"MD02;",
                   b"FA;": b"FA014074000;", b"FB;": b"FB014074000;",
                   b"EX027;": b"EX0271;"}
        return queries.get(frame, b"")


def run_case(name, command, initial):
    model, identity = MODELS[name]
    reference = AntennaRadio(identity, initial)
    reference.start()
    try:
        hamlib = split.run_reference(model, reference.port, command.removeprefix("\\"))
    finally:
        reference.stop()
    radio = AntennaRadio(identity, initial)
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
    report.update(radio=name, model=model, initial_antenna=initial)
    print(f"{name}: AN={initial} {command}: {report['status']}", flush=True)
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
        cases = [("\\get_ant 0", 1), ("\\get_ant 0", 2), ("\\set_ant 1 0", 2), ("\\set_ant 2 0", 1)]
        results += [run_case(name, command, initial) for command, initial in cases]
    Path(args.json).write_text(json.dumps({"reference": head, "version": version,
        "fixture": "Explicit Yaesu AN0n0 and startup replies; cache_timeout=0; pause=1s; no RF/hardware validation",
        "results": results}, indent=2) + "\n")


if __name__ == "__main__":
    main()
