# Older evidence re-measured (2026-12-07)

Earlier differential documents were measured against Hamlib `49d0aeb` or
`91e7b97`. Each was run again against the rebuilt reference (`rigctl` reports
`SHA=49e08d4`, upstream `bdd8272`) with the current library. The older
documents are left as measurement records.

| Evidence | Harness | Cases | Result now | Change |
| --- | --- | ---: | --- | --- |
| [Split](SPLIT_DIFFERENTIAL_2026-11-30.md), [TS-480](TS480_SPLIT_STATUS_2026-11-30.md) | `hamlib-split-diff.py` | 48 | 37 match, 4 other query, 7 value differences | none |
| [Yaesu](YAESU_ANTENNA_PARITY_2026-11-30.md), [FT-2000](FT2000_ANTENNA_PARITY_2026-11-30.md), [FTDX-3000](FTDX3000_ANTENNA_PARITY_2026-11-30.md) and [targeted](ANTENNA_COMPLETION_2026-12-01.md) antennas | `hamlib-yaesu-antenna-diff.py` | 46 | 26 match, 4 other query, 13 value differences, 3 reference timeouts | none |
| [Kenwood antennas](KENWOOD_ANTENNA_PARITY_2026-11-30.md) | `hamlib-kenwood-antenna-diff.py` | 17 | 17 match | none |
| Receiver settings (`HAMLIB_RECEIVER_DIFF_2026-11-30.json`) | `hamlib-receiver-diff.py` | 68 | 55 match, 12 documented variants, 1 error | none |
| [Antenna declarations](ANTENNA_COMPLETION_2026-12-01.md) | `hamlib-antenna-catalog.py` | 138 | 49 selectable, 0 hook gaps | (tr)uSDX added |
| AGC set matrices (7 JSON files) | `hamlib-set-matrix.py` | 24 commands | same frames on both sides as recorded | none |
| [Bridge reply framing](BRIDGE_PARITY_2026-12-02.md) | `hamlib-bridge-diff.py` | 122 | 76 match, 44 dummy lacks the feature, 2 differ | none |
| [Bridge connection](HAMLIB_BRIDGE_CONNECTION_2026-12-06.md) | `hamlib-bridge-connection-diff.py` | 30 | 20 match, 10 intentional | none |
| [Serial line settings](HAMLIB_SERIAL_AUDIT_2026-12-06.md) | `hamlib-serial-audit.py` | 129 serial radios | 128 match, IC-7760 baud intentional | (tr)uSDX added |
| Operation coverage | `hamlib-coverage.py --directions` | 130 radios | [2026-12-07](HAMLIB_COVERAGE_2026-12-07.md) | no regressions |

"Value differences" and "intentional" rows are the ones each original document
explains; this run compared statuses and, for the AGC matrices, the frames, case
by case.

**Not re-measured:** the level frame captures in
[LEVEL_PARITY](LEVEL_PARITY_2026-12-02.md), whose command list was not saved, and
the simulator audit (`hamlib-diff-audit.py`). Both belong to Milestone 9.

The capability comparison (`hamlib-caps-sync.py`, Icom, Yaesu, Kenwood,
Elecraft) found two things Hamlib declares that the catalog did not: IC-7760
scope on/off (added; `27 10`, same frames as `rigctl`) and a 10 dB preamp entry
for the IC-706 (not added: Hamlib declares no preamp level for that radio, so
nothing can set it).
