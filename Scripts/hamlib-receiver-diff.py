#!/usr/bin/env python3
"""Compare receiver-setting and DCD paths with pinned Hamlib using explicit replies.

Set HAMLIB_BUILD to the 49d0aeb build and rebuild HamlibDiffClient first.
The fixture answers documented queries, acknowledges writes, and does not
model RF behavior. Results establish software wire/value agreement only.
"""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import select
import subprocess
import sys

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("matrix", HERE / "hamlib-set-matrix.py")
matrix = importlib.util.module_from_spec(spec)
spec.loader.exec_module(matrix)
audit = matrix.audit
PIN = "49d0aeb"

CASES = [
    ("Icom IC-7300", 3073, "civ", ["N 5000", "n", "C 885", "c", "\\set_ctcss_sql 885", "\\get_ctcss_sql", "\\get_dcd"]),
    ("Icom IC-9700", 3081, "civ", ["N 5000", "n", "R +", "r", "O 600000", "o", "\\get_dcd"]),
    ("Icom IC-7000", 3060, "civ", ["D 23", "d", "O 600000", "o", "\\get_dcd"]),
    ("Yaesu FT-2000", 1029, "text", ["N 100", "n", "R +", "r", "C 885", "c"]),
    ("Yaesu FTX-1", 1051, "text", ["N 6250", "n", "R +", "r", "O 600000", "o", "C 885", "c", "D 23", "d", "\\get_dcd"]),
    ("Kenwood TH-D75", 2059, "cr", ["N 6250", "n", "R +", "r", "O 600000", "o", "C 885", "c", "D 23", "d", "\\get_dcd"]),
    ("Kenwood TS-590SG", 2037, "text", ["C 670", "c", "\\get_dcd"]),
    ("Yaesu FT-817", 1020, "binary", ["C 885", "D 23", "R +", "O 600000", "\\set_ctcss_sql 885", "\\set_dcs_sql 23", "\\get_dcd"]),
    ("Yaesu FT-857D", 1022, "binary", ["C 885", "D 23", "\\set_dcs_sql 23", "\\get_dcd"]),
    ("Yaesu FT-847", 1001, "binary", ["C 885", "R +", "O 600000", "\\set_dcs_sql 23", "\\get_dcd"]),
    ("Ten-Tec Orion II (TT-566)", 16008, "cr", ["N 100", "n"]),
]


class ReceiverRadio(matrix.AckRadio):
    def __init__(self, framing, model):
        super().__init__(framing)
        self.model = model

    def run(self):
        if self.framing != "binary":
            return super().run()
        while self.running:
            ready, _, _ = select.select([self.master], [], [], 0.1)
            if not ready:
                continue
            try:
                data = os.read(self.master, 4096)
            except OSError:
                continue
            with self.lock:
                self.log.append((self.label, "TX", data))
            self.buffer += data
            while len(self.buffer) >= 5:
                frame, self.buffer = self.buffer[:5], self.buffer[5:]
                reply = b"\x00" if frame[4] == 0xE7 or self.model in (1020, 1022) else b""
                if reply:
                    os.write(self.master, reply)
                    with self.lock:
                        self.log.append((self.label, "RX", reply))

    def reply(self, frame):
        if self.framing == "civ":
            start = frame.find(b"\xfe\xfe")
            if start >= 0 and len(frame) >= start + 5:
                address, body = frame[start + 2], frame[start + 4:-1]
                values = {b"\x10": b"\x10\x03", b"\x0f": b"\x0f\x10",
                          b"\x0c": b"\x0c\x00\x60\x00", b"\x15\x01": b"\x15\x01\x01",
                          b"\x1b\x00": b"\x1b\x00\x00\x08\x85",
                          b"\x1b\x01": b"\x1b\x01\x00\x08\x85",
                          b"\x1b\x02": b"\x1b\x02\x00\x00\x23"}
                if body in values:
                    return bytes([0xFE, 0xFE, 0xE0, address]) + values[body] + b"\xfd"
        elif self.framing == "cr":
            if self.model == 16008 and frame.startswith(b"*"):
                return b""
            if self.model == 16008 and frame == b"?RMI\r":
                return b"@RMI100\r"
            if re.fullmatch(rb"FO [01]\r", frame):
                return b"FO " + frame[3:4] + b",0145500000,0000600000,1,1,0,0,1,1,1,1,0,0,0,08,08,000,0,CQCQCQ  ,0,00\r"
            if re.fullmatch(rb"BY [01]\r", frame):
                return frame[:-1] + b",1\r"
            if frame == b"ID\r":
                return b"ID TH-D75\r"
            if frame == b"BC\r":
                return b"BC 0\r"
            return frame
        else:
            ids = {1051: b"ID0840;", 2037: b"ID023;"}
            values = {b"ID;": ids.get(self.model, b"ID0251;"),
                      b"BY;": b"BY10;", b"IF;": b"IF" + b"0" * 35 + b";",
                      b"AI;": b"AI0;", b"VS;": b"VS0;", b"FT;": b"FT2;",
                      b"MD0;": b"MD04;", b"MD1;": b"MD14;", b"MD;": b"MD04;", b"FS;": b"FS0;",
                      b"NA0;": b"NA00;", b"SH0;": b"SH0000;", b"FW;": b"FW0;", b"PS;": b"PS1;",
                      b"FA;": b"FA145500000;", b"FB;": b"FB145500000;",
                      b"CN0;": b"CN008;", b"CN00;": b"CN00008;", b"CN01;": b"CN01000;",
                      b"OS0;": b"OS00;", b"RI0;": b"RI00000001;", b"RI1;": b"RI00000001;",
                      b"EX030603;": b"EX0306031;", b"EX010318;": b"EX0103180012;"}
            return values.get(frame, b"")
        return super().reply(frame)


def run_case(name, model, framing, commands):
    reports = []
    for command in commands:
        reference = ReceiverRadio(framing, model)
        reference.start()
        try:
            # rigctl argv takes bare long names; the backslash belongs only
            # to interactive/rigctld input. Retain the real command in reports.
            hamlib = audit.run_hamlib(model, reference.port, command.removeprefix("\\"))
        finally:
            reference.stop()
        radio = ReceiverRadio(framing, model)
        radio.start()
        try:
            client = audit.SwiftClient(name, radio.port, radio)
            try:
                ours = client.run(command, command)
            finally:
                client.stop()
        finally:
            radio.stop()
        if framing == "binary":
            h_tx = audit.frames(hamlib["exchanges"], framing)
            o_tx = audit.frames(ours["exchanges"], framing)
            if hamlib["error"] or ours["error"]:
                status = "REFERENCE-OR-SWIFT-ERROR"
            elif hamlib["values"] != ours["values"]:
                status = "VALUE-DIFF"
            else:
                status = "MATCH" if h_tx == o_tx else "SET-DIFF"
            report = {"command": command, "status": status, "hamlib_tx": h_tx, "ours_tx": o_tx,
                      "hamlib_values": hamlib["values"], "ours_values": ours["values"],
                      "hamlib_error": hamlib["error"], "ours_error": ours["error"],
                      "hamlib_set": h_tx, "ours_set": o_tx}
        else:
            report = audit.compare(command, hamlib, ours, framing)
        # Retain raw frames and explicitly name known extra safeguards rather
        # than counting these as byte-for-byte matches.
        if report["status"] == "SET-DIFF":
            h_set, o_set = report["hamlib_set"], report["ours_set"]
            if framing == "civ" and o_set and re.fullmatch(r"FE FE [0-9A-F]{2} E0 07 00 FD", o_set[0]) and o_set[1:] == h_set:
                report["status"] = "SET-MATCH-WITH-VFO-SELECTION"
                report["difference"] = "Swift explicitly selects A; Hamlib argv defaults to its current VFO. Selection is retained in raw frames."
            elif model == 1051 and o_set[:1] == ["SV0;"] and o_set[1:] == h_set:
                report["status"] = "SET-MATCH-WITH-MEMORY-ESCAPE"
                report["difference"] = "Swift always exits memory mode before Main CN/OS writes; Hamlib skips SV0 when its cached mode is VFO."
        reports.append(report)
        print(f"{name}: {command}: {report['status']}", flush=True)
    return {"radio": name, "model": model, "framing": framing, "results": reports}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--radio", action="append", default=[])
    parser.add_argument("--json", required=True)
    args = parser.parse_args()
    version = subprocess.run([audit.RIGCTL, "--version"], capture_output=True, text=True, check=True).stdout.strip()
    if PIN not in version:
        parser.error(f"Expected pinned {PIN}, got {version}")
    selected = [case for case in CASES if not args.radio or case[0] in args.radio]
    if not selected:
        parser.error("No matching radio cases")
    reports = [run_case(*case) for case in selected]
    Path(args.json).write_text(json.dumps({"reference": version, "fixture": "Explicit receiver replies; no RF/hardware validation", "radios": reports}, indent=2) + "\n")


if __name__ == "__main__":
    main()
