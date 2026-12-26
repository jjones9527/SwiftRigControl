#!/usr/bin/env python3
"""Generate Sources/RigControl/Network/HamlibRangeManifest.swift.

Runs the Hamlib reference `rigctl -m <model> -u` (caps only, no device) for
the radios in RADIOS and records the frequency ranges and tuning steps
rigctld prints in `\\dump_state` (rigctl_parse.c:5430-5470): the "RX/TX
ranges #1" blocks, or "#2" when list 1 is empty, as `rig_init` chooses
(rig.c:1269-1283), and the "Tuning steps:" block, all in caps order.

    HAMLIB_BUILD=.build/HamlibParityReference \\
        python3 Scripts/generate-hamlib-range-manifest.py [--check]

`--check` writes nothing and exits 1 when the committed file differs.

The radio list is explicit on purpose: these radios print Hamlib's ranges
line for line, every other radio prints the bridge's band plan
(RigctldCommandHandler+DumpState.swift). Extending it is an owner decision.

Limits of reading `rigctl -u` instead of the C caps: `rig_sprintf_mode` and
`rig_sprintf_vfo` print only bits with a name (src/sprintflst.c:54-127), so
an unnamed mode or VFO bit is lost; RX range powers are not printed and are
taken as -1, which the "RX ranges status OK (0)" line confirms
(dumpcaps.c range sanity check, rc -3 otherwise); powers are `%g`, six
significant digits.
"""
import argparse
import importlib.util
import re
import subprocess
import sys
from pathlib import Path
sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sources/RigControl/Network/HamlibRangeManifest.swift"

# (RadioDefinition.fullName, Hamlib model), sorted by name.
RADIOS = [
    ("Kenwood TH-D72", 2033),
    ("Kenwood TH-D72A", 2033),
    ("Kenwood TH-D74", 2042),
    ("Kenwood TH-D75", 2059),
    ("Kenwood TH-F6A", 2019),
    ("Kenwood TH-F7E", 2020),
    ("Kenwood TM-D710(G)", 2034),
    ("Kenwood TM-V71(A)", 2035),
]

# Hamlib mode_str (src/misc.c:461-516): name -> RIG_MODE bit, aliases included.
MODE_BITS = {
    "AM": 0, "AM-D": 22, "CW": 1, "USB": 2, "LSB": 3, "RTTY": 4, "FM": 5, "FM-D": 12,
    "WFM": 6, "CWR": 7, "CW-R": 7, "RTTYR": 8, "RTTY-R": 8, "AMS": 9, "PKTLSB": 10,
    "PKTUSB": 11, "LSB-D": 10, "USB-D": 11, "PKTFM": 12, "PKTFMN": 34, "ECSSUSB": 13,
    "ECSSLSB": 14, "FAX": 15, "SAM": 16, "SAL": 17, "SAH": 18, "DSB": 19, "FMN": 21,
    "PKTAM": 22, "P25": 23, "D-STAR": 24, "DPMR": 25, "NXDN-VN": 26, "NXDN-N": 27,
    "DCR": 28, "AMN": 29, "PSK": 30, "PSKR": 31, "C4FM": 33, "SPEC": 35, "CWN": 36,
    "IQ": 37, "ISBUSB": 38, "ISBLSB": 39, "USBD1": 40, "USBD2": 41, "USBD3": 42,
    "LSBD1": 43, "LSBD2": 44, "LSBD3": 45,
}
# Single-bit names of vfo_str (src/misc.c:616-639; bits from include/hamlib/rig.h:570-627).
VFO_BITS = {
    "VFOA": 0, "VFOB": 1, "VFOC": 2, "SubC": 3, "MainC": 4, "otherVFO": 5, "SubA": 21,
    "SubB": 22, "MainA": 23, "MainB": 24, "Sub": 25, "Main": 26, "VFO": 27, "MEM": 28,
    "currVFO": 29, "AllVFOs": 31,
}
# rig_sprintf_ant (src/sprintflst.c:129-175). ANT_UNK is ambiguous and refused.
ANT_BITS = {f"ANT{n}": n - 1 for n in range(1, 9)}
ANT_BITS.update({"ANT_UNKNOWN": 30, "ANT_CURR": 31})
FREQ_UNITS = {"Hz": 1, "kHz": 1_000, "MHz": 1_000_000, "GHz": 1_000_000_000}
POWER_UNITS = {"W": 1000.0, "mW": 1.0, "uW": 0.001}


class CapsError(Exception):
    """rigctl -u output this generator cannot read exactly."""


def names_mask(text, table, what):
    mask = 0
    for name in text.split():
        if name not in table:
            raise CapsError(f"unknown {what} {name!r}")
        mask |= 1 << table[name]
    return mask


def power_mw(value, unit):
    mw = float(value) * POWER_UNITS[unit]
    if abs(mw - round(mw)) > 1e-6:
        raise CapsError(f"power {value} {unit} is not a whole mW")
    return int(round(mw))


def range_block(lines, header):
    """The ranges under `header` ("RX ranges #1"), as dicts, in caps order."""
    start = next((i for i, l in enumerate(lines) if l.startswith(header + " for ")), None)
    if start is None:
        raise CapsError(f"no {header!r} block")
    ranges = []
    for line in lines[start + 1:]:
        if not line.startswith("\t"):
            break
        if not line.startswith("\t\t"):
            m = re.fullmatch(r"\t(\d+) Hz - (\d+) Hz", line)
            if not m:
                raise CapsError(f"unparsed range line {line!r}")
            ranges.append({"start": int(m[1]), "end": int(m[2]), "low": -1, "high": -1})
            continue
        key, _, value = line.strip().partition(":")
        current = ranges[-1]
        if key == "VFO list":
            current["vfo"] = names_mask(value, VFO_BITS, "VFO")
        elif key == "Mode list":
            current["modes"] = names_mask(value, MODE_BITS, "mode")
        elif key == "Antenna list":
            current["ant"] = 0 if value.strip() == "ANT_NONE" else names_mask(value, ANT_BITS, "antenna")
        elif key == "Low power":
            m = re.fullmatch(r"\t\tLow power: (\S+) (W|mW|uW), High power: (\S+) (W|mW|uW)", line)
            if not m:
                raise CapsError(f"unparsed power line {line!r}")
            current["low"], current["high"] = power_mw(m[1], m[2]), power_mw(m[3], m[4])
        else:
            raise CapsError(f"unparsed range detail {line!r}")
    return ranges


def check_status(lines, header):
    if not any(l.startswith(header + " status for ") and l.endswith("OK (0)") for l in lines):
        raise CapsError(f"{header} status is not OK (0)")


def tuning_steps(lines):
    if "Tuning steps:" not in lines:
        raise CapsError("no Tuning steps block")
    steps = []
    for line in lines[lines.index("Tuning steps:") + 1:]:
        if not line.startswith("\t"):
            break
        size, _, names = line.strip().partition(":")
        if size == "ANY":
            hz = 0                                           # RIG_TS_ANY
        else:
            m = re.fullmatch(r"([\d.]+) (Hz|kHz|MHz|GHz)", size)
            if not m:
                raise CapsError(f"unparsed step {line!r}")
            hz = round(float(m[1]) * FREQ_UNITS[m[2]])
        steps.append({"modes": names_mask(names, MODE_BITS, "mode"), "hz": hz})
    return steps


def parse_caps(text):
    """Ranges and steps as rig_init's state takes them from caps (rig.c:1269-1283).

    Returns {"list": 1 or 2, "rx": [...], "tx": [...], "steps": [...]}, where rx
    and tx are the caps lists as declared (not yet swapped, see render()).
    """
    lines = text.splitlines()
    chosen = 1
    rx = range_block(lines, "RX ranges #1")
    tx = range_block(lines, "TX ranges #1")
    if not rx:                                               # rig.c:1275
        chosen = 2
        rx = range_block(lines, "RX ranges #2")
        tx = range_block(lines, "TX ranges #2")
    check_status(lines, f"RX ranges #{chosen}")
    check_status(lines, f"TX ranges #{chosen}")
    for r in rx + tx:
        for field in ("vfo", "modes", "ant"):
            if field not in r:
                raise CapsError(f"range {r['start']}-{r['end']} has no {field}")
    for r in tx:
        if r["low"] == -1 and r["high"] == -1:
            raise CapsError(f"TX range {r['start']}-{r['end']} has no power line")
    return {"list": chosen, "rx": rx, "tx": tx, "steps": tuning_steps(lines)}


def swift_range(r):
    return (f"Range(start: {r['start']}, end: {r['end']}, modes: 0x{r['modes']:x}, "
            f"lowPower: {r['low']}, highPower: {r['high']}, vfo: 0x{r['vfo']:x}, ant: 0x{r['ant']:x})")


HEADER = """\
// Generated by Scripts/generate-hamlib-range-manifest.py from `rigctl -m <model> -u`,
// the "RX/TX ranges" and "Tuning steps" blocks, of:
// {version}
// Hamlib 4.7.2 lacks the TH-D75 (model 2059) and has no D-STAR bit on the
// TH-D74 RX ranges and steps; this follows master.
// Do not edit by hand; regenerate when the backends change upstream.

/// Hamlib's frequency-range and tuning-step caps for radios whose
/// `\\dump_state` must match them line for line, keyed by
/// `RadioDefinition.fullName`. Radios not listed print the bridge's
/// capability-derived ranges (``RigctldCommandHandler/dumpState()``).
///
/// Each entry is the list `rig_init` chooses (rig.c:1269-1283 at
/// ba5c3640c): `rx_range_list1` / `tx_range_list1`, or the `*_list2` pair when
/// list 1 is empty (TH-D72, TH-D74). Powers are mW, -1 on RX ranges; `vfo`
/// and `ant` are RIG_VFO_* / RIG_ANT_* masks (RIG_VFO_MEM is 0x10000000).
///
/// `capsRX` / `capsTX` hold the lists as the caps declare them (`rigctl -u`).
/// `\\dump_state` prints ``Entry/rx`` and ``Entry/tx``, the lists as rig_init
/// leaves them in the rig state, which rigctld prints
/// (rigctl_parse.c:5430-5460). For list 1 those are the caps lists. When list
/// 1 is empty, rig.c:1279-1282 copies `rx_range_list2` into the state's *TX*
/// list and `tx_range_list2` into its *RX* list, so rigctld prints a TH-D72's
/// 144-148 / 430-440 MHz TX bands (with their 50 mW / 5 W powers) as RX
/// ranges and its 118-174 / 320-524 MHz RX bands (powers -1) as TX ranges.
/// We print the same: third-party clients parse `dump_state` and get what a
/// real rigctld gives them (observed with rig_init on model 2033 and 2042 at
/// ba5c3640c). Before this matched, the bridge printed the caps order.
enum HamlibRangeManifest {
    /// One `freq_range_t`: the seven fields of a `dump_state` range line.
    struct Range: Sendable, Equatable {
        let start: UInt64
        let end: UInt64
        let modes: UInt64
        let lowPower: Int
        let highPower: Int
        let vfo: UInt32
        let ant: UInt32
    }

    /// One `tuning_step_list` entry: RIG_MODE mask and step in Hz.
    struct Step: Sendable, Equatable {
        let modes: UInt64
        let hz: Int
    }

    /// A radio's RX ranges, TX ranges and tuning steps, in caps order.
    struct Entry: Sendable, Equatable {
        /// The caps range list rig_init uses: 1, or 2 when list 1 is empty.
        let rangeList: Int
        let capsRX: [Range]
        let capsTX: [Range]
        let steps: [Step]

        /// The state's RX list, which `dump_state` prints first (rig.c:1279-1282).
        var rx: [Range] { rangeList == 2 ? capsTX : capsRX }
        /// The state's TX list, which `dump_state` prints second.
        var tx: [Range] { rangeList == 2 ? capsRX : capsTX }
    }

    static let entries: [String: Entry] = [
"""


def render(entries, version):
    """The Swift file for [(name, model, parsed caps)]."""
    out = [HEADER.replace("{version}", version).rstrip("\n")]
    for name, model, caps in entries:
        out.append(f"        // Hamlib model {model} (range_list{caps['list']})")
        out.append(f'        "{name}": Entry(')
        out.append(f"            rangeList: {caps['list']},")
        for label, field in (("rx", "capsRX"), ("tx", "capsTX")):
            out.append(f"            {field}: [")
            body = ",\n".join("                " + swift_range(r) for r in caps[label])
            out.append(body + "],")
        steps = ", ".join(f"Step(modes: 0x{s['modes']:x}, hz: {s['hz']})" for s in caps["steps"])
        out.append(f"            steps: [{steps}]),")
    out += ["    ]", "}", ""]
    return "\n".join(out)


def rigctl_path():
    spec = importlib.util.spec_from_file_location("audit", ROOT / "Scripts/hamlib-diff-audit.py")
    audit = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(audit)
    return audit.RIGCTL, audit


def dump(rigctl, model):
    return subprocess.run([rigctl, "-m", str(model), "-u"], capture_output=True,
                          text=True, errors="replace", timeout=30, check=True).stdout


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="compare with the committed file only")
    args = parser.parse_args(argv)
    rigctl, audit = rigctl_path()
    _, version = audit.reference_revision(rigctl=rigctl)
    version = version.removesuffix(" 64-bit")
    entries = [(name, model, parse_caps(dump(rigctl, model))) for name, model in RADIOS]
    text = render(entries, version)
    if args.check:
        same = OUT.read_text() == text
        print("up to date" if same else f"{OUT} differs from the generator")
        return 0 if same else 1
    OUT.write_text(text)
    print(f"wrote {OUT} with {len(entries)} radios")
    return 0


if __name__ == "__main__":
    sys.exit(main())
