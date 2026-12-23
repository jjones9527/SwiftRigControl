#!/usr/bin/env python3
"""Compare rigctld power2mW (`2`) and mW2power (`4`) values and return codes.

hamlib-bridge-diff.py masks values, so it can't see a wrong wattage. This runs
the same `2 <power> <freq> <mode>` and `4 <mW> <freq> <mode>` commands through
Hamlib's `rigctl` and through `HamlibDiffClient` for every catalog radio in
MODEL_MAP (hamlib-coverage.py) and compares what each printed: the value, or
the return code. A cell is MATCH when both agree and DIFF otherwise.

Hamlib side: one `rigctl -Y` run per command (rigctl stops at the first
error). Hamlib's generic, Icom and FT-817 routines read only the caps, so they
run against /dev/null with the open error ignored. The newcat, K3/KX and K4
routines ask the radio (`ID`, `OM`, `BN`), so those radios run against a fake
radio that answers with the reply in RADIO_REPLIES; Hamlib reads `OM` at open,
which the ignored open still performs. The return code is taken from the
`rigctl_<cmd> returning2(N)` line rigerror() prints. Our side runs against the
same kind of fake radio (CI-V: hamlib-set-matrix.py's ACK radio).

    HAMLIB_BUILD=... python3 Scripts/hamlib-power-diff.py --json Documentation/HAMLIB_POWER_<date>.json
    HAMLIB_BUILD=... python3 Scripts/hamlib-power-diff.py --radio "Icom IC-7300"

Build first: (cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
"""
import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True


def _load(name, filename):
    spec = importlib.util.spec_from_file_location(name, HERE / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


coverage = _load("coverage", "hamlib-coverage.py")
audit = coverage.audit
MODEL_MAP, FRAMING = coverage.MODEL_MAP, coverage.FRAMING

# Replies for the radios whose Hamlib routine asks the radio. newcat IDs are
# the nc_rigid_e values (newcat.c:55-77 at 814b01163); OM with `P` is a KPA3
# (elecraft.c:222); BN05 is 20 m (k3.c:2409-2420).
RADIO_REPLIES = {
    "Yaesu FT-450": {b"ID;": b"ID0241;"}, "Yaesu FT-450D": {b"ID;": b"ID0244;"},
    "Yaesu FT-950": {b"ID;": b"ID0310;"}, "Yaesu FT-891": {b"ID;": b"ID0135;"},
    "Yaesu FT-991": {b"ID;": b"ID0570;"}, "Yaesu FT-991A": {b"ID;": b"ID0670;"},
    "Yaesu FT-2000": {b"ID;": b"ID0251;"}, "Yaesu FTDX-1200": {b"ID;": b"ID0583;"},
    "Yaesu FTDX-10": {b"ID;": b"ID0761;"}, "Yaesu FTDX-9000": {b"ID;": b"ID0103;"},
    "Yaesu FTDX-5000": {b"ID;": b"ID0362;"}, "Yaesu FTDX-3000": {b"ID;": b"ID0462;"},
    "Yaesu FTDX-101D": {b"ID;": b"ID0681;"}, "Yaesu FTDX-101MP": {b"ID;": b"ID0682;"},
    "Yaesu FT-710": {b"ID;": b"ID0800;"},
    "Elecraft K3": {b"ID;": b"ID017;", b"OM;": b"OM AP----------;"},
    "Elecraft K3S": {b"ID;": b"ID017;", b"OM;": b"OM A-----------;"},
    "Elecraft KX2": {b"ID;": b"ID017;", b"OM;": b"OM A-----------;", b"BN;": b"BN05;"},
    "Elecraft KX3": {b"ID;": b"ID017;", b"OM;": b"OM A-----------;", b"BN;": b"BN09;"},
    "Elecraft K4": {b"ID;": b"ID017;", b"OM;": b"OMAP----------4;"},
}

# What Hamlib's newcat open reads (PS, AI, VS, KS, FA), answered so the open
# doesn't spend its timeouts on every rigctl run.
NEWCAT_OPEN = {b"PS;": b"PS1;", b"AI;": b"AI0;", b"VS;": b"VS0;", b"KS;": b"KS020;",
               b"FA;": b"FA00014074000;"}
ELECRAFT_OPEN = {b"PS;": b"PS1;", b"K2;": b"K20;", b"K3;": b"K30;", b"AI;": b"AI0;",
                 b"RVM;": b"RVM05.67;", b"RVD;": b"RVD01.23;", b"RVA;": b"RVA01.23;",
                 b"RVR;": b"RVR01.23;", b"RVF;": b"RVF01.23;", b"FA;": b"FA00014074000;",
                 b"KS;": b"KS020;"}
for _name, _replies in RADIO_REPLIES.items():
    _replies.update(NEWCAT_OPEN if _name.startswith("Yaesu") else ELECRAFT_OPEN)

# Not over a serial port: SmartSDR slices (hamlib-smartsdr-diff.py), the FTX-1
# (its routines read the head with a checked PC exchange; FTX1PowerTests).
SKIP = re.compile(r"^FlexRadio SmartSDR Slice|^Yaesu FTX-1$")

POWER = ["0.5", "1", "0.333"]
PLACES = [("1000", "USB"), ("1840000", "CW"), ("7074000", "AM"), ("7074000", "USB"),
          ("14074000", "PKTUSB"), ("14074000", "CW-R"), ("50313000", "USB"),
          ("145000000", "FM"), ("435000000", "FM"), ("14074000", "XX")]
MILLIWATTS = ["0", "1", "5000", "50000", "100000", "200000", "-5"]
MW_PLACES = [("14074000", "USB"), ("7074000", "AM"), ("145000000", "FM"), ("1000", "USB")]
COMMANDS = ([f"2 {p} {f} {m}" for p in POWER for f, m in PLACES]
            + [f"4 {w} {f} {m}" for w in MILLIWATTS for f, m in MW_PLACES])

RETURNING = re.compile(r"rigctl_(?:power2mW|mW2power) returning2\((-?\d+)\)")


def hamlib(model, port, command):
    done = subprocess.run([audit.RIGCTL, "-m", str(model), "-r", port, "-Y",
                           "--set-conf=retry=0,timeout=200", *command.split()],
                          capture_output=True, text=True, errors="replace", timeout=60,
                          stdin=subprocess.DEVNULL)
    found = RETURNING.findall(done.stdout + done.stderr)
    if found and found[-1] != "0":
        return f"RPRT {found[-1]}"
    lines = [l.strip() for l in done.stdout.splitlines() if l.strip() and not l.startswith("Opened")]
    return lines[0] if lines else "(no output)"


def run(radio, model):
    protocol = protocol_of(radio)
    framing = FRAMING.get(protocol, "text")
    replies = RADIO_REPLIES.get(radio)
    ours_replies = {**coverage.REPLIES.get(protocol, {}), **(replies or {})}
    rows = {}
    fake = None
    if replies:
        fake = coverage.Radio(framing, replies)
        fake.start()
    try:
        port = fake.port if fake else "/dev/null"
        theirs = {c: hamlib(model, port, c) for c in COMMANDS}
    finally:
        if fake:
            fake.stop()
    radio_fake = coverage.Radio(framing, ours_replies)
    radio_fake.start()
    try:
        try:
            client = audit.SwiftClient(radio, radio_fake.port, radio_fake)
        except RuntimeError as error:
            return {c: {"verdict": "SKIPPED", "hamlib": theirs[c], "ours": str(error)[:80]} for c in COMMANDS}
        try:
            for index, command in enumerate(COMMANDS):
                result = client.run(command, f"{index}:{command}")
                ours = result["error"] or (result["values"][0] if result["values"] else "(no output)")
                rows[command] = {"verdict": "MATCH" if ours == theirs[command] else "DIFF",
                                 "hamlib": theirs[command], "ours": ours}
        finally:
            client.stop()
    finally:
        radio_fake.stop()
    return rows


PROTOCOLS = {}


def protocol_of(radio):
    if not PROTOCOLS:
        out = subprocess.run([audit.CLIENT, "--list", "--power"], capture_output=True, text=True).stdout
        for line in out.splitlines():
            parts = line.split("\t")
            if len(parts) >= 2:
                PROTOCOLS[parts[0]] = parts[1]
    return PROTOCOLS.get(radio, "")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--json")
    parser.add_argument("--radio", action="append")
    args = parser.parse_args()
    radios = args.radio or [r for r in sorted(MODEL_MAP) if not SKIP.match(r)]
    results, totals = {}, {}
    for radio in radios:
        rows = run(radio, MODEL_MAP[radio])
        results[radio] = rows
        tally = {}
        for cell in rows.values():
            tally[cell["verdict"]] = tally.get(cell["verdict"], 0) + 1
            totals[cell["verdict"]] = totals.get(cell["verdict"], 0) + 1
        print(f"{radio:<28} {tally}", flush=True)
        for command, cell in rows.items():
            if cell["verdict"] == "DIFF":
                print(f"   DIFF {command}: hamlib={cell['hamlib']} ours={cell['ours']}", flush=True)
    print(f"TOTAL {totals}")
    if args.json:
        version = subprocess.run([audit.RIGCTL, "--version"], capture_output=True, text=True).stdout.strip()
        Path(args.json).write_text(json.dumps({"hamlib": version, "totals": totals, "results": results}, indent=1))


if __name__ == "__main__":
    main()
