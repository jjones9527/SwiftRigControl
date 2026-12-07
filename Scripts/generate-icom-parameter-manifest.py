#!/usr/bin/env python3
"""Generate Sources/RigControl/Protocols/Icom/IcomParameterManifest.swift.

Reads each Icom backend's `extcmds` table (the CMD_PARAM_TYPE_PARM rows) and
the model's `.has_get_parm` / `.has_set_parm` masks from ~/Developer/hamlib,
and records the CI-V address of each Hamlib parameter per IcomRadioModel.
A parameter is exposed only when Hamlib's mask also declares it (as
rig_get_parm / rig_set_parm check), so rows that exist in extcmds but not in
the mask (for example the IC-7000's APO) are skipped.

Two backends code parameters in their own set_parm / get_parm instead of
extcmds (OWN_TARGETS below); their addresses are transcribed here and checked
against the same masks.

Usage: python3 Scripts/generate-icom-parameter-manifest.py
Skipped on purpose: ANN (Hamlib sends the raw enum value, which does not match
the CI-V 13 00/01/02 announce selectors) and BANDSELECT (string result).
"""
import os, re, subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HAMLIB = Path(os.path.expanduser(os.environ.get("HAMLIB_SRC", "~/Developer/hamlib")))
ICOM = HAMLIB / "rigs" / "icom"

# (file, extcmds array, caps struct, [IcomRadioModel cases])
TARGETS = [
    ("ic7000.c", "ic7000_extcmds", "ic7000_caps", ["ic7000"]),
    ("ic705.c", "ic705_extcmds", "ic705_caps", ["ic705"]),
    ("ic7100.c", "ic7100_extcmds", "ic7100_caps", ["ic7100"]),
    ("ic7300.c", "ic7300_extcmds", "ic7300_caps", ["ic7300"]),
    ("ic7300.c", "ic7300mk2_extcmds", "ic7300mk2_caps", ["ic7300mk2"]),
    ("ic7410.c", "ic7410_extcmds", "ic7410_caps", ["ic7410"]),
    ("ic756.c", "ic756pro_cmdparms", "ic756pro3_caps", ["ic756proIII"]),
    ("ic7600.c", "ic7600_extcmds", "ic7600_caps", ["ic7600"]),
    ("ic7610.c", "ic7610_extcmds", "ic7610_caps", ["ic7610"]),
    ("ic7760.c", "ic7760_extcmds", "ic7760_caps", ["ic7760"]),
    ("ic785x.c", "ic785x_extcmds", "ic785x_caps", ["ic7850", "ic7851"]),
    ("ic905.c", "ic905_extcmds", "ic905_caps", ["ic905"]),
    ("ic9100.c", "ic9100_extcmds", "ic9100_caps", ["ic9100"]),
    ("ic9700.c", "ic9700_extcmds", "ic9700_caps", ["ic9700"]),
    ("icr8600.c", "icr8600_extcmds", "icr8600_caps", ["icr8600"]),
]
# Clock tables (icom_clock_cmds): (file, caps struct, [IcomRadioModel cases]).
# A model is listed only if its caps also set `.set_clock = icom_set_clock`.
CLOCK_TARGETS = [
    ("ic705.c", "ic705_caps", ["ic705"]), ("ic7100.c", "ic7100_caps", ["ic7100"]),
    ("ic7300.c", "ic7300_caps", ["ic7300"]), ("ic7300.c", "ic7300mk2_caps", ["ic7300mk2"]),
    ("ic7600.c", "ic7600_caps", ["ic7600"]), ("ic7610.c", "ic7610_caps", ["ic7610"]),
    ("ic7700.c", "ic7700_caps", ["ic7700"]), ("ic7760.c", "ic7760_caps", ["ic7760"]),
    ("ic7800.c", "ic7800_caps", ["ic7800"]), ("ic785x.c", "ic785x_caps", ["ic7850", "ic7851"]),
    ("ic905.c", "ic905_caps", ["ic905"]), ("ic9700.c", "ic9700_caps", ["ic9700"]),
]
# Backends with their own set_parm / get_parm: (file, caps struct, [IcomRadioModel
# cases], rows of (parameter, command, subcommand, extension, kind, length)).
OWN_TARGETS = [
    # ic746.c:347 S_MEM_BKLIT 0x502, S_MEM_BEEP 0x506 (sent as 05 02 / 05 06).
    # Hamlib has one model for the IC-746PRO and IC-7400. Its setter sends an
    # uninitialised byte in front of the value; the layout here is the getter's.
    ("ic746.c", "ic746pro_caps", ["ic746pro", "ic7400"], [
        ("BACKLIGHT", 0x1A, 0x05, [0x02], "level", 2),
        ("BEEP", 0x1A, 0x05, [0x06], "bool", 1),
    ]),
    # icr75.c:440-640, 1A 02 plus the S_PRM_* number (icom_defs.h:535-541).
    ("icr75.c", "icr75_caps", ["icr75"], [
        ("APO", 0x1A, 0x02, [0x33], "minutes", 2),
        ("BACKLIGHT", 0x1A, 0x02, [0x21], "level", 2),
        ("BEEP", 0x1A, 0x02, [0x02], "bool", 1),
        ("TIME", 0x1A, 0x02, [0x27], "time", 3),
    ]),
]
PARMS = {
    "BACKLIGHT": "backlight", "BEEP": "beep", "KEYLIGHT": "keyLight",
    "SCREENSAVER": "screensaver", "TIME": "time", "AFIF": "afif",
    "AFIF_LAN": "afifLAN", "AFIF_WLAN": "afifWLAN", "AFIF_ACC": "afifACC",
    "KEYERTYPE": "keyerType",
}
TYPES = {"CMD_DAT_BOL": "bool", "CMD_DAT_INT": "integer", "CMD_DAT_LVL": "level", "CMD_DAT_TIM": "time"}


def mask_names(text, expr):
    """Resolve a mask expression to RIG_PARM names, following #defines."""
    expr = expr.strip()
    m = re.fullmatch(r"RIG_PARM_SET\((.*)\)", expr)
    if m:
        return mask_names(text, m.group(1)) - {"BAT"}
    if expr == "RIG_PARM_NONE":
        return set()
    if re.fullmatch(r"\w+", expr) and not expr.startswith("RIG_PARM_"):
        d = re.search(r"^#define\s+%s\s+\((.*)\)\s*$" % re.escape(expr), text, re.M)
        if not d:
            raise SystemExit("unresolved mask " + expr)
        return mask_names(text, d.group(1))
    return set(re.findall(r"RIG_PARM_(\w+)", expr))


def caps_block(text, caps):
    i = text.index("struct rig_caps %s =" % caps)
    return text[i:i + 30000]


_DEFS = (ICOM / "icom_defs.h").read_text()


def define(name):
    """Numeric value of an icom_defs.h `#define NAME 0xNN`."""
    m = re.search(r"^#define\s+%s\s+(0x[0-9A-Fa-f]+|\d+)" % re.escape(name), _DEFS, re.M)
    if not m:
        raise SystemExit("unresolved define " + name)
    return int(m.group(1), 0)


def main():
    out = {}
    for fname, array, caps, models in TARGETS:
        text = (ICOM / fname).read_text()
        block = caps_block(text, caps)
        get_m = mask_names(text, re.search(r"\.has_get_parm\s*=\s*([^,]+),", block).group(1))
        set_m = mask_names(text, re.search(r"\.has_set_parm\s*=\s*(.+?),\s*(?:/\*.*)?\n", block).group(1))
        arr = re.search(r"cmdparams %s\[\]\s*=\s*\{(.*?)\n\};" % array, text, re.S).group(1)
        rows = []
        for m in re.finditer(r"\{\s*\{\.s\s*=\s*RIG_PARM_(\w+)\}\s*,\s*CMD_PARAM_TYPE_PARM\s*,\s*(\w+)\s*,\s*(\w+)\s*,\s*(\w+)\s*,\s*(\d+)\s*,\s*\{([^}]*)\}\s*,\s*(\w+)\s*,\s*(\d+)\s*\}", arr):
            name, cmd, sub, mod, sublen, ext, dat, dlen = m.groups()
            if name not in PARMS or dat not in TYPES:
                continue
            ext_b = [int(x, 16) for x in ext.split(",")][:int(sublen)]
            subv, cmdv = define(sub), define(cmd)
            rd = mod in ("SC_MOD_RW", "SC_MOD_RD") and name in get_m
            wr = mod in ("SC_MOD_RW", "SC_MOD_WR") and name in set_m
            if rd or wr:
                rows.append((PARMS[name], cmdv, subv, ext_b, TYPES[dat], int(dlen), rd, wr))
        for model in models:
            out[model] = rows
    for fname, caps, models, entries in OWN_TARGETS:
        text = (ICOM / fname).read_text()
        block = caps_block(text, caps)
        get_m = mask_names(text, re.search(r"\.has_get_parm\s*=\s*([^,]+),", block).group(1))
        set_m = mask_names(text, re.search(r"\.has_set_parm\s*=\s*(.+?),\s*(?:/\*.*)?\n", block).group(1))
        names = dict(PARMS, APO="autoPowerOff")
        rows = [(names[name], cmd, sub, ext, kind, length, name in get_m, name in set_m)
                for name, cmd, sub, ext, kind, length in entries if name in get_m | set_m]
        for model in models:
            out[model] = rows
    clocks = {}
    for fname, caps, models in CLOCK_TARGETS:
        text = (ICOM / fname).read_text()
        block = caps_block(text, caps)
        if not re.search(r"\.set_clock\s*=\s*icom_set_clock", block) or not re.search(r"\.get_clock\s*=\s*icom_get_clock", block):
            continue
        priv = re.search(r"\.priv\s*=\s*\(void \*\)\s*&\s*(\w+)", block).group(1)
        pi = text.index("icom_priv_caps %s" % priv)
        tbl = re.search(r"\.clock_cmds\s*=\s*&(\w+)", text[pi:pi + 6000]).group(1)
        body = re.search(r"icom_clock_cmds %s\s*=\s*\{(.*?)\};" % tbl, text, re.S).group(1)
        get = lambda k: [int(x, 16) for x in re.search(r"\.%s\s*=\s*\{([^}]*)\}" % k, body).group(1).split(",")]
        for m in models:
            clocks[m] = (get("date_cmds"), get("time_cmds"), get("offset_cmds"))
    lines = [
        "// Generated by Scripts/generate-icom-parameter-manifest.py from Hamlib",
        "// " + subprocess.run(["git", "-C", str(HAMLIB), "rev-parse", "--short=8", "HEAD"], capture_output=True, text=True).stdout.strip() + " (rigs/icom extcmds + has_get_parm/has_set_parm).",
        "// Do not edit by hand; regenerate after a Hamlib update.",
        "",
        "/// Hamlib parameter addresses (`CMD_PARAM_TYPE_PARM` rows of each Icom",
        "/// backend's `extcmds`, or the IC-746PRO and IC-R75's own functions)",
        "/// restricted to the parameters its masks declare.",
        "enum IcomParameterManifest {",
        "    struct Entry: Sendable {",
        "        enum Kind: Sendable { case bool, integer, level, time, minutes }",
        "        let parameter: HamlibParameter",
        "        let command: UInt8",
        "        let subcommand: UInt8",
        "        let ext: [UInt8]",
        "        let kind: Kind",
        "        let length: Int",
        "        let readable: Bool",
        "        let writable: Bool",
        "    }",
        "",
        "    static func entries(for model: IcomRadioModel) -> [Entry] {",
        "        switch model {",
    ]
    for model, rows in sorted(out.items()):
        if not rows:
            continue
        lines.append(f"        case .{model}: return [")
        for p, c, s, e, k, l, rd, wr in rows:
            eb = ", ".join(f"0x{b:02X}" for b in e)
            lines.append(f"            Entry(parameter: .{p}, command: 0x{c:02X}, subcommand: 0x{s:02X}, ext: [{eb}], kind: .{k}, length: {l}, readable: {str(rd).lower()}, writable: {str(wr).lower()}),")
        lines.append("        ]")
    lines += ["        default: return []", "        }", "    }", "",
              "    /// Date, time and UTC-offset `1A 05` menu addresses (`icom_clock_cmds`) for",
              "    /// models whose Hamlib backend sets `icom_set_clock` / `icom_get_clock`.",
              "    static func clockAddresses(for model: IcomRadioModel) -> (date: [UInt8], time: [UInt8], offset: [UInt8])? {",
              "        switch model {"]
    for m, (d, t, o) in sorted(clocks.items()):
        f = lambda xs: "[" + ", ".join(f"0x{b:02X}" for b in xs) + "]"
        lines.append(f"        case .{m}: return (date: {f(d)}, time: {f(t)}, offset: {f(o)})")
    lines += ["        default: return nil", "        }", "    }", "}", ""]
    dest = ROOT / "Sources/RigControl/Protocols/Icom/IcomParameterManifest.swift"
    dest.write_text("\n".join(lines))
    print(f"wrote {dest}: " + ", ".join(f"{m}={len(r)}" for m, r in sorted(out.items())))


if __name__ == "__main__":
    main()
