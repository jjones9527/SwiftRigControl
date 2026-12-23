#!/usr/bin/env python3
"""Generate Sources/RigControl/Network/HamlibPowerTable.swift.

rigctld `power2mW` (`2`) and `mW2power` (`4`) depend on each model's TX
range lists and on which backend routine its caps install. For every catalog
radio mapped to a Hamlib model (MODEL_MAP in hamlib-coverage.py) this
records:

- the backend routine, read from the caps source: the `.power2mW = ...`
  field of the `struct rig_caps` whose `RIG_MODEL(...)` macro is the model's
  (`rigctl -l` gives the macro name). No field is the generic
  `rig_power2mW` / `rig_mW2power` (src/rig.c);
- TX range lists #1 to #5 from `rigctl -m <model> -u`: start and end Hz,
  the mode bitmask and the high power in mW;
- whether RX range list #1 is empty. Then `rig_init` copies RX range list
  #2 into the state's TX list (src/rig.c, "if we don't have list1"), and the
  generic routines search those RX ranges, whose power is -1 by convention.
  The RX ranges are recorded for that case.

Mode bits come from include/hamlib/rig.h and the names from src/misc.c
`mode_str`, so the Swift side can parse a request's mode as
`rig_parse_mode` does.

    HAMLIB_BUILD=... python3 Scripts/generate-hamlib-power-table.py

HAMLIB_SRC defaults to ~/Developer/hamlib. Python standard library only.
"""
import importlib.util
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True


def _load(name, filename):
    spec = importlib.util.spec_from_file_location(name, ROOT / "Scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


audit = _load("audit", "hamlib-diff-audit.py")
MODEL_MAP = _load("coverage", "hamlib-coverage.py").MODEL_MAP
SRC = Path(os.environ.get("HAMLIB_SRC", os.path.expanduser("~/Developer/hamlib")))
OUT = ROOT / "Sources/RigControl/Network/HamlibPowerTable.swift"

# Routines we port; anything else is reported and left to the catalog scale.
BACKENDS = {
    None: "generic", "icom_power2mW": "icom", "newcat_power2mW": "newcat",
    "k3_power2mW": "k3", "k4_power2mW": "k4", "ft817_power2mW": "ft817", "ftx1_power2mW": "ftx1",
}


def mode_bits():
    """rig.h `RIG_MODE_X CONSTANT_64BIT_FLAG (n)` and misc.c mode_str names."""
    header = (SRC / "include/hamlib/rig.h").read_text()
    bits = {m: int(n) for m, n in re.findall(r"#define\s+(RIG_MODE_\w+)\s+CONSTANT_64BIT_FLAG\s*\((\d+)\)", header)}
    misc = (SRC / "src/misc.c").read_text()
    table = misc[misc.index("mode_str[]"):]
    table = table[:table.index("};")]
    names = {}
    for macro, name in re.findall(r"\{\s*(RIG_MODE_\w+),\s*\"([^\"]*)\"\s*\}", table):
        if macro in bits:
            names.setdefault(name, bits[macro])
    return names


def macros():
    out = subprocess.run([audit.RIGCTL, "-l"], capture_output=True, text=True, check=True).stdout
    found = {}
    for line in out.splitlines()[1:]:
        parts = line.split()
        if parts and parts[0].isdigit() and parts[-1].startswith("RIG_MODEL_"):
            found[int(parts[0])] = parts[-1]
    return found


def routines():
    """RIG_MODEL_X -> (power2mW routine or None, source file:line)."""
    found = {}
    for path in sorted((SRC / "rigs").rglob("*.c")):
        text = path.read_text(errors="replace")
        starts = [m.start() for m in re.finditer(r"struct\s+rig_caps\s+\w+\s*=\s*\{", text)]
        for index, start in enumerate(starts):
            end = starts[index + 1] if index + 1 < len(starts) else len(text)
            block = text[start:end]
            model = re.search(r"RIG_MODEL\((RIG_MODEL_\w+)\)", block)
            if not model:
                continue
            routine = re.search(r"\.power2mW\s*=\s*(\w+)", block)
            name = routine.group(1) if routine and routine.group(1) != "NULL" else None
            line = text.count("\n", 0, start + (routine.start() if routine else 0)) + 1
            rel = path.relative_to(SRC / "rigs")
            found.setdefault(model.group(1), (name, f"{rel}:{line}"))
    return found


def ranges(out, label, rx):
    """Range list `label` ("TX ranges #1") of `rigctl -u`: (start, end, modes, mW)."""
    lines = out.splitlines()
    head = next((i for i, l in enumerate(lines) if l.startswith(label + " ")), None)
    if head is None:
        return []
    rows = []
    for line in lines[head + 1:]:
        if not line.startswith("\t"):
            break
        match = re.match(r"\t(\d+) Hz - (\d+) Hz", line)
        if match:
            rows.append([int(match.group(1)), int(match.group(2)), [], -1])
        elif line.strip().startswith("Mode list:") and rows:
            rows[-1][2] = line.split(":", 1)[1].split()
        elif line.strip().startswith("Low power:") and rows and not rx:
            hi = re.search(r"High power: ([-\d.e+]+) (W|mW|uW)", line)
            scale = {"W": 1000, "mW": 1, "uW": 0.001}[hi.group(2)]
            rows[-1][3] = int(round(float(hi.group(1)) * scale))
    return rows


def encode(rows, names):
    """`start-end:modemask:mW` per range, space separated (mask in hex)."""
    def mask(modes):
        value = 0
        for mode in modes:
            value |= 1 << names[mode]
        return value
    return " ".join(f"{a}-{b}:{mask(m):x}:{p}" for a, b, m, p in rows)


def main():
    names = mode_bits()
    by_model = macros()
    caps = routines()
    revision = subprocess.run([audit.RIGCTL, "--version"], capture_output=True, text=True).stdout.strip()
    entries, unported = [], []
    for radio in sorted(MODEL_MAP):
        model = MODEL_MAP[radio]
        macro = by_model.get(model)
        routine, where = caps.get(macro, (None, "?"))
        backend = BACKENDS.get(routine)
        if backend is None:
            unported.append((radio, routine))
            continue
        out = subprocess.run([audit.RIGCTL, "-m", str(model), "-u"], capture_output=True,
                             text=True, errors="replace", timeout=30, check=True).stdout
        lists = [ranges(out, f"TX ranges #{n}", rx=False) for n in range(1, 6)]
        rx1 = ranges(out, "RX ranges #1", rx=True)
        rx2 = ranges(out, "RX ranges #2", rx=True) if not rx1 else None
        entries.append((radio, model, backend, where, lists, rx2))
    lines = [
        "// Generated by Scripts/generate-hamlib-power-table.py from",
        f"// {revision}.",
        "// Do not edit by hand; regenerate after pulling Hamlib upstream.",
        "",
        "extension HamlibPowerConversion {",
        "    /// `rig_parse_mode` names (src/misc.c `mode_str`) to `RIG_MODE_*` bit numbers.",
        "    static let modeBits: [String: Int] = [",
    ]
    for name, bit in sorted(names.items(), key=lambda item: (item[1], item[0])):
        lines.append(f'        "{name}": {bit},')
    lines += [
        "    ]",
        "",
        "    /// One tab-separated line per catalog radio: `RadioDefinition.fullName`, Hamlib",
        "    /// model, power2mW backend, TX range lists #1 to #5, RX range list #2 when RX",
        "    /// list #1 is empty (rig_init then uses it as the state's TX list) or `-`, and",
        "    /// the caps source. A range is `start-end:modemask:mW` (mask in hex). Parsed once",
        "    /// by ``models``; kept as text so the table costs the type checker nothing.",
        '    static let source = """',
    ]
    for radio, model, backend, where, lists, rx2 in entries:
        fields = [radio, str(model), backend] + [encode(rows, names) for rows in lists]
        fields += [encode(rx2, names) if rx2 is not None else "-", where]
        lines.append("        " + "\t".join(fields))
    lines += ['        """', "}", ""]
    OUT.write_text("\n".join(lines))
    print(f"wrote {OUT} with {len(entries)} radios")
    for radio, routine in unported:
        print(f"  not ported: {radio} ({routine})")


if __name__ == "__main__":
    main()
