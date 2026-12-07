#!/usr/bin/env python3
"""Serial framing audit: every catalog radio's termios settings vs Hamlib's.

Hamlib declares each backend's serial line in `rig_caps` and `rigctl -u`
prints it as `Serial speed: <min>..<max> baud, 8N2, ctrl=CTS/RTS`. This
compares that with the radio's `RadioDefinition`:

  - stop bits and parity (the `8N2` field),
  - hardware/software flow control (`ctrl=`),
  - whether `defaultBaudRate` lies inside Hamlib's min..max range.

It also records Hamlib's `Write delay`, `Post write delay`, `timeout` and
`retry` values. The library has no per-radio setting for the first two
(only the K2 and uSDX paths sleep), so they are listed, not compared.

This is declared-capability evidence, not hardware validation: it says a
Hamlib backend and our definition ask for the same line settings, not that
either was ever confirmed on a radio. Network (RIG_PORT_NETWORK) and
USB/other Hamlib port types have no serial line and are reported as such.

Setup: a Hamlib build in HAMLIB_BUILD (see hamlib-wire-capture.py) and

    (cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)

Usage:

    Scripts/hamlib-serial-audit.py --json out.json --markdown out.md
"""

import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, filename))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


coverage = load("coverage", "hamlib-coverage.py")
audit = coverage.audit
MODEL_MAP = coverage.MODEL_MAP

SERIAL = re.compile(r"Serial speed:\s*(\d+)\.\.(\d+) baud,\s*(\d)([NEOMS])(\d),\s*ctrl=(\S+)")
DELAYS = re.compile(r"Write delay:\s*(\d+)ms,\s*timeout\s*(\d+)ms,\s*(\d+) retry")
POST = re.compile(r"Post write delay:\s*(\d+)ms")
PARITY = {"N": "none", "E": "even", "O": "odd"}

# Differences kept on purpose, with the reason. An entry here is reported
# but does not count as an unexplained difference.
INTENTIONAL = {
    "Icom IC-7760": "default 115200 baud: Hamlib's ic7760.c range is 4800..19200 because the radio's CI-V "
                    "Baud Rate menu (4800/9600/19200/Auto) governs the REMOTE jack only; the USB CI-V port runs "
                    "at whatever rate the host opens it with (Hamlib 8b35f35, ic7760.c:251-255). 115200 is the "
                    "IC-7610 USB default; use 19200 or lower on the REMOTE jack",
}


def parse_hamlib(text):
    """Return Hamlib's serial line settings from `rigctl -u` output."""
    port = re.search(r"Port type:\s*(.+)", text)
    info = {"port_type": port.group(1).strip() if port else None}
    serial = SERIAL.search(text)
    if serial:
        low, high, bits, parity, stop, ctrl = serial.groups()
        info.update(min_baud=int(low), max_baud=int(high), data_bits=int(bits),
                    parity=PARITY.get(parity, parity), stop_bits=int(stop),
                    hardware=("CTS" in ctrl or "RTS" in ctrl), software="XON" in ctrl, ctrl=ctrl)
    delays = DELAYS.search(text)
    if delays:
        info.update(write_delay_ms=int(delays[1]), timeout_ms=int(delays[2]), retry=int(delays[3]))
    post = POST.search(text)
    if post:
        info["post_write_delay_ms"] = int(post[1])
    return info


def hamlib_info(model):
    out = subprocess.run([audit.RIGCTL, "-m", str(model), "-u"], capture_output=True,
                         text=True, timeout=30).stdout
    return parse_hamlib(out)


def swift_radios():
    out = subprocess.run([audit.CLIENT, "--list", "--serial"], capture_output=True,
                         text=True, check=True).stdout
    return [json.loads(line) for line in out.splitlines() if line.strip()]


def compare(ours, hamlib):
    """Return the list of differences between a definition and Hamlib's line."""
    if "min_baud" not in hamlib:
        return []
    diffs = []
    if ours["stopBits"] != hamlib["stop_bits"]:
        diffs.append(f"stop bits {ours['stopBits']} vs Hamlib {hamlib['stop_bits']}")
    if ours["parity"] != hamlib["parity"]:
        diffs.append(f"parity {ours['parity']} vs Hamlib {hamlib['parity']}")
    if ours["hardwareFlowControl"] != hamlib["hardware"]:
        diffs.append(f"RTS/CTS {ours['hardwareFlowControl']} vs Hamlib {hamlib['hardware']}")
    if ours["softwareFlowControl"] != hamlib["software"]:
        diffs.append(f"XON/XOFF {ours['softwareFlowControl']} vs Hamlib {hamlib['software']}")
    if not hamlib["min_baud"] <= ours["defaultBaud"] <= hamlib["max_baud"]:
        diffs.append(f"default {ours['defaultBaud']} baud outside Hamlib {hamlib['min_baud']}..{hamlib['max_baud']}")
    return diffs


def run():
    rows, unmapped = [], []
    for ours in swift_radios():
        model = MODEL_MAP.get(ours["name"])
        if model is None:
            unmapped.append(ours["name"])
            continue
        hamlib = hamlib_info(model)
        rows.append({"radio": ours["name"], "model": model, "ours": ours, "hamlib": hamlib,
                     "differences": compare(ours, hamlib)})
    return rows, unmapped


def markdown(rows, sha):
    serial = [r for r in rows if "min_baud" in r["hamlib"]]
    other = [r for r in rows if "min_baud" not in r["hamlib"]]
    differing = [r for r in serial if r["differences"]]
    lines = [f"# Serial framing audit (Hamlib `{sha}`)", "",
             f"{len(rows)} catalog radios mapped to a Hamlib model: {len(serial)} with a serial line, "
             f"{len(other)} without ({', '.join(sorted({r['hamlib'].get('port_type') or '?' for r in other})) or 'none'}). "
             f"{len(serial) - len(differing)} serial radios match on stop bits, parity, flow control and baud range; "
             f"{len(differing)} differ.", ""]
    if differing:
        lines += ["| Radio | Hamlib model | Difference | Status |", "| --- | --- | --- | --- |"]
        for r in differing:
            status = INTENTIONAL.get(r["radio"], "unexplained")
            lines.append(f"| {r['radio']} | {r['model']} | {'; '.join(r['differences'])} | {status} |")
        lines.append("")
    post = sorted({r["hamlib"].get("post_write_delay_ms", 0) for r in serial} - {0})
    delayed = [r for r in serial if r["hamlib"].get("post_write_delay_ms") or r["hamlib"].get("write_delay_ms")]
    lines.append(f"Hamlib declares a write or post-write delay for {len(delayed)} radios "
                 f"(post-write values seen: {post} ms); the library has no per-radio setting for it.")
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--json")
    parser.add_argument("--markdown")
    args = parser.parse_args()
    sha, _ = audit.reference_revision()
    rows, unmapped = run()
    if unmapped:
        sys.exit(f"no Hamlib model mapped for: {unmapped}")
    serial = [r for r in rows if "min_baud" in r["hamlib"]]
    differing = [r for r in serial if r["differences"]]
    print(f"{len(rows)} radios, {len(serial)} serial, {len(differing)} differ")
    for r in differing:
        note = f"  [intentional: {INTENTIONAL[r['radio']]}]" if r["radio"] in INTENTIONAL else ""
        print(f"  {r['radio']}: {'; '.join(r['differences'])}{note}")
    if args.json:
        with open(args.json, "w") as f:
            json.dump({"hamlib_sha": sha, "radios": rows}, f, indent=1)
    if args.markdown:
        with open(args.markdown, "w") as f:
            f.write(markdown(rows, sha))


if __name__ == "__main__":
    main()
