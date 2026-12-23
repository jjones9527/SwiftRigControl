#!/usr/bin/env python3
"""Compare rigctld response framing: Hamlib rigctld vs SwiftRigControl's server.

Runs Hamlib's `rigctld -m 1` (dummy rig) and `RigctldEmulator -r DUMMY --allow-raw`, sends
each command in default mode and with the per-command `+` extended prefix, and
compares the *shape* of each reply: line count, `RPRT` lines, and the labels
before `:` in extended mode. Values differ between the two dummy rigs and are
masked, so a MATCH means "framed the same way", not "same radio state".

    HAMLIB_BUILD=$PWD/.build/HamlibParityReference python3 Scripts/hamlib-bridge-diff.py \
        --json /tmp/bridge-diff.json

Build the emulator first:
    (cd Tools/SwiftRigControlTools && swift build --product RigctldEmulator)
"""
import argparse
import json
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EMULATOR = ROOT / "Tools/SwiftRigControlTools/.build/debug/RigctldEmulator"

# Commands safe on both dummies. Setters use values both accept.
COMMANDS = [
    "f", "F 14074000", "m", "M USB 2400", "v", "V VFOA", "t", "T 0",
    "s", "S 0 VFOA", "i", "I 14075000", "x", "X USB 2400",
    "l RFPOWER", "L RFPOWER 0.5", "l AF", "l STRENGTH", "u NB", "U NB 0",
    "j", "J 0", "z", "Z 0", "n", "N 100", "r", "R +", "o", "O 600000",
    "c", "C 885", "d", "D 23", "y 0", "Y 1 0", "G UP",
    "\\get_powerstat", "\\set_powerstat 1", "\\get_lock_mode", "\\set_lock_mode 0",
    "\\chk_vfo", "\\get_dcd", "\\get_ctcss_sql", "\\set_ctcss_sql 885",
    "\\get_dcs_sql", "\\set_dcs_sql 23", "\\send_morse CQ", "\\stop_morse",
    "\\power2mW 0.5 14074000 USB", "\\mW2power 50000 14074000 USB",
    "\\get_vfo_info VFOA", "\\get_vfo_list", "\\get_rig_info", "\\get_modes",
    "\\get_mode_bandwidths USB", "w FE", "W FE 1",
    "\\hamlib_version", "\\get_trn", "\\get_split_freq_mode", "_", "1", "3",
]

NUMBER = re.compile(r"^-?\d+(\.\d+)?$")


def wait_port(port, deadline=5.0):
    end = time.time() + deadline
    while time.time() < end:
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                return True
        except OSError:
            time.sleep(0.1)
    return False


def exchange(port, line, timeout=1.5):
    """Send one command and collect its reply until the socket goes quiet."""
    with socket.create_connection(("127.0.0.1", port), timeout=timeout) as s:
        s.sendall((line + "\n").encode())
        s.settimeout(0.6)
        data = b""
        while True:
            try:
                chunk = s.recv(65536)
            except socket.timeout:
                break
            if not chunk:
                break
            data += chunk
    return data.decode("ascii", "replace")


def shape(reply, extended):
    """Mask values; keep framing. Returns a list of line shapes.

    Blank lines are framing too: a client reading line by line sees an extra
    `\n` as the next reply, so each one is kept as `<blank>`. Only the empty
    string after the final terminator is dropped. (Before 2026-12-22 blank
    lines were skipped, which scored the old `get_vfo_list` `\n\n` as a
    match.) A `Mode list:` line keeps its modes, sorted, because the order
    of a mode mask is not part of the reply's meaning.
    """
    out = []
    lines = reply.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    for line in lines:
        if line == "":
            out.append("<blank>")
            continue
        if line.lstrip("\t").startswith("Mode list:"):
            label, modes = line.split(":", 1)
            out.append(label + ": " + " ".join(sorted(modes.split())))
            continue
        if line.startswith("RPRT "):
            out.append(line)
        elif extended and ":" in line:
            label = line.split(":", 1)[0]
            out.append(label + ":" + (" <v>" if line.split(":", 1)[1].strip() else ""))
        else:
            out.append("<v>")
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json", required=True)
    parser.add_argument("--command", action="append", help="limit to these commands")
    args = parser.parse_args()

    build = Path(os.environ.get("HAMLIB_BUILD", ROOT / ".build/HamlibParityReference"))
    version = subprocess.run([str(build / "tests/rigctl"), "--version"],
                             capture_output=True, text=True, check=True).stdout.strip()
    hport, sport = 45340, 45341
    hamlib = subprocess.Popen([str(build / "tests/rigctld"), "-m", "1", "-t", str(hport)],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    # --allow-raw: the library refuses w/W by default (a deliberate divergence
    # from rigctld); opt in so those rows still compare.
    swift = subprocess.Popen([str(EMULATOR), "-p", str(sport), "-r", "DUMMY", "--allow-raw"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        if not (wait_port(hport) and wait_port(sport)):
            sys.exit("servers did not start")
        results = []
        for command in args.command or COMMANDS:
            for prefix, extended in (("", False), ("+", True)):
                line = prefix + command
                h, s = exchange(hport, line), exchange(sport, line)
                hs, ss = shape(h, extended), shape(s, extended)
                if hs == ss:
                    verdict = "MATCH"
                elif ss and ss[-1] == "RPRT -11" and ss[:-1] == hs[:len(ss) - 1]:
                    # Same framing; the Swift dummy lacks the feature.
                    verdict = "CAPABILITY"
                else:
                    verdict = "DIFF"
                results.append({"command": line, "verdict": verdict,
                                "hamlib": h, "swift": s, "hamlib_shape": hs, "swift_shape": ss})
                print(f"{verdict:5} {line!r:34} hamlib={hs} swift={ss}")
    finally:
        hamlib.terminate()
        swift.terminate()
    matches = sum(r["verdict"] == "MATCH" for r in results)
    capability = sum(r["verdict"] == "CAPABILITY" for r in results)
    print(f"\n{matches}/{len(results)} framings match; {capability} differ only because "
          "the Swift dummy rig lacks the feature (RPRT -11)")
    Path(args.json).write_text(json.dumps({"reference": version, "results": results}, indent=2) + "\n")


if __name__ == "__main__":
    main()
