#!/usr/bin/env python3
"""Compare explicit Kenwood split fixtures against pinned Hamlib and our bridge.

HAMLIB_BUILD must point to the 49d0aeb build. Rebuild HamlibDiffClient first.
Fixtures model command state, not RF behavior. Empty reference traces and
errors never count as matches; raw VFO names and wire differences are retained.
Hamlib caching is disabled so getters exercise their actual command paths.
A reference-side one-second pause also expires Kenwood's separate 500ms IF cache.
"""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("split_matrix", HERE / "hamlib-set-matrix.py")
matrix = importlib.util.module_from_spec(spec)
spec.loader.exec_module(matrix)
audit = matrix.audit
PIN = "49d0aeb3d6c6f2dd78623f973e057869ee8fa374"
# IDs from kenwood.c:100-127; registrations from each pinned model's caps.
MODELS = {
    "Kenwood TS-480SAT": (2028, b"020", "fr_ft"),
    "Kenwood TS-480HX": (2028, b"020", "fr_ft"),
    "Kenwood TS-990S": (2039, b"022", "tb"),
    "Kenwood TS-890S": (2041, b"024", "ft_tb"),
    "Kenwood TS-940S": (2011, b"001", "sp"),
    "Kenwood TS-570D": (2004, b"017", "fr"),
    "Kenwood TS-450S": (2003, b"010", "fr_ft"),
    "Kenwood TS-690S": (2005, b"011", "fr_ft"),
}


class SplitRadio(matrix.AckRadio):
    """Explicit query replies and state transitions from the pinned paths."""
    def __init__(self, identity, style, receive=0, split=False):
        super().__init__("text")
        self.identity, self.style = identity, style
        self.receive, self.split = receive, split
        self.transmit = int(split) if style == "tb" else (1 - receive if split else receive)

    def reply(self, frame):
        if frame == b"ID;":
            return b"ID" + self.identity + b";"
        if frame == b"IF;":
            status = bytearray(b"IF" + b"0" * 35)
            status[2:13] = b"00014074000"
            status[29] = ord("2")  # USB
            status[30] = ord(str(self.receive))
            status[32] = ord("1" if self.split else "0")
            return bytes(status) + b";"
        queries = {b"FR;": self.receive, b"CB;": self.receive,
                   b"FT;": self.transmit, b"TB;": int(self.split),
                   b"AI;": 0, b"PS;": 1, b"MD;": 2, b"DC;": 0}
        if frame in queries:
            return frame[:2] + str(queries[frame]).encode() + b";"
        if frame in (b"FA;", b"FB;"):
            return frame[:2] + b"00014074000;"
        if frame == b"KS;":
            return b"KS025;"
        if frame in (b"FR0;", b"FR1;", b"CB0;", b"CB1;"):
            self.receive = int(frame[2:3])
            if frame.startswith(b"FR"):
                self.transmit, self.split = self.receive, False
        elif frame in (b"FT0;", b"FT1;"):
            self.transmit = int(frame[2:3])
            self.split = self.transmit != self.receive
        elif frame in (b"SP0;", b"SP1;", b"TB0;", b"TB1;"):
            self.split = frame[2:3] == b"1"
            self.transmit = int(self.split) if self.style == "tb" else (1 - self.receive if self.split else self.receive)
        # Set commands do not echo. Unmapped queries time out visibly.
        return b""


def run_reference(model, port, command, vfo_mode=False):
    argv = [audit.RIGCTL, "-m", str(model), "-r", port, "-vvvvv",
            "--set-conf=retry=1,timeout=400,cache_timeout=0", "pause", "1", *command.split()]
    if vfo_mode:
        argv.insert(1, "--vfo")
    try:
        done = subprocess.run(argv, capture_output=True, text=True, errors="replace",
                              timeout=30, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return {"exchanges": [], "values": [], "error": "Reference process timed out"}
    values = [line.strip() for line in done.stdout.splitlines()
              if line.strip() and not line.startswith("Opened rig model")]
    error = None
    if done.returncode != 0 or any("error = " in line for line in values):
        error = f"Reference exit={done.returncode}: {done.stdout.strip()}"
    return {"exchanges": audit.hamlib_exchanges(done.stderr), "values": values, "error": error}


def compare_results(command, hamlib, ours):
    report = audit.compare(command, hamlib, ours, "text")
    if not report["hamlib_tx"] or not report["ours_tx"]:
        report["status"] = "INCOMPLETE-TRACE"
    return report


def run_case(name, command, receive, split):
    model, identity, style = MODELS[name]
    reference = SplitRadio(identity, style, receive, split)
    reference.start()
    try:
        hamlib = run_reference(model, reference.port, command)
    finally:
        reference.stop()
    radio = SplitRadio(identity, style, receive, split)
    radio.start()
    try:
        client = audit.SwiftClient(name, radio.port, radio)
        try:
            ours = client.run(command, command)
        finally:
            client.stop()
    finally:
        radio.stop()
    report = compare_results(command, hamlib, ours)
    report.update(radio=name, model=model, initial_receive=receive, initial_split=split)
    print(f"{name}: RX={receive} split={split} {command}: {report['status']}", flush=True)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--radio", action="append", choices=MODELS)
    parser.add_argument("--json", required=True)
    args = parser.parse_args()
    version = subprocess.run([audit.RIGCTL, "--version"], capture_output=True, text=True, check=True).stdout.strip()
    head = subprocess.run(["git", "-C", os.environ.get("HAMLIB_BUILD", audit.BUILD), "rev-parse", "HEAD"],
                          capture_output=True, text=True, check=True).stdout.strip()
    if head != PIN or PIN[:7] not in version:
        parser.error(f"Expected pinned {PIN}; got {head}: {version}")
    results = []
    for name in args.radio or MODELS:
        for receive in (0, 1):
            for split in (False, True):
                results.append(run_case(name, "s", receive, split))
        results.append(run_case(name, "S 1 VFOB", 0, False))
        results.append(run_case(name, "S 0 VFOA", 0, True))
    Path(args.json).write_text(json.dumps({"reference": head, "version": version,
        "fixture": "Explicit Kenwood split state; cache_timeout=0; pause=1s; no hardware/RF validation", "results": results}, indent=2) + "\n")


if __name__ == "__main__":
    main()
