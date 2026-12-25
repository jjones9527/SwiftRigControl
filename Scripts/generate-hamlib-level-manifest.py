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

    python3 Scripts/generate-hamlib-level-manifest.py Documentation/HAMLIB_CATALOG_<date>.json
"""
import json
import os
import re
import subprocess
import sys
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


def main():
    with open(sys.argv[1]) as f:
        catalog = json.load(f)
    version = subprocess.run([RIGCTL, "--version"], capture_output=True,
                             text=True, check=True).stdout.strip()
    entries, masks = [], []
    for radio in sorted(catalog["radios"], key=lambda r: r["radio"]):
        get, set_, get_mask, set_mask = model_levels(radio["model"])
        gets = sorted({CASES[n] for n in get if n in CASES})
        sets = sorted({CASES[n] for n in set_ if n in CASES})
        if gets or sets:
            entries.append((radio["radio"], gets, sets))
        masks.append((radio["radio"], radio["model"], get_mask, set_mask))
    lines = [
        "// Generated by Scripts/generate-hamlib-level-manifest.py from the radio",
        f"// list in {Path(sys.argv[1]).name} and `rigctl -m <model> -u` of",
        f"// {version}.",
        "// Do not edit by hand; regenerate after refreshing the reference build.",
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
        "    /// has_set_level. Every catalog radio mapped to a Hamlib model has a row.",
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
