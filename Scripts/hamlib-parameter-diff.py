#!/usr/bin/env python3
"""Compare Hamlib and SwiftRigControl for `P`/`p` (set_parm, get_parm), per Icom model.

Wraps hamlib-set-matrix.py (Hamlib's rigctl against a CI-V radio that
remembers written settings, then HamlibDiffClient against another) for every
Icom model in `IcomParameterManifest` and every `RIG_PARM_*` Hamlib's Icom
backends use. Each `P` is followed by a `p`, so the read parses the value just
written; the frames and the printed value are both compared.

A cell is MATCH when both sides sent identical frames and printed the same value, BOTH-REFUSE when both
refused before any I/O (Hamlib's error text differs from ours, which is not
compared), and DIFF otherwise.

    HAMLIB_BUILD=$HOME/Developer/hamlib-build python3 Scripts/hamlib-parameter-diff.py \
        --json Documentation/HAMLIB_PARAMETERS_<date>.json

Build the client first: (cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent

# IcomRadioModel case -> (Hamlib model, label, catalog name)
MODELS = [
    ("ic7000", 3060, "IC-7000", "Icom IC-7000"),
    ("ic705", 3085, "IC-705", "Icom IC-705"),
    ("ic7100", 3070, "IC-7100", "Icom IC-7100"),
    ("ic7300", 3073, "IC-7300", "Icom IC-7300"),
    ("ic7300mk2", 3094, "IC-7300MK2", "Icom IC-7300MK2"),
    ("ic756proIII", 3057, "IC-756PROIII", "Icom IC-756PROIII"),
    ("ic7600", 3063, "IC-7600", "Icom IC-7600"),
    ("ic7610", 3078, "IC-7610", "Icom IC-7610"),
    ("ic7760", 3092, "IC-7760", "Icom IC-7760"),
    ("ic7850", 3075, "IC-7850", "Icom IC-7850"),
    ("ic7851", 3075, "IC-7851", "Icom IC-7851"),
    ("ic905", 3090, "IC-905", "Icom IC-905"),
    ("ic9700", 3081, "IC-9700", "Icom IC-9700"),
    ("icr8600", 3079, "IC-R8600", "Icom IC-R8600"),
    ("ic746pro", 3046, "IC-746PRO", "Icom IC-746PRO"),
    ("ic7400", 3046, "IC-7400", "Icom IC-7400"),
    ("icr75", 3039, "IC-R75", "Icom IC-R75"),
]

# (parameter, values). Booleans and levels at both ends; Hamlib's float range
# is 0..1 for levels, seconds for TIME.
PARAMETERS = [
    ("BACKLIGHT", ["0", "0.5", "1"]),
    ("BEEP", ["0", "1"]),
    ("KEYLIGHT", ["0", "1"]),
    ("SCREENSAVER", ["0", "3"]),
    ("TIME", ["0", "3661", "86399"]),
    ("AFIF", ["0", "1"]),
    ("AFIF_LAN", ["1"]),
    ("AFIF_WLAN", ["1"]),
    ("AFIF_ACC", ["1"]),
    ("KEYERTYPE", ["0", "2"]),
    ("APO", ["10"]),
]


def classify(hamlib, ours):
    if hamlib == ours:
        return "MATCH"
    if hamlib and ours and hamlib[0].startswith("ERROR") and ours[0].startswith("ERROR"):
        return "BOTH-REFUSE"
    return "DIFF"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--json", required=True)
    args = parser.parse_args()
    commands = [command for name, values in PARAMETERS for value in values
                for command in (f"P {name} {value}", f"p {name}")]
    results = {}
    with tempfile.TemporaryDirectory() as tmp:
        for case, hamlib_model, label, catalog in MODELS:
            out = Path(tmp) / f"{label}.json"
            subprocess.run(
                [sys.executable, str(HERE / "hamlib-set-matrix.py"), "--framing", "civ", "--tx", "--values",
                 "--model", f"{label}={hamlib_model}:regs:{catalog}", "--json", str(out), "--"] + commands,
                check=True, stdout=subprocess.DEVNULL)
            table = json.loads(out.read_text())
            hamlib, ours = table[label], table[label + " (ours)"]
            results[label] = {c: {"verdict": classify(hamlib[c], ours[c]), "hamlib": hamlib[c], "ours": ours[c]}
                              for c in hamlib}
            tally = {}
            for cell in results[label].values():
                tally[cell["verdict"]] = tally.get(cell["verdict"], 0) + 1
            print(f"{label:<14} {tally}", flush=True)
            for c in results[label]:
                if results[label][c]["verdict"] == "DIFF":
                    print(f"   DIFF {c}: hamlib={hamlib[c]} ours={ours[c]}", flush=True)
    version = subprocess.run([os.environ.get("HAMLIB_BUILD", "") + "/tests/rigctl", "--version"],
                             capture_output=True, text=True).stdout.strip()
    Path(args.json).write_text(json.dumps({"hamlib": version, "results": results}, indent=1))


if __name__ == "__main__":
    main()
