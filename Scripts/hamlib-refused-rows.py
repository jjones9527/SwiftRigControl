#!/usr/bin/env python3
"""Ask Hamlib to do each operation SwiftRigControl refuses.

Takes the `no` rows of a `hamlib-coverage.py --directions --json` capture and
runs the same command through `rigctl` for the same model, against the same
fake radio (ACK for CI-V and text, echo for CR protocols). Each row is then:

  hamlib-refuses   rigctl wrote nothing for the command and reported an error.
                   Hamlib advertises the operation but has no path for it.
  hamlib-local     rigctl answered without writing (cached or emulated).
  hamlib-fails     rigctl sent frames (usually reads) and then reported an
                   error against the fake. Not proof of a working path.
  hamlib-writes    rigctl sent frames and reported success. A real difference:
                   it needs a disposition (DISPOSITIONS below).

The fake radio only ACKs, so a backend that must read a real reply before it
writes can look like it has no path. Rows it writes for are exact; rows it
refuses or fails are "no path against this fake".

    HAMLIB_BUILD=$HOME/Developer/hamlib-build python3 Scripts/hamlib-refused-rows.py \\
        --coverage coverage.json --json Documentation/HAMLIB_REFUSED_ROWS_<date>.json

Exits non-zero if a hamlib-writes row has no disposition.
"""
import argparse
import collections
import concurrent.futures
import importlib.util
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("coverage", os.path.join(HERE, "hamlib-coverage.py"))
coverage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(coverage)
audit = coverage.audit

# (category regex, item regex, radio regex, disposition, reason). First match wins.
# Kinds: fixed, deferred (a recorded plan decision), api-decision (needs new public
# API the owner has not approved), port (Hamlib source is enough; scheduled),
# needs-manual, needs-radio, intentional. Measured 2026-12-07 against 8fbfedd.
FT817_FAMILY = r"FT-8(17|18|57|57D|97|97D)$"
DISPOSITIONS = [
    (r"func(_get)?", r"TRANSCEIVE", r"", "fixed", "RigFunction.civTransceive, 1A 05 menu per model (2026-12-07)"),
    (r"func(_get)?", r"SCOPE", r"IC-910H", "fixed", "1A 08 band scope (2026-12-07)"),
    (r"func(_get)?|level(_get)?", r"SPECTRUM.*", r"", "deferred", "scope streaming is Phase 6 (plan decision 3)"),
    (r"param_(set|get)", r"ANN|BANDSELECT|APO", r"", "deferred", "Milestone 4 close-out: string/enum parameter API first"),
    (r"level(_get)?", r"BAND_SELECT", r"", "deferred", "Milestone 4 close-out: BANDSELECT"),
    (r"param_(set|get)", r"TIME", r"TH-D72", "deferred", "TH-D72 TIME reply layout unknown (Milestone 4)"),
    (r"level(_get)?", r"ATT|PREAMP", r"FT-857", "deferred", "per-band EEPROM bytes (ft857.c:526-557); EEPROM writes deferred"),
    (r"mode", r"RTTY", r"FT-81[78]$", "deferred", "Hamlib writes the DIG MODE EEPROM byte; EEPROM writes deferred"),
    (r"mode", r"PSK|PSKR|AMS|SAM|SAL|SAH|DCR|DPMR|NXDN-N|NXDN-VN|P25|[LU]SBD[123]|AM-D|FMN|SPEC|PKT[LU]SB",
     r"", "api-decision", "no Mode case; adding Mode cases needs the owner's decision"),
    (r"mode", r"RTTY", r"FT-8(57|97)", "intentional", "DIG is exposed as a data mode; the RTTY/PSK choice is a menu setting"),
    (r"mode", r"WFM", r"", "intentional", "Hamlib sends the FM code; WFM is receive-only broadcast"),
    (r"core(_get)?", r"(set|get)_(split_vfo|split_freq|split_mode|rit|powerstat)", FT817_FAMILY, "port",
     "ft817.c/ft857.c/ft897.c split (02/82), clarifier (F5) and power (0F/8F); split read needs EEPROM"),
    (r"func(_get)?", r"RIT", FT817_FAMILY, "port", "clarifier on/off 05/85 (ft817.c ncmd)"),
    (r"core(_get)?", r"(set|get)_split_(vfo|freq|mode)", r"FT-100|FT-891", "port", "ft100.c/ft891.c split routines"),
    (r"core(_get)?", r"(set|get)_(split_vfo|split_freq|split_mode)", r"IC-2730|TM-D710", "needs-manual",
     "FM mobile: Hamlib uses its generic split; the radio's split support is unconfirmed"),
    (r"core(_get)?", r"(set|get)_(rit|xit)", r"Orion", "port", "tt565.c *RMR/*RMX"),
    (r"core(_get)?|mode|level(_get)?", r".*", r"Jupiter", "port", "tt538.c native commands"),
    (r"core(_get)?", r"set_vfo", r"uSDX", "intentional", "Hamlib only reads IF and changes nothing; the uSDX has no FR"),
    (r"core(_get)?", r"get_ant", r"IC-7100", "intentional", "IC-7100 has no 0x12 antenna command; Hamlib's read is rejected"),
    (r"core(_get)?", r"(set|get)_ctcss_(tone|sql)", r"IC-7200", "intentional", "IC-7200 has no FM mode"),
    (r"level(_get)?", r"IF", r"IC-7100$", "intentional",
     "no 14 04 in the IC-7100 CI-V manual and the radio NAKs it (bench 2026-12-25); Hamlib declares "
     "RIG_LEVEL_IF (ic7100.c:71 at ba5c3640c); supportsIFShift is false"),
    (r"level", r"METER", r"FTX-1$", "intentional",
     "every RIG_METER value is implemented with Hamlib's MS read-modify-write; the harness's "
     "`L METER 0.5` is meter 0 (RIG_METER_NONE), which ftx1_meter_to_cat's default maps to PO "
     "(ftx1_audio.c:1412 at ba5c3640c) and newcat rejects (newcat.c:4441); we reject it before I/O"),
    (r"core(_get)?", r"get_ts", r"IC-718", "needs-manual", "0x10 read on the IC-718"),
    (r"func(_get)?", r"AFLT|ANL", r"IC-R6|IC-R30", "needs-manual", "1A 00 writes memory contents on other Icoms"),
    (r"func(_get)?", r"SCOPE", r"IC-9100", "needs-manual", "27 10 on the IC-9100"),
    (r"func(_get)?", r"SBKIN|FBKIN", r"IC-706|IC-F8101", "needs-manual", "16 47 break-in; claiming it would also claim keyer levels"),
    (r"func(_get)?", r"TBURST", r"", "needs-radio", "keys the transmitter (TT)"),
    (r"func(_get)?", r"DUAL_WATCH", r"FTX-1", "port", "ftx1 FR command"),
    (r"func(_get)?", r"TUNER|LOCK", r"FT-920", "port", "ft920.c binary func commands"),
    (r"func(_get)?|level(_get)?", r"MUTE|SQL|RFPOWER|BKIN_DLYMS", r"PowerSDR|Thetis|SDR-Console", "port",
     "ZZ/TS-2000 commands from the Hamlib SDR backends"),
    (r"level(_get)?", r"SQL", r"TH-D72", "intentional", "Hamlib's setter sends the power command (PC); read-only here"),
    (r"level(_get)?", r"CWPITCH|IF", r"IC-R8600|TS-450S|TS-850S|RX-320", "needs-manual", "pitch/IF command on this model"),
    (r"meter", r"RF", r"Eagle", "port", "tt599 ?RMG"),
]


def disposition(row):
    for category, item, radio, kind, reason in DISPOSITIONS:
        if (re.fullmatch(category, row["category"]) and re.fullmatch(item, row["item"])
                and re.search(radio, row["radio"])):
            return kind, reason
    return None, None


def probe(radio_row):
    """Classify one radio's refused rows."""
    name, protocol, model = radio_row["radio"], radio_row["protocol"], radio_row["model"]
    refused = {(category, item) for category, item, verdict, _ in radio_row["items"] if verdict == "no"}
    if not refused:
        return []
    framing = coverage.FRAMING.get(protocol, "text")
    plan = coverage.items(coverage.hamlib_caps(model), directions=True)
    radio = coverage.Radio(framing, coverage.REPLIES.get(protocol))
    radio.start()
    rows = []
    try:
        for category, item, commands in plan:
            if (category, item) not in refused or commands is None:
                continue
            command, frames, error = commands[0], [], None
            for command in commands:
                radio.set_label(command)
                result = audit.run_hamlib(model, radio.port, command)
                frames = [f for f in audit.frames(result["exchanges"], framing) if f != "ID;"]
                error = result["error"]
                if frames or not error:
                    break
            if frames:
                verdict = "hamlib-fails" if error else "hamlib-writes"
            else:
                verdict = "hamlib-refuses" if error else "hamlib-local"
            rows.append({"radio": name, "model": model, "category": category, "item": item,
                         "command": command, "verdict": verdict, "frames": frames[:4],
                         "error": (error or "")[:80]})
    finally:
        radio.stop()
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--coverage", required=True, help="hamlib-coverage.py --directions --json output")
    parser.add_argument("--json")
    parser.add_argument("--jobs", type=int, default=8)
    args = parser.parse_args()

    with open(args.coverage) as f:
        table = json.load(f)
    rows = []
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for found in pool.map(probe, table):
            rows += found
    for row in rows:
        if row["verdict"] == "hamlib-writes":
            row["disposition"], row["reason"] = disposition(row)

    sha, version = audit.reference_revision()
    counts = collections.Counter(r["verdict"] for r in rows)
    kinds = collections.Counter(r["disposition"] or "UNSET" for r in rows if r["verdict"] == "hamlib-writes")
    print(f"{len(rows)} refused rows against {sha}: {dict(counts)}")
    print(f"hamlib-writes dispositions: {dict(kinds)}")
    unset = collections.defaultdict(list)
    for row in rows:
        if row["verdict"] == "hamlib-writes" and not row["disposition"]:
            unset[(row["category"], row["item"])].append(row)
    for (category, item), group in sorted(unset.items()):
        names = ", ".join(r["radio"] for r in group[:6])
        print(f"  UNSET {category} {item} ({len(group)}): {names}\n"
              f"        {group[0]['command']} -> {group[0]['frames'][:3]} {group[0]['error']}")
    if args.json:
        with open(args.json, "w") as f:
            json.dump({"hamlib": version, "rows": rows}, f, indent=1)
    return 1 if unset else 0


if __name__ == "__main__":
    sys.exit(main())
