#!/usr/bin/env python3
"""Compare a parity run's harness JSON with the newest committed baselines.

The scheduled parity workflow (.github/workflows/hamlib-parity.yml) runs the
offline harnesses against a fresh Hamlib build and writes one JSON per
harness into a run directory, named after the harness (`level-diff.json`
for Scripts/hamlib-level-diff.py). This script reads each one, finds the
newest committed baseline of the same kind under Documentation/
(`HAMLIB_LEVELS_<YYYY-MM-DD>.json` for level-diff), and reports:

  changed   rows in both whose verdict differs (MATCH -> DIFF, ...)
  new       rows only in the run
  missing   rows only in the baseline (for example a simulator that no
            longer starts, so its radio's rows were skipped)

A kind with no committed baseline is tallied and reported as such; it never
counts as a difference. The harnesses write different JSON shapes, so rows
are found by walking the document. A row is an object with

  - a string `verdict` or `status`;
  - string `wire` and `values` verdicts (hamlib-smartsdr-diff.py), which
    combine into one; or
  - a label and a `findings` or `differences` list (hamlib-icom-lan-diff.py,
    hamlib-serial-audit.py): MATCH when the list is empty, DIFF otherwise.

A row's key is the chain of labels that leads to it (radio, command, ...),
plus any `initial_*` fixture state, so one command measured from several
starting states keeps a distinct key per state.

    Scripts/hamlib-parity-compare.py --run-dir parity-run \\
        --markdown summary.md --json compare.json

Exits 0 whatever the verdicts are; verdict changes are findings, not
failures. Exits 2 when a run JSON cannot be read.
"""

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Run kind (harness file name without `hamlib-` and `.py`) -> baseline name
# stem in Documentation/. Kinds not listed here have no committed baseline
# naming convention yet; they are reported with their tally only.
BASELINES = {
    "level-diff": "HAMLIB_LEVELS",
    "parameter-diff": "HAMLIB_PARAMETERS_GET",   # the harness runs P then p
    "bridge-diff": "HAMLIB_BRIDGE_DIFF",
    "bridge-connection-diff": "HAMLIB_BRIDGE_CONNECTION",
    "icom-lan-diff": "HAMLIB_ICOM_LAN",
    "trusdx-diff": "HAMLIB_TRUSDX_DIFF",
    "receiver-diff": "HAMLIB_RECEIVER_DIFF",
    "split-diff": "HAMLIB_SPLIT_DIFF",
    "kenwood-antenna-diff": "HAMLIB_KENWOOD_ANTENNA",
    "yaesu-antenna-diff": "HAMLIB_YAESU_ANTENNA",
    "smartsdr-diff": "HAMLIB_SMARTSDR_DIFF",
    "serial-audit": "HAMLIB_SERIAL_AUDIT",
    "diff-audit": "HAMLIB_DIFF_AUDIT_ROWS",          # hamlib-diff-audit.py --rows-json
}

# Fields that name a row or a group of rows, in the order they are joined.
LABELS = ("radio", "slice", "scenario", "case", "command", "name")
VERDICT_KEYS = ("verdict", "status")
# Markdown lists at most this many rows per category per kind.
LIST_LIMIT = 40


def verdict_of(node):
    """The verdict of a row object, or None if the object is not a row."""
    for key in VERDICT_KEYS:
        if isinstance(node.get(key), str):
            return node[key]
    wire, values = node.get("wire"), node.get("values")
    if isinstance(wire, str) and isinstance(values, str):
        return wire if wire == values else f"wire {wire} / values {values}"
    if any(k in node for k in LABELS):
        for key in ("findings", "differences"):
            if isinstance(node.get(key), list):
                return "MATCH" if not node[key] else "DIFF"
    return None


def label_of(node, index):
    if isinstance(node, dict):
        parts = [str(node[k]) for k in LABELS if isinstance(node.get(k), (str, int))]
        state = [f"{k}={json.dumps(node[k], sort_keys=True)}" for k in sorted(node) if k.startswith("initial_")]
        if parts:
            return " / ".join(parts) + (f" [{', '.join(state)}]" if state else "")
    return f"#{index}"


def extract_rows(data):
    """{row key: verdict} for every row in a harness document."""
    rows = {}

    def add(path, verdict):
        key = " | ".join(path) or "(root)"
        unique, n = key, 2
        while unique in rows:
            unique, n = f"{key} #{n}", n + 1
        rows[unique] = verdict

    def walk(node, path):
        if isinstance(node, dict):
            verdict = verdict_of(node)
            if verdict is not None:
                add(path, verdict)
                return
            for key, child in node.items():
                if isinstance(child, (dict, list)):
                    # Containers named like "results" add nothing to the key;
                    # a dict keyed by radio or command does.
                    walk(child, path if key in ("results", "radios", "rows", "slices") else path + [key])
        elif isinstance(node, list):
            for index, child in enumerate(node):
                walk(child, path + [label_of(child, index)])

    walk(data, [])
    return rows


def compare(baseline, run):
    """(changed, new, missing): changed is [(key, before, after)]."""
    changed = [(k, baseline[k], run[k]) for k in run if k in baseline and baseline[k] != run[k]]
    new = [k for k in run if k not in baseline]
    missing = [k for k in baseline if k not in run]
    return changed, new, missing


def tally(rows):
    counts = {}
    for verdict in rows.values():
        counts[verdict] = counts.get(verdict, 0) + 1
    return dict(sorted(counts.items()))


def committed_files(directory):
    """Names of files under `directory` that git tracks, else every file."""
    result = subprocess.run(["git", "-C", str(directory), "ls-files", "--", "."],
                            capture_output=True, text=True)
    if result.returncode == 0:
        return [Path(line).name for line in result.stdout.splitlines() if "/" not in line]
    return [p.name for p in Path(directory).iterdir() if p.is_file()]


def newest_baseline(kind, names):
    """The newest `<stem>_<YYYY-MM-DD>.json` for `kind`, or None."""
    stem = BASELINES.get(kind)
    if not stem:
        return None
    pattern = re.compile(rf"^{re.escape(stem)}_(\d{{4}}-\d{{2}}-\d{{2}})\.json$")
    dated = sorted((m[1], name) for name in names if (m := pattern.match(name)))
    return dated[-1][1] if dated else None


def compare_run(run_dir, baseline_dir, names=None):
    """One report entry per `<kind>.json` in run_dir, sorted by kind."""
    names = committed_files(baseline_dir) if names is None else names
    report = []
    for path in sorted(Path(run_dir).glob("*.json")):
        kind = path.stem
        try:
            run_rows = extract_rows(json.loads(path.read_text()))
        except (OSError, ValueError) as error:
            raise SystemExit(f"cannot read {path}: {error}") from error
        entry = {"kind": kind, "rows": len(run_rows), "tally": tally(run_rows), "baseline": None,
                 "changed": [], "new": [], "missing": []}
        baseline = newest_baseline(kind, names)
        if baseline:
            base_rows = extract_rows(json.loads((Path(baseline_dir) / baseline).read_text()))
            changed, new, missing = compare(base_rows, run_rows)
            entry.update(baseline=baseline, baseline_tally=tally(base_rows),
                         changed=[{"row": k, "baseline": b, "run": r} for k, b, r in changed],
                         new=[{"row": k, "run": run_rows[k]} for k in new],
                         missing=[{"row": k, "baseline": base_rows[k]} for k in missing])
        report.append(entry)
    return report


def differences(report):
    return sum(len(e["changed"]) + len(e["new"]) + len(e["missing"]) for e in report)


def fmt_tally(counts):
    return ", ".join(f"{v} {k}" for k, v in counts.items()) or "no rows"


def cell(text):
    return str(text).replace("|", "\\|").replace("\n", " ")


def markdown(report):
    lines = ["| Harness | Baseline | Rows | Changed | New | Missing | Verdicts |",
             "| --- | --- | ---: | ---: | ---: | ---: | --- |"]
    for e in report:
        if e["baseline"]:
            counts = [len(e["changed"]), len(e["new"]), len(e["missing"])]
            base = f"`{e['baseline']}`"
        else:
            counts, base = ["–"] * 3, "none committed"
        lines.append(f"| {e['kind']} | {base} | {e['rows']} | " + " | ".join(map(str, counts))
                     + f" | {fmt_tally(e['tally'])} |")
    lines.append("")
    without = [e["kind"] for e in report if not e["baseline"]]
    if without:
        lines += [f"No committed baseline for: {', '.join(without)}. Commit one under "
                  "`Documentation/` to start comparing.", ""]
    for e in report:
        if not (e["changed"] or e["new"] or e["missing"]):
            continue
        lines.append(f"#### {e['kind']} vs `{e['baseline']}`")
        lines.append("")
        sections = [("Changed", [f"`{cell(c['row'])}`: {c['baseline']} → {c['run']}" for c in e["changed"]]),
                    ("New", [f"`{cell(n['row'])}`: {n['run']}" for n in e["new"]]),
                    ("Missing", [f"`{cell(m['row'])}`: was {m['baseline']}" for m in e["missing"]])]
        for title, items in sections:
            if not items:
                continue
            lines.append(f"{title} ({len(items)}):")
            lines += [f"- {item}" for item in items[:LIST_LIMIT]]
            if len(items) > LIST_LIMIT:
                lines.append(f"- … and {len(items) - LIST_LIMIT} more (see the JSON artifact)")
            lines.append("")
    total = differences(report)
    lines.append(f"**{total} row(s) differ from the committed baselines.**" if total
                 else "**No verdict changed against the committed baselines.**")
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--run-dir", required=True, help="directory of <kind>.json harness outputs")
    parser.add_argument("--baseline-dir", default=str(ROOT / "Documentation"))
    parser.add_argument("--markdown", help="write the markdown report here")
    parser.add_argument("--json", help="write the machine-readable report here")
    args = parser.parse_args(argv)
    try:
        report = compare_run(args.run_dir, args.baseline_dir)
    except SystemExit as error:
        print(error, file=sys.stderr)
        return 2
    text = markdown(report)
    if args.markdown:
        Path(args.markdown).write_text(text)
    if args.json:
        Path(args.json).write_text(json.dumps({"differences": differences(report), "kinds": report},
                                              indent=1) + "\n")
    sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
