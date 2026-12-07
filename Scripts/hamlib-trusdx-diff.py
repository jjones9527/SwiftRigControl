#!/usr/bin/env python3
"""Compare the command frames Hamlib and SwiftRigControl send to a (tr)uSDX.

Drives Hamlib's `rigctl -m 2055` and `HamlibDiffClient` against the same fake
radio, which answers like Hamlib's `trusdx.c` expects (`ID020`, one VFO, `MD1`-`MD5`),
and compares the frames each wrote for every command. Hamlib's own start-up
chatter (`PS;`, `ID;` and the `FA;` its open makes) is measured once with `v`, which
does no I/O of its own, and removed from every Hamlib trace. Hamlib answers the
first frequency read from the value its open cached, so for the frequency commands
that `FA;` is put back.

A refusal counts as agreement when both refuse and neither wrote a setting
(Hamlib may read before refusing; we refuse before any I/O).

    HAMLIB_BUILD=$HOME/Developer/hamlib-build python3 Scripts/hamlib-trusdx-diff.py

Build the client first: (cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
"""
import importlib.util
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("matrix", os.path.join(HERE, "hamlib-set-matrix.py"))
matrix = importlib.util.module_from_spec(spec)
spec.loader.exec_module(matrix)
audit = matrix.audit

MODEL, CATALOG = 2055, "DL2MAN truSDX"
COMMANDS = [
    "f", "F 14074000", "F 7074000", "m", "M USB 0", "M LSB 0", "M CW 0", "M AM 0", "M FM 0",
    "M PKTUSB 0", "M CWR 0", "T 1", "T 0", "t", "V VFOB", "v",
]


class FakeTruSDX(matrix.AckRadio):
    """State starts at 14.074 MHz USB for every fresh instance."""

    def __init__(self):
        super().__init__("text")
        self.state = {"FA": "00014074000", "MD": "2"}

    def reply(self, frame):
        text = frame.decode("ascii", "replace")
        if text == "ID;":
            return b"ID020;"
        if text == "PS;":
            return b"PS1;"
        if text in ("FA;", "MD;"):
            return f"{text[:2]}{self.state[text[:2]]};".encode()
        if text[:2] in self.state:
            self.state[text[:2]] = text[2:-1]
        return b""


def sent(result):
    return [b.decode("ascii", "replace") for d, b in result["exchanges"] if d == "TX"]


def frames(chunks):
    """Split written chunks into `;`-terminated frames."""
    return [part + ";" for part in "".join(chunks).split(";") if part]


def without_prefix(trace, prefix):
    return trace[len(prefix):] if trace[:len(prefix)] == prefix else trace


def classify(command, h_frames, h_error, s_frames, s_error):
    if h_error and s_error:
        wrote = [f for f in h_frames + s_frames if f not in ("FA;", "MD;")]
        return "DIFF" if wrote else "BOTH-REFUSE"
    return "MATCH" if h_frames == s_frames and not (h_error or s_error) else "DIFF"


def hamlib(command):
    radio = FakeTruSDX()
    radio.start()
    try:
        result = audit.run_hamlib(MODEL, radio.port, command)
        return frames(sent(result)), result["error"]
    finally:
        radio.stop()


def swift(command):
    radio = FakeTruSDX()
    radio.start()
    try:
        client = audit.SwiftClient(CATALOG, radio.port, radio)
        try:
            result = client.run(command, command)
        finally:
            client.stop()
        return frames(sent(result)), result["error"]
    finally:
        radio.stop()


def main():
    startup = hamlib("v")[0]
    rows = []
    for command in COMMANDS:
        h_frames, h_error = hamlib(command)
        h_frames = without_prefix(h_frames, startup)
        if command[0] in "fF":
            h_frames = ["FA;"] + h_frames
        s_frames, s_error = swift(command)
        verdict = classify(command, h_frames, h_error, s_frames, s_error)
        rows.append({"command": command, "verdict": verdict, "hamlib": h_frames, "swift": s_frames,
                     "hamlib_error": bool(h_error), "swift_error": bool(s_error)})
        print(f"{verdict:11} {command:14} hamlib={h_frames}{' error' if h_error else ''} "
              f"swift={s_frames}{' error' if s_error else ''}")
    tally = {v: sum(r["verdict"] == v for r in rows) for v in ("MATCH", "BOTH-REFUSE", "DIFF")}
    print(f"\n{len(rows)} commands: {tally}")
    if len(sys.argv) > 1:
        with open(sys.argv[1], "w") as f:
            json.dump(rows, f, indent=1)


if __name__ == "__main__":
    main()
