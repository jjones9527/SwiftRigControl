#!/usr/bin/env python3
"""Measure four short-AN Kenwood profiles against pinned Hamlib.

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
    "Kenwood TS-2000": (2014, b"019"),
    "Kenwood TS-870S": (2010, b"015"),
    "Kenwood TS-570D": (2004, b"017"),
    "Kenwood TS-570S": (2016, b"018"),
}


class AntennaRadio(split.SplitRadio):
    def __init__(self, identity, antenna):
        super().__init__(identity, "fr_ft")
        self.antenna = antenna

    def reply(self, frame):
        if frame == b"AN;":
            return b"AN" + str(self.antenna).encode() + b";"
        if frame in (b"AN1;", b"AN2;"):
            self.antenna = int(frame[2:3])
            return b""
        if frame == b"DC;" and self.identity == b"019":
            return b"DC00;"
        return super().reply(frame)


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
        if name == "Kenwood TS-2000":
            cases.append(("\\get_ant 0", 0))
        results += [run_case(name, command, initial) for command, initial in cases]
    Path(args.json).write_text(json.dumps({"reference": head, "version": version,
        "fixture": "Explicit short AN and startup replies; cache_timeout=0; pause=1s; no RF/hardware validation",
        "results": results}, indent=2) + "\n")


if __name__ == "__main__":
    main()
