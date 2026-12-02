# Hamlib catalog and operation coverage — 2026-12-01

Re-baseline for the [parity completion plan](PARITY_COMPLETION_PLAN.md), Milestone 0. Library revision: `main` after PR #72 (receiver settings, DCD, antenna routing and split work merged). Hamlib reference: upstream master `49d0aeb` (still the upstream head on 2026-12-01). Same method and caveats as the [2026-11-30 baseline](HAMLIB_COVERAGE_2026-11-30.md): the fake radios are permissive endpoints, so these are path outcomes, not working-parity percentages. No hardware was exercised; the eight native SmartSDR TCP slices remain unprobed.

- [Catalog mapping and declared operation plans](HAMLIB_CATALOG_2026-12-01.json)
- [Serial operation outcomes](HAMLIB_OPERATIONS_2026-12-01.json) — 129 serial entries

Outcome meanings: `yes` accepted with wire I/O; `attempt` wire I/O but the operation failed (often the generic fake's missing status payload); `local` accepted without I/O; `no` unsupported/invalid before I/O; `bridge` no rigctld command implemented.

## Outcomes, excluding scope

| Outcome | 2026-11-30 | 2026-12-01 | Change |
| --- | ---: | ---: | ---: |
| yes | 4388 | 4694 | +306 |
| attempt | 2856 | 3415 | +559 |
| local | 96 | 98 | +2 |
| no | 1946 | 1866 | -80 |
| bridge | 1410 | 623 | -787 |

Totals for 2026-11-30 are recomputed from its JSON with this report's scope filter, so `no` differs slightly from that report's prose.

## By protocol

| Protocol | Radios | yes | attempt | local | no | bridge |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| ElecraftProtocol | 6 | 221 | 212 | 6 | 21 | 4 |
| HamgeekUSDXProtocol | 1 | 10 | 2 | 2 | 1 | 0 |
| IcomCIVProtocol | 55 | 2626 | 1242 | 6 | 675 | 376 |
| KenwoodProtocol | 22 | 695 | 659 | 22 | 251 | 65 |
| QRPLabsQMXProtocol | 1 | 7 | 8 | 1 | 4 | 0 |
| THD72Protocol | 4 | 33 | 80 | 4 | 65 | 26 |
| THFamilyCAT | 2 | 16 | 10 | 4 | 42 | 20 |
| TMFamilyCAT | 2 | 2 | 38 | 4 | 48 | 20 |
| TenTecLegacyProtocol | 3 | 21 | 0 | 10 | 85 | 0 |
| TenTecOrionProtocol | 3 | 37 | 29 | 6 | 116 | 12 |
| YaesuCATProtocol | 16 | 905 | 905 | 15 | 330 | 100 |
| YaesuFT1000MPCAT | 4 | 58 | 50 | 4 | 90 | 0 |
| YaesuFT100CAT | 1 | 16 | 8 | 1 | 11 | 0 |
| YaesuFT847CAT | 3 | 47 | 18 | 3 | 19 | 0 |
| YaesuPortableCAT | 6 | 0 | 154 | 10 | 108 | 0 |

## Largest remaining gaps (measured backlog)

Affected catalog entries, including aliases. Milestone column maps each gap to the completion plan.

| Category | Operation | no | bridge | attempt | Milestone |
| --- | --- | ---: | ---: | ---: | --- |
| core | set_mem | 0 | 86 | 0 | 5 |
| core | set_channel | 0 | 81 | 0 | 5 |
| core_get | get_channel | 0 | 81 | 0 | 5 |
| level | VOXDELAY | 56 | 0 | 0 | 3 |
| level_get | VOXDELAY | 56 | 0 | 0 | 3 |
| core_get | get_split_mode | 51 | 0 | 50 | 2 |
| core | set_split_mode | 50 | 0 | 29 | 2 |
| level | BKINDL | 42 | 0 | 0 | 3 |
| core_get | get_mem | 0 | 42 | 0 | 5 |
| level_get | BKINDL | 42 | 0 | 0 | 3 |
| level | ANTIVOX | 38 | 0 | 0 | 3 |
| level_get | ANTIVOX | 38 | 0 | 0 | 3 |
| param_set | BACKLIGHT | 0 | 32 | 0 | 4 |
| param_get | BACKLIGHT | 0 | 32 | 0 | 4 |
| level | BAND_SELECT | 30 | 0 | 0 | 3 |
| level | PBT_IN | 29 | 0 | 0 | 3 |
| level | PBT_OUT | 29 | 0 | 0 | 3 |
| level_get | PBT_IN | 29 | 0 | 0 | 3 |
| level_get | PBT_OUT | 29 | 0 | 0 | 3 |
| level | METER | 28 | 0 | 0 | 3/6 |
| scan | VFO | 27 | 0 | 0 | 4 |
| level | IF | 27 | 0 | 0 | 3 |
| level_get | IF | 27 | 0 | 0 | 3 |
| core | send_voice_mem | 0 | 26 | 0 | 6 |
| param_set | BEEP | 0 | 26 | 0 | 4 |
| param_get | BEEP | 0 | 26 | 0 | 4 |
| level | NOTCHF_RAW | 26 | 0 | 0 | 3 |
| level_get | NOTCHF_RAW | 26 | 0 | 0 | 3 |
| param_set | ANN | 0 | 25 | 0 | 4 |
| level_get | METER | 24 | 0 | 0 | 3/6 |
| func | TONE | 23 | 0 | 1 | 3 |
| param_get | ANN | 0 | 22 | 0 | 4 |
| func | TSQL | 21 | 0 | 1 | 3 |
| level | AGC_TIME | 21 | 0 | 0 | 3 |
| level_get | AGC_TIME | 21 | 0 | 0 | 3 |
| param_set | TIME | 0 | 21 | 0 | 4 |
| param_get | TIME | 0 | 21 | 0 | 4 |
| level_get | BAND_SELECT | 17 | 0 | 0 | 3 |
| func | LOCK | 16 | 0 | 1 | 3 |
| param_set | BANDSELECT | 0 | 16 | 0 | 4 |

## Reading this backlog

- **Split mode** (`no` ≈ 50): most entries reject because their mode command cannot address VFO B and they lack a safe receive-VFO switch (e.g. FT-991/FT-891, which lack `VS` in `newcat.c:595`). Milestone 2 decides, per family, whether Hamlib's generic `rig_set_split_mode` fallback applies.
- **Memory/channel** remain the largest bridge gaps (Milestone 5).
- **VOX delay, break-in delay, anti-VOX, PBT, IF shift, notch, AGC time** are the level backlog (Milestone 3).
- **Parameters** (backlight, beep, announce, time, band select) have no bridge yet (Milestone 4).
- `attempt` rose because newly bridged operations (receiver settings, DCD) now reach the fake radios, which cannot supply real status payloads. Wire fixtures, not this harness, establish their correctness.

## Reproduce

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-coverage.py --inventory-json Documentation/HAMLIB_CATALOG_2026-12-01.json
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-coverage.py --jobs 24 --directions --json Documentation/HAMLIB_OPERATIONS_2026-12-01.json --markdown /tmp/parity-table.md
```
