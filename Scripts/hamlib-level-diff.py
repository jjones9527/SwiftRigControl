#!/usr/bin/env python3
"""Compare the set frames for Hamlib-unit levels (`L`), per model.

The captures behind LEVEL_PARITY_2026-12-02.md were run by hand and the
command list was not saved; this holds it. Each model runs the same `L`
commands through Hamlib's `rigctl` and `HamlibDiffClient` against the same
kind of fake radio (hamlib-set-matrix.py): the CI-V ACK radio for Icom and
Xiegu, a Hamlib simulator for the text protocols.

A cell is MATCH when both sides wrote the same set frames, BOTH-REFUSE when
both refused with nothing written, EMPTY when neither wrote a set frame or an
error (proves nothing), INTENTIONAL for a difference listed in INTENTIONAL
(kept on purpose; the row carries the reason), and DIFF otherwise. A simulator is not the radio: a
text model without its own simulator borrows a related one, so differences
that depend on the identity reply need checking against the source.

    HAMLIB_BUILD=$HOME/Developer/hamlib-build python3 Scripts/hamlib-level-diff.py \\
        --json Documentation/HAMLIB_LEVELS_<date>.json

Set HAMLIB_DIFF_CLIENT to compare another build of ours (an older commit).

Build first: make -C $HAMLIB_BUILD/simulators, and
(cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
"""
import argparse
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True


def _load(name, filename):
    spec = importlib.util.spec_from_file_location(name, HERE / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


MODEL_MAP = _load("coverage", "hamlib-coverage.py").MODEL_MAP

# family -> (framing, [(catalog name, fake radio)])
FAMILIES = {
    "icom": ("civ", [(name, "ack") for name in (
        "Icom IC-7000", "Icom IC-705", "Icom IC-7100", "Icom IC-7300", "Icom IC-756PROIII",
        "Icom IC-7600", "Icom IC-7610", "Icom IC-7760", "Icom IC-905", "Icom IC-9700",
        "Icom IC-R75", "Xiegu G90", "Xiegu X6100")]),
    # Relay quirks (hamlib-diff-audit.py Relay): each newcat radio answers
    # `ID;` with its own ID (simyaesu reports the FT-991, and newcat picks
    # per-model commands such as ANTIVOX from it, newcat.c:243-271); `PC;`
    # is answered as the radio does where the simulator has no PC handler
    # (pcecho) or prints it unpadded (pc3, simftdx101.c:202).
    "yaesu": ("text", [
        ("Yaesu FT-450", "simyaesu@id=0241,pcecho"), ("Yaesu FT-891", "simyaesu@id=0135,pcecho"),
        ("Yaesu FT-950", "simyaesu@id=0310,pcecho"), ("Yaesu FT-2000", "simyaesu@id=0251,pcecho"),
        ("Yaesu FT-991", "simft991@id=0570,pcecho"), ("Yaesu FT-710", "simft710"),
        ("Yaesu FTDX-10", "simftdx101@id=0761,pc3"), ("Yaesu FTDX-101D", "simftdx101@id=0681,pc3"),
        ("Yaesu FTDX-1200", "simyaesu@id=0583,pcecho"), ("Yaesu FTDX-3000", "simyaesu@id=0462,pcecho"),
        ("Yaesu FTDX-5000", "simyaesu@id=0362,pcecho")]),
    "kenwood": ("text", [
        ("Kenwood TS-450S", "simts450"), ("Kenwood TS-480SAT", "simkenwood"),
        ("Kenwood TS-570D", "simkenwood"), ("Kenwood TS-590S", "simts590"),
        ("Kenwood TS-590SG", "simts590"), ("Kenwood TS-850S", "simkenwood"),
        ("Kenwood TS-870S", "simkenwood"), ("Kenwood TS-890S", "simts890"),
        ("Kenwood TS-990S", "simts990"), ("Kenwood TS-2000", "simkenwood"),
        # No K4 or Flex 6000: rigctl cannot open simelecraftk4 (its ID reply is
        # refused) and simflex is a network simulator, so neither gives a reference.
        ("Elecraft K3", "simelecraft"), ("FlexRadio PowerSDR", "simpowersdr"),
        ("Lab599 TX-500", "simkenwood")]),
}

# Hamlib-unit levels without a dedicated API, each at two values (rig.h units),
# plus RFPOWER (0.5 is code 128 on CI-V; 0.02 and 0 test for a floor; 0.507
# tells newcat's rounding, newcat.c:4180, from truncation) and a
# PBT_IN in Hz (the IC-R75's unit, icom.c:3767-3771; refused elsewhere).
LEVELS = [
    ("RFPOWER", ["0.5", "0.02", "0", "0.507"]),
    ("VOXDELAY", ["5", "30"]), ("BKINDL", ["20", "100"]), ("BKIN_DLYMS", ["300"]),
    ("ANTIVOX", ["0.5", "1"]), ("PBT_IN", ["0", "0.5", "-150"]), ("PBT_OUT", ["0.5", "1"]),
    ("NOTCHF", ["1000"]), ("NOTCHF_RAW", ["0.5"]), ("AGC_TIME", ["1"]), ("APF", ["0.5"]),
    ("SLOPE_LOW", ["300"]), ("SLOPE_HIGH", ["2400"]), ("USB_AF", ["0.5"]),
    ("USB_AF_INPUT", ["0.5"]), ("METER", ["1", "2"]), ("IF", ["0", "500"]), ("BAL", ["0.5"]),
]

COMMANDS = [f"L {name} {value}" for name, values in LEVELS for value in values]

# Differences kept on purpose, with the reason: (catalog name, command) ->
# reason. A DIFF cell listed here is reported as INTENTIONAL (with the reason
# in the row) and does not count as unexplained. A cell that no longer
# differs keeps its real verdict, so a stale entry shows up as a change.
_IC7100_IF = ("IC-7100 IF shift (`14 04`) refused with nothing sent: Hamlib declares RIG_LEVEL_IF "
              "(ic7100.c:71 at ba5c3640c) but the IC-7100 CI-V manual has no `14 04` and the radio "
              "NAKs it on the bench (2026-12-25); owner ruling: drop commands the radio does not "
              "support (RigCapabilities.supportsIFShift is false)")
INTENTIONAL = {
    ("Icom IC-7100", "L IF 0"): _IC7100_IF,
    ("Icom IC-7100", "L IF 500"): _IC7100_IF,
}


def classify(hamlib, ours):
    def refused(cell):
        return bool(cell) and cell[0].startswith("ERROR")

    if refused(hamlib) and refused(ours):
        return "BOTH-REFUSE"
    if not hamlib and not ours:
        return "EMPTY"
    return "MATCH" if hamlib == ours else "DIFF"


def row(catalog, command, hamlib, ours):
    """One result cell, with INTENTIONAL and its reason for a listed DIFF."""
    verdict = classify(hamlib, ours)
    cell = {"verdict": verdict, "hamlib": hamlib, "ours": ours}
    reason = INTENTIONAL.get((catalog, command))
    if verdict == "DIFF" and reason:
        cell.update(verdict="INTENTIONAL", reason=reason)
    return cell


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--json", required=True)
    parser.add_argument("--family", action="append", choices=list(FAMILIES))
    args = parser.parse_args()
    results = {}
    with tempfile.TemporaryDirectory() as tmp:
        for family in args.family or FAMILIES:
            framing, radios = FAMILIES[family]
            for catalog, fake in radios:
                out = Path(tmp) / "matrix.json"
                out.unlink(missing_ok=True)
                subprocess.run(
                    [sys.executable, str(HERE / "hamlib-set-matrix.py"), "--framing", framing,
                     "--model", f"{catalog}={MODEL_MAP[catalog]}:{fake}:{catalog}", "--json", str(out), "--"]
                    + COMMANDS, check=True, stdout=subprocess.DEVNULL)
                table = json.loads(out.read_text())
                if catalog not in table:
                    print(f"{catalog:<24} SKIPPED (simulator did not start)", flush=True)
                    continue
                hamlib, ours = table[catalog], table[catalog + " (ours)"]
                rows = {c: row(catalog, c, hamlib[c], ours[c]) for c in COMMANDS}
                results[catalog] = rows
                tally = {}
                for cell in rows.values():
                    tally[cell["verdict"]] = tally.get(cell["verdict"], 0) + 1
                print(f"{catalog:<24} {tally}", flush=True)
                for command, cell in rows.items():
                    if cell["verdict"] in ("DIFF", "INTENTIONAL"):
                        print(f"   {cell['verdict']} {command}: hamlib={cell['hamlib']} ours={cell['ours']}",
                              flush=True)
                Path(args.json).write_text(json.dumps({"results": results}, indent=1))
    version = subprocess.run([os.path.join(os.environ.get("HAMLIB_BUILD", ""), "tests", "rigctl"), "--version"],
                             capture_output=True, text=True).stdout.strip()
    Path(args.json).write_text(json.dumps({"hamlib": version, "results": results}, indent=1))


if __name__ == "__main__":
    main()
