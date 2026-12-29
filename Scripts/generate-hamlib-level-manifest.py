#!/usr/bin/env python3
"""Generate Sources/RigControl/Models/HamlibLevelManifest.swift.

Reads the radio -> Hamlib model mapping from a catalog JSON written by
`hamlib-coverage.py --inventory-json`, then asks the reference build
(`$HAMLIB_BUILD/tests/rigctl -m <model> -u`) for each model's level masks:

  get  the "Get level:" line, which dumpcaps prints from caps->has_get_level
       (tests/dumpcaps.c:686-688 at ba5c3640c)
  set  the "Set level:" line, caps->has_set_level (dumpcaps.c:701-703)

Two tables are written:

  entries  the ``HamlibLevel`` cases among them (the library API's gate,
           RigController+HamlibLevels.swift)
  masks    every RIG_LEVEL_* bit, as rigctld's dump_state prints them
           (`rigctl_parse.c:5509-5510` prints rs->has_get_level /
           has_set_level). rig_init adds STRENGTH to rs->has_get_level when
           the caps read RAWSTR, not STRENGTH, and have a str_cal table
           (src/rig.c:1397-1403); dumpcaps warns "backend has get RAWSTR, but
           not calibration data" exactly when str_cal is empty
           (dumpcaps.c:690-698), so the emulated bit is added unless that
           warning is printed.

Through v1.6.0 this read the catalog's `level_get` operations only.
hamlib-coverage.py files a readable level that is not settable under
`meter` (a coverage category), so get-only levels such as the FT-817's
RFPOWER were missing from the get set. The masks now come from rigctl
itself, at the build's revision rather than the catalog's.

EXCLUDED lists levels a model's Hamlib caps declare that the library does
not serve for that radio. They are left out of both tables, get and set, so
dump_state does not advertise them and the bridge refuses them up front as
rigctld refuses an undeclared level (RigctldCommandHandler+DeclaredLevels).
Each exclusion carries its reason; the generator fails on an exclusion the
model no longer declares, so a stale one cannot linger.

    python3 Scripts/generate-hamlib-level-manifest.py Documentation/HAMLIB_CATALOG_<date>.json
"""
import json
import os
import re
import subprocess
import sys
import textwrap
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = os.path.expanduser(os.environ.get(
    "HAMLIB_BUILD", str(ROOT / ".build" / "HamlibParityReference")))
RIGCTL = os.path.join(BUILD, "tests", "rigctl")

# Hamlib RIG_LEVEL name -> HamlibLevel case. Keep in step with HamlibLevel.swift.
CASES = {
    "VOXDELAY": "voxDelay", "BKINDL": "breakInDelay", "BKIN_DLYMS": "breakInDelayMilliseconds", "ANTIVOX": "antiVOX",
    "PBT_IN": "pbtInner", "PBT_OUT": "pbtOuter", "NOTCHF": "notchFrequency",
    "NOTCHF_RAW": "notchRaw", "AGC_TIME": "agcTime", "APF": "audioPeakFilter",
    "SLOPE_LOW": "slopeLow", "SLOPE_HIGH": "slopeHigh", "USB_AF": "usbAF", "USB_AF_INPUT": "usbAFInput",
    "METER": "meter", "IF": "ifShift", "BAL": "balance", "BAND_SELECT": "bandSelect", "SQL": "squelch", "AF": "audioGain", "VOXGAIN": "voxGain", "ATT": "attenuator", "RFPOWER": "rfPower", "CWPITCH": "cwPitch", "AGC": "agc", "RF": "rfGain", "MICGAIN": "micGain", "COMP": "compressor", "KEYSPD": "keySpeed", "NR": "noiseReduction", "PREAMP": "preamp", "MONITOR_GAIN": "monitorGain",
}

# rig_strlevel names (src/misc.c:1030-1082) -> RIG_LEVEL_* bit
# (include/hamlib/rig.h:1128-1185). Bits 27 and 31 are unused.
BITS = {name: bit for bit, name in enumerate([
    "PREAMP", "ATT", "VOXDELAY", "AF", "RF", "SQL", "IF", "APF", "NR", "PBT_IN",
    "PBT_OUT", "CWPITCH", "RFPOWER", "MICGAIN", "KEYSPD", "NOTCHF", "COMP", "AGC",
    "BKINDL", "BAL", "METER", "VOXGAIN", "ANTIVOX", "SLOPE_LOW", "SLOPE_HIGH",
    "BKIN_DLYMS", "RAWSTR", None, "SWR", "ALC", "STRENGTH", None, "RFPOWER_METER",
    "COMP_METER", "VD_METER", "ID_METER", "NOTCHF_RAW", "MONITOR_GAIN", "NB",
    "RFPOWER_METER_WATTS", "SPECTRUM_MODE", "SPECTRUM_SPAN", "SPECTRUM_EDGE_LOW",
    "SPECTRUM_EDGE_HIGH", "SPECTRUM_SPEED", "SPECTRUM_REF", "SPECTRUM_AVG",
    "SPECTRUM_ATT", "TEMP_METER", "BAND_SELECT", "USB_AF", "USB_AF_INPUT",
    "AGC_TIME", "SPECTRUM_EDGE_LOW_KHZ", "SPECTRUM_EDGE_HIGH_KHZ"]) if name}
# Levels Hamlib declares that we do not serve, by RadioDefinition.fullName:
# the reason for the radio, and Hamlib level name -> what Hamlib would send.
# Owner decision 2026-12-28: exclude rather than send commands not known to
# work on the radio.
EXCLUDED = {
    "QRP Labs QCX/QDX": {
        "why": "qrplabs_caps reuses the TS-480 level masks (ts480.c:1663-1664, "
               "TS480_LEVEL_SET/GET at ts480.c:43-55, ba5c3640c); nothing shows the "
               "QCX/QDX firmware implements these TS-480 commands, and "
               "KenwoodProtocol+HamlibLevels maps them only for named Kenwood/Flex models",
        "levels": {
            "VOXDELAY": "TS-480 VOX delay",
            "SLOPE_LOW": "TS-480 SL slope table",
            "SLOPE_HIGH": "TS-480 SH slope table",
            "BKIN_DLYMS": "TS-480 break-in delay",
            "METER": "TS-480 RM meter selector (ts480.c:396-415)",
        },
    },
}
NO_STR_CAL = "Warning--backend has get RAWSTR, but not calibration data"


def model_levels(model):
    """(get names, set names, get mask, set mask) for one Hamlib model."""
    out = subprocess.run([RIGCTL, "-m", str(model), "-u"], capture_output=True,
                         text=True, errors="replace", timeout=30, check=True).stdout
    get, set_ = [], []
    for line in out.splitlines():
        key, _, value = line.partition(":")
        if key == "Get level":
            get = re.findall(r"(\w+)\(", value)
        elif key == "Set level":
            set_ = re.findall(r"(\w+)\(", value)
    unknown = sorted(set(get + set_) - BITS.keys())
    if unknown:
        raise SystemExit(f"model {model}: unknown level names {unknown}; update BITS")
    mask = lambda names: sum(1 << BITS[n] for n in set(names))
    get_mask = mask(get)
    if "RAWSTR" in get and "STRENGTH" not in get and NO_STR_CAL not in out:
        get_mask |= 1 << BITS["STRENGTH"]
    return get, set_, get_mask, mask(set_)


def apply_exclusions(radio, get, set_, get_mask, set_mask):
    """Drops the EXCLUDED levels for `radio` from the names and the masks."""
    excluded = EXCLUDED.get(radio, {}).get("levels", {})
    unknown = sorted(set(excluded) - BITS.keys())
    stale = sorted(n for n in excluded if n in BITS and n not in get and n not in set_)
    if unknown or stale:
        raise SystemExit(f"{radio}: exclusions {unknown + stale} are unknown or no longer declared")
    clear = ~sum(1 << BITS[n] for n in excluded)
    return ([n for n in get if n not in excluded], [n for n in set_ if n not in excluded],
            get_mask & clear, set_mask & clear)


def main():
    with open(sys.argv[1]) as f:
        catalog = json.load(f)
    missing = sorted(set(EXCLUDED) - {r["radio"] for r in catalog["radios"]})
    if missing:
        raise SystemExit(f"EXCLUDED names radios not in the catalog: {missing}")
    version = subprocess.run([RIGCTL, "--version"], capture_output=True,
                             text=True, check=True).stdout.strip()
    entries, masks = [], []
    for radio in sorted(catalog["radios"], key=lambda r: r["radio"]):
        get, set_, get_mask, set_mask = apply_exclusions(radio["radio"], *model_levels(radio["model"]))
        gets = sorted({CASES[n] for n in get if n in CASES})
        sets = sorted({CASES[n] for n in set_ if n in CASES})
        if gets or sets:
            entries.append((radio["radio"], gets, sets))
        excluded = sorted(EXCLUDED.get(radio["radio"], {}).get("levels", {}))
        note = f"; excludes {', '.join(excluded)}" if excluded else ""
        masks.append((radio["radio"], f"{radio['model']}{note}", get_mask, set_mask))
    lines = [
        "// Generated by Scripts/generate-hamlib-level-manifest.py from the radio",
        f"// list in {Path(sys.argv[1]).name} and `rigctl -m <model> -u` of",
        f"// {version}.",
        "// Do not edit by hand; regenerate after refreshing the reference build.",
        "//",
        "// Excluded (declared by Hamlib, not served here; left out of both tables):",
    ]
    for name in sorted(EXCLUDED):
        lines += [f"//   {name}:"] + textwrap.wrap(
            EXCLUDED[name]["why"] + ".", 76, initial_indent="//     ", subsequent_indent="//     ")
        for level, sent in sorted(EXCLUDED[name]["levels"].items()):
            lines.append(f"//     - {level}: {sent}")
    lines += [
        "",
        "/// Per-model Hamlib level declarations (has_get_level / has_set_level),",
        "/// keyed by `RadioDefinition.fullName`.",
        "enum HamlibLevelManifest {",
        "    /// The ``HamlibLevel`` cases the model's caps declare readable (`get`)",
        "    /// and settable (`set`).",
        "    static let entries: [String: (get: Set<HamlibLevel>, set: Set<HamlibLevel>)] = [",
    ]
    fmt = lambda xs: "[" + ", ".join("." + x for x in xs) + "]"
    for name, gets, sets in entries:
        lines.append(f'        "{name}": (get: {fmt(gets)}, set: {fmt(sets)}),')
    lines += [
        "    ]",
        "",
        "    /// Every RIG_LEVEL_* bit, as rigctld's dump_state prints them: `get` is",
        "    /// rs->has_get_level, which adds STRENGTH when the caps read RAWSTR",
        "    /// through a str_cal table (src/rig.c:1397-1403); `set` is",
        "    /// has_set_level, less the excluded levels listed at the top of this file.",
        "    /// Every catalog radio mapped to a Hamlib model has a row.",
        "    static let masks: [String: (get: UInt64, set: UInt64)] = [",
    ]
    for name, model, get_mask, set_mask in masks:
        lines.append(f'        "{name}": (get: 0x{get_mask:X}, set: 0x{set_mask:X}),  // {model}')
    lines += ["    ]", "}", ""]
    out = ROOT / "Sources/RigControl/Models/HamlibLevelManifest.swift"
    out.write_text("\n".join(lines))
    print(f"wrote {out}: {len(entries)} level entries, {len(masks)} mask rows")


if __name__ == "__main__":
    main()
