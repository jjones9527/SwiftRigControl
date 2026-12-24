# Hamlib parity re-measurement (2026-12-24)

**Measured Hamlib revision:** upstream master `ba5c3640c` (2026-12-23; pulled 2026-12-24). A fresh
build of that commit, with the simulators, reports
`rigctl Hamlib 5.0.0~git 2026-12-24T01:58:48Z SHA=ba5c3640c`.

**Measured Swift revision:** `main` at `ffac65a` (PR #111: the VFO cache invalidation, Icom gain
rounding, K3-family handshake and IC-7400 changes).

This is a measurement record, taken after the triage in the addendum of
[PARITY_STATUS_2026-12-22](PARITY_STATUS_2026-12-22.md). That addendum reasoned that the seven
upstream commits `814b01163..ba5c3640c` change no wire output; this run measured it.

## Result

No row changed verdict since the 2026-12-22 run. The seven upstream commits and PR #111 moved
nothing in any harness.

| Harness | Rows | Verdicts | Against the newest committed baseline |
| --- | ---: | --- | --- |
| `hamlib-level-diff.py` | 1073 | 344 MATCH, 701 BOTH-REFUSE, 28 DIFF | [2026-12-22](HAMLIB_LEVELS_2026-12-22.json): 0 changed |
| `hamlib-bridge-diff.py` | 128 | 82 MATCH, 42 CAPABILITY, 4 DIFF | [2026-12-22](HAMLIB_BRIDGE_DIFF_2026-12-22.json): 0 changed |
| `hamlib-power-diff.py` | 7598 | 7540 MATCH, 58 SKIPPED | Same totals as [2026-12-22](HAMLIB_POWER_2026-12-22.json) |
| `hamlib-icom-lan-diff.py` | 3 | 3 MATCH | [2026-12-07](HAMLIB_ICOM_LAN_2026-12-07.json): 0 changed |
| `hamlib-trusdx-diff.py` | 16 | 13 MATCH, 3 BOTH-REFUSE | [2026-12-07](HAMLIB_TRUSDX_DIFF_2026-12-07.json): 0 changed |
| `hamlib-parameter-diff.py` | 680 | 312 MATCH, 368 BOTH-REFUSE | [2026-12-07](HAMLIB_PARAMETERS_GET_2026-12-07.json): 16 DIFF → MATCH. New baseline: [2026-12-24](HAMLIB_PARAMETERS_GET_2026-12-24.json) |
| `hamlib-receiver-diff.py` | 68 | 53 MATCH, 3 MATCH-OTHER-QUERY, 6 SET-MATCH-WITH-VFO-SELECTION, 3 SET-MATCH-WITH-MEMORY-ESCAPE, 2 SET-DIFF, 1 REFERENCE-OR-SWIFT-ERROR | [2026-11-30](HAMLIB_RECEIVER_DIFF_2026-11-30.json): 2 MATCH → SET-DIFF. New baseline: [2026-12-24](HAMLIB_RECEIVER_DIFF_2026-12-24.json) |
| `hamlib-bridge-connection-diff.py` | 30 | 20 MATCH, 10 INTENTIONAL | No committed baseline |
| `hamlib-split-diff.py` | 48 | 37 MATCH, 4 MATCH-OTHER-QUERY, 7 VALUE-DIFF | No committed baseline |
| `hamlib-kenwood-antenna-diff.py` | 17 | 17 MATCH | No committed baseline |
| `hamlib-yaesu-antenna-diff.py` | 46 | 26 MATCH, 4 MATCH-OTHER-QUERY, 13 VALUE-DIFF, 3 SIM-NO-REPLY | No committed baseline |
| `hamlib-smartsdr-diff.py` | 232 | 160 MATCH, 16 DIFFER, 8 wire DIFFER / values MATCH, 48 wire MATCH / values DIFFER | No committed baseline |
| `hamlib-serial-audit.py` | 139 | 138 MATCH, 1 DIFF | No committed baseline |
| `hamlib-diff-audit.py` | 1904 | 508 MATCH, 750 SIM-NO-REPLY, 256 SET-DIFF, 151 VALUE-DIFF, 136 OURS-ERROR, 46 BOTH-ERROR, 30 MATCH-OTHER-QUERY, 19 HAMLIB-ERROR, 4 MATCH-NO-VERIFY, 4 BOTH-UNSUPPORTED | No committed baseline |

The comparison is `Scripts/hamlib-parity-compare.py`. For the harnesses with no committed JSON
baseline, the counts were compared by hand with the 2026-12-22 run's output where it was kept;
the remaining differences are explained in [PARITY_STATUS_2026-12-22](PARITY_STATUS_2026-12-22.md)
and [HAMLIB_SIM_AUDIT_2026-12-07](HAMLIB_SIM_AUDIT_2026-12-07.md).

## The rows that differ from an older baseline

Both sets predate this run. They show up only because their committed baseline is older than
2026-12-22.

- **Parameters, 16 rows DIFF → MATCH:** `P`/`p BACKLIGHT` and `BEEP` on the IC-746PRO and IC-7400.
  These were ported after the 2026-12-07 baseline (PR #81;
  [HAMLIB_REFUSED_ROWS_2026-12-07](HAMLIB_REFUSED_ROWS_2026-12-07.md)). The IC-7400 rows still
  match now that the radio is driven as the IC-746PRO.
- **Receiver, 2 rows MATCH → SET-DIFF:** FTX-1 `N 6250` and `O 600000`. The 2026-12-22 run had the
  same two rows as SET-DIFF, so neither PR #111 nor `814b01163..ba5c3640c` caused them. The bytes
  that set the value are the same on both sides (`EX0306031;`, `EX0103180012;`), and for `O` the
  whole exchange is identical. Hamlib's FTX-1 backend now reads the menu back after writing it
  (`AI;`, then `EX030603;` / `EX010318;`), and the harness counts those reads in Hamlib's set phase
  and in our query phase. For `N`, Hamlib also reads `NA0;` and `SH0;` first. No frame that changes
  the radio differs.

## What this run says about PR #111

- **Icom gain rounding: measured to match.** `hamlib-diff-audit.py` sets MICGAIN, COMP, VOXGAIN and
  MONITOR_GAIN to 0.5 on the IC-705, IC-7100, IC-7300, IC-7300MK2, IC-7600, IC-7610 and IC-9700.
  In all 24 rows our set frame is byte-identical to Hamlib's (`14 0B 01 28` for MICGAIN on the
  IC-9700). Their verdict stays SIM-NO-REPLY, because the Icom simulators do not answer these
  levels, so the read-back half is not measured here. It is section 8 of
  [BENCH_RUN_SHEET_v1.6.0](BENCH_RUN_SHEET_v1.6.0.md).
- **IC-9700 `l MICGAIN` / `l COMP` / `l VOXGAIN` / `l MONITOR_GAIN` are OURS-ERROR**, as `l AF` is,
  and as `l MICGAIN` was on 2026-12-22. The simulator sends a late ACK from the set before it, ahead
  of the value. It is a simulator artefact, not a change.
- **K3-family handshake, IC-7400, cache invalidation:** no row moved in the level, bridge, split or
  receiver harnesses.

## Not measured

- Nothing here runs against a real radio.
- The reference build at `.build/HamlibParityReference` in the working copy is still at
  `814b01163`; this run used a separate build of `ba5c3640c`. Rebuild the in-tree one before the
  next local harness run.
