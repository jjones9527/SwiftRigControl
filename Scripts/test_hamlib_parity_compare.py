#!/usr/bin/env python3
"""Offline checks for hamlib-parity-compare.py (no Hamlib build needed)."""
import importlib.util
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("parity_compare", Path(__file__).with_name("hamlib-parity-compare.py"))
compare = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compare)


def levels(**cells):
    """A hamlib-level-diff.py document: {radio: {command: verdict}}."""
    return {"hamlib": "rigctl SHA=abc", "results": {
        radio: {cmd: {"verdict": v, "hamlib": [], "ours": []} for cmd, v in rows.items()}
        for radio, rows in cells.items()}}


class ExtractRowsTests(unittest.TestCase):
    def test_nested_dict_shape_keys_on_radio_and_command(self):
        rows = compare.extract_rows(levels(**{"Icom IC-705": {"L APF 0.5": "MATCH", "L IF 0": "DIFF"}}))
        self.assertEqual(rows, {"Icom IC-705 | L APF 0.5": "MATCH", "Icom IC-705 | L IF 0": "DIFF"})

    def test_list_shape_keys_on_command(self):
        doc = {"reference": "x", "results": [{"command": "f", "verdict": "MATCH"},
                                             {"command": "+f", "verdict": "CAPABILITY"}]}
        self.assertEqual(compare.extract_rows(doc), {"f": "MATCH", "+f": "CAPABILITY"})

    def test_top_level_list(self):
        doc = [{"command": "f", "verdict": "MATCH"}, {"command": "M LSB 0", "verdict": "BOTH-REFUSE"}]
        self.assertEqual(compare.extract_rows(doc), {"f": "MATCH", "M LSB 0": "BOTH-REFUSE"})

    def test_radio_list_with_status_rows(self):
        doc = {"radios": [{"radio": "Icom IC-7300", "results": [{"command": "N 5000", "status": "SET-MATCH"}]}]}
        self.assertEqual(compare.extract_rows(doc), {"Icom IC-7300 | N 5000": "SET-MATCH"})

    def test_icom_lan_findings_become_verdicts(self):
        doc = {"sha": "abc", "results": [
            {"scenario": "connect", "findings": [], "shape": {"control": {"kinds": ["login"]}}},
            {"scenario": "wrong password", "findings": [{"role": "control", "what": "packet sequence"}]}]}
        self.assertEqual(compare.extract_rows(doc), {"connect": "MATCH", "wrong password": "DIFF"})

    def test_smartsdr_wire_and_value_verdicts_combine(self):
        doc = {"slices": [{"radio": "Slice A", "model": 23005, "rows": [
            {"command": "f", "wire": "MATCH", "values": "MATCH"},
            {"command": "m", "wire": "MATCH", "values": "DIFF"}]}]}
        self.assertEqual(compare.extract_rows(doc),
                         {"Slice A | f": "MATCH", "Slice A | m": "wire MATCH / values DIFF"})

    def test_serial_audit_differences_become_verdicts(self):
        doc = {"radios": [{"radio": "K2", "differences": []}, {"radio": "IC-7760", "differences": ["baud"]}]}
        self.assertEqual(compare.extract_rows(doc), {"K2": "MATCH", "IC-7760": "DIFF"})

    def test_fixture_state_keeps_rows_apart(self):
        doc = {"results": [
            {"radio": "TS-480", "model": 2028, "command": "s", "initial_split": 0, "status": "MATCH"},
            {"radio": "TS-480", "model": 2028, "command": "s", "initial_split": 1, "status": "DIFF"}]}
        self.assertEqual(compare.extract_rows(doc), {"TS-480 / s [initial_split=0]": "MATCH",
                                                     "TS-480 / s [initial_split=1]": "DIFF"})

    def test_duplicate_keys_are_numbered_not_dropped(self):
        doc = [{"command": "f", "verdict": "MATCH"}, {"command": "f", "verdict": "DIFF"}]
        self.assertEqual(compare.extract_rows(doc), {"f": "MATCH", "f #2": "DIFF"})

    def test_unlabelled_list_items_use_their_index(self):
        self.assertEqual(compare.extract_rows([{"verdict": "MATCH"}]), {"#0": "MATCH"})


class CompareTests(unittest.TestCase):
    def test_changed_new_and_missing(self):
        changed, new, missing = compare.compare({"a": "MATCH", "b": "MATCH", "c": "DIFF"},
                                                {"a": "MATCH", "b": "DIFF", "d": "MATCH"})
        self.assertEqual(changed, [("b", "MATCH", "DIFF")])
        self.assertEqual(new, ["d"])
        self.assertEqual(missing, ["c"])

    def test_newest_baseline_by_date_and_exact_stem(self):
        names = ["HAMLIB_LEVELS_2026-12-02.json", "HAMLIB_LEVELS_2026-12-07.json",
                 "HAMLIB_LEVELS_2026-12-07.md", "HAMLIB_LEVELS_EXTRA_2026-12-09.json"]
        self.assertEqual(compare.newest_baseline("level-diff", names), "HAMLIB_LEVELS_2026-12-07.json")

    def test_parameter_baseline_is_the_get_series(self):
        names = ["HAMLIB_PARAMETERS_2026-12-08.json", "HAMLIB_PARAMETERS_GET_2026-12-07.json"]
        self.assertEqual(compare.newest_baseline("parameter-diff", names), "HAMLIB_PARAMETERS_GET_2026-12-07.json")

    def test_unknown_kind_or_no_file_has_no_baseline(self):
        self.assertIsNone(compare.newest_baseline("antenna-catalog", ["HAMLIB_LEVELS_2026-12-07.json"]))
        self.assertIsNone(compare.newest_baseline("trusdx-diff", ["HAMLIB_LEVELS_2026-12-07.json"]))


class RunTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        self.run_dir, self.docs = root / "run", root / "docs"
        self.run_dir.mkdir()
        self.docs.mkdir()

    def write(self, path, data):
        path.write_text(json.dumps(data))

    def report(self):
        names = [p.name for p in self.docs.iterdir()]
        return compare.compare_run(self.run_dir, self.docs, names)

    def test_baseline_comparison_and_markdown(self):
        self.write(self.docs / "HAMLIB_LEVELS_2026-12-01.json", levels(R={"L A 1": "DIFF"}))
        self.write(self.docs / "HAMLIB_LEVELS_2026-12-07.json", levels(R={"L A 1": "MATCH", "L B 1": "MATCH"}))
        self.write(self.run_dir / "level-diff.json", levels(R={"L A 1": "DIFF", "L C 1": "EMPTY"}))
        report = self.report()
        entry = report[0]
        self.assertEqual(entry["baseline"], "HAMLIB_LEVELS_2026-12-07.json")
        self.assertEqual(entry["changed"], [{"row": "R | L A 1", "baseline": "MATCH", "run": "DIFF"}])
        self.assertEqual(entry["new"], [{"row": "R | L C 1", "run": "EMPTY"}])
        self.assertEqual(entry["missing"], [{"row": "R | L B 1", "baseline": "MATCH"}])
        self.assertEqual(compare.differences(report), 3)
        text = compare.markdown(report)
        self.assertIn("`R \\| L A 1`: MATCH → DIFF", text)
        self.assertIn("3 row(s) differ", text)

    def test_kind_without_baseline_is_noted_not_counted(self):
        self.write(self.run_dir / "serial-audit.json", {"radios": [{"radio": "K2", "differences": []}]})
        report = self.report()
        self.assertIsNone(report[0]["baseline"])
        self.assertEqual(report[0]["tally"], {"MATCH": 1})
        self.assertEqual(compare.differences(report), 0)
        text = compare.markdown(report)
        self.assertIn("No committed baseline for: serial-audit", text)
        self.assertIn("No verdict changed", text)

    def test_identical_run_has_no_differences(self):
        doc = levels(R={"L A 1": "MATCH"})
        self.write(self.docs / "HAMLIB_LEVELS_2026-12-07.json", doc)
        self.write(self.run_dir / "level-diff.json", doc)
        self.assertEqual(compare.differences(self.report()), 0)

    def test_long_lists_are_truncated_in_markdown(self):
        base = levels(R={f"L X {i}": "MATCH" for i in range(compare.LIST_LIMIT + 5)})
        self.write(self.docs / "HAMLIB_LEVELS_2026-12-07.json", base)
        self.write(self.run_dir / "level-diff.json", levels(R={}))
        self.assertIn("… and 5 more", compare.markdown(self.report()))

    def test_main_writes_json_and_exits_zero_on_changes(self):
        self.write(self.docs / "HAMLIB_LEVELS_2026-12-07.json", levels(R={"L A 1": "MATCH"}))
        self.write(self.run_dir / "level-diff.json", levels(R={"L A 1": "DIFF"}))
        out = Path(self.tmp.name) / "out.json"
        with patch.object(compare, "committed_files", lambda d: [p.name for p in Path(d).iterdir()]), \
             patch("sys.stdout", new_callable=io.StringIO):
            code = compare.main(["--run-dir", str(self.run_dir), "--baseline-dir", str(self.docs),
                                 "--json", str(out)])
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out.read_text())["differences"], 1)

    def test_unreadable_run_json_exits_2(self):
        (self.run_dir / "level-diff.json").write_text("{not json")
        with patch.object(compare, "committed_files", lambda d: []), \
             patch("sys.stdout", new_callable=io.StringIO), patch("sys.stderr", new_callable=io.StringIO):
            self.assertEqual(compare.main(["--run-dir", str(self.run_dir), "--baseline-dir", str(self.docs)]), 2)


if __name__ == "__main__":
    unittest.main()
