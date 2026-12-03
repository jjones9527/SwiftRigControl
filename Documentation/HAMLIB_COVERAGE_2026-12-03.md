# Hamlib catalog and operation coverage — 2026-12-03

Re-measure after [parity completion plan](PARITY_COMPLETION_PLAN.md) Milestone 3 (levels, Kenwood slope, function gaps). Library revision: branch `parity/m3-functions`. Hamlib reference build: upstream master `49d0aeb`. Upstream has since advanced to `3ac2ed3`; its two new commits (`988b0ed`, `3ac2ed3`) fix the C Icom frame reader's buffer sizing and change no wire behaviour, so nothing needed porting. Same method and caveats as the [2026-12-01 report](HAMLIB_COVERAGE_2026-12-01.md): the fake radios are permissive endpoints, so these are path outcomes, not working-parity percentages. Totals exclude the scope items (`SPECTRUM*`, `SCOPE`, `USB_AF`, `TRANSCEIVE`, `OVF_STATUS`), and 2026-12-01 is recomputed from its JSON with the same filter.

- [Serial operation outcomes](HAMLIB_OPERATIONS_2026-12-03.json) — 129 serial entries
- Catalog mapping unchanged: [HAMLIB_CATALOG_2026-12-01.json](HAMLIB_CATALOG_2026-12-01.json)

## Outcomes

| Outcome | 2026-12-01 | 2026-12-03 | Change |
| --- | ---: | ---: | ---: |
| yes | 4694 | 4864 | +170 |
| attempt | 3415 | 4001 | +586 |
| local | 98 | 57 | -41 |
| no | 1807 | 1092 | -715 |
| bridge | 623 | 623 | +0 |

`no` fell by 715. Much of it became `attempt`: new getters now reach the fake radios, which cannot return real status payloads. The wire fixtures and set-matrix captures establish correctness, not this harness.

## By protocol

| Protocol | Radios | yes | attempt | local | no | bridge |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| ElecraftProtocol | 6 | 188 | 245 | 6 | 21 | 4 |
| HamgeekUSDXProtocol | 1 | 10 | 2 | 2 | 1 | 0 |
| IcomCIVProtocol | 55 | 2763 | 1521 | 0 | 222 | 376 |
| KenwoodProtocol | 22 | 692 | 742 | 0 | 181 | 65 |
| QRPLabsQMXProtocol | 1 | 6 | 9 | 1 | 4 | 0 |
| THD72Protocol | 4 | 34 | 97 | 4 | 47 | 26 |
| THFamilyCAT | 2 | 16 | 14 | 4 | 38 | 20 |
| TMFamilyCAT | 2 | 4 | 52 | 0 | 36 | 20 |
| TenTecLegacyProtocol | 3 | 21 | 0 | 10 | 85 | 0 |
| TenTecOrionProtocol | 3 | 36 | 34 | 6 | 112 | 12 |
| YaesuCATProtocol | 16 | 972 | 1038 | 6 | 135 | 100 |
| YaesuFT1000MPCAT | 4 | 54 | 54 | 4 | 90 | 0 |
| YaesuFT100CAT | 1 | 15 | 8 | 1 | 12 | 0 |
| YaesuFT847CAT | 3 | 53 | 18 | 3 | 13 | 0 |
| YaesuPortableCAT | 6 | 0 | 167 | 10 | 95 | 0 |

## Milestone 3 results

Refused (`no`) entries for the level and function rows Milestone 3 targeted, 2026-12-01 → 2026-12-03:

| Item | Set | Get |
| --- | --- | --- |
| VOXDELAY | 56 → 16 | 56 → 14 |
| BKINDL | 42 → 22 | 42 → 4 |
| ANTIVOX | 38 → 8 | 38 → 8 |
| PBT_IN / PBT_OUT | 29 → 0 | 29 → 0 |
| NOTCHF_RAW | 26 → 0 | 26 → 0 |
| AGC_TIME | 21 → 0 | 21 → 0 |
| IF | 27 → 7 | 27 → 7 |
| METER | 28 → 9 | 24 → 7 |
| SLOPE_LOW / SLOPE_HIGH | 12 → 4 | 12 → 3 |
| TONE | 23 → 7 | 13 → 6 |
| TSQL | 21 → 5 | 11 → 4 |
| LOCK | 16 → 4 | 11 → 5 |

The harness sets each integer level to the middle of Hamlib's declared range, which Hamlib itself often refuses (TS-990S `L VOXDELAY 1500`, for example). It also sends no mode first, so slope and other mode-dependent rows can't land in the fake. The `BKINDL` set count (22) is mostly this: those radios accept in-range values. Rows that remain `no` because Hamlib refuses the same request:

- **TONE/TSQL/LOCK/VOX:** FT-1000MP family, FT-100 (no `set_func`), SDR-Console, TS-450S/690S TONE.
- **SLOPE:** TS-570D/S and TS-850S refuse every value. On the Flex 6000, Hamlib's `level_gran` excludes every SLOPE_HIGH write.
- **METER:** TS-590S/SG, TS-990S, TS-450S/690S, TX-500 and IC-703.
- **PiHPSDR:** VOXDELAY, BKINDL and METER are read-only (`pihpsdr_set_level` refuses them); ANTIVOX is `ENIMPL`.

Wire evidence for this work:

- **Kenwood slope:** `hamlib-set-matrix.py` captures after `V VFOA M <mode> 0` on simkenwood (TS-2000, TS-480) and simts590, replayed in `KenwoodSlopeTests`.
- **Binary Yaesus, TM/TH families, Orion, FTX-1:** opcodes and FO fields are ported from source (`ft817.c`, `ft847.c`, `tmd710.c`, `thd72.c`, `thd74.c`, `th.c`, `orion.c`, `ftx1_func.c`). The harness can't capture binary framing, and the TM-D710 simulator doesn't answer.
- **Icom BKINDL / BAL and IC-910H VOXDELAY:** captured with `--framing civ`, identical.

## Remaining gaps (Milestone 3 part 3)

- **TH-D72:** VOXDELAY and BAL (menu items 9 and 13).
- **TH-D74/D75:** VOXDELAY (`VD n`; on the D75 through a nearest-value table).
- **TH-F6A/F7E:** BAL.
- **Orion:** IF (`*R<rx>P`), VOXDELAY and ANTIVOX. Hamlib's VOXDELAY formats an integer level with `%f`.
- **FTX-1:** levels (the separate `ftx1/` driver).
- **CSQL (DCS squelch, 16 entries):** needs a new `RigFunction` case.
- **APF function on Yaesu newcat (12 entries).**
- **Orion TUNER/VOX:** not ported, because Hamlib writes their state with `%c` (a NUL or 0x01 byte).

Memory, channel and parameter rows are still the largest gaps (Milestones 4–5).

## Reproduce

```
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-coverage.py --jobs 24 --directions --json Documentation/HAMLIB_OPERATIONS_2026-12-03.json --markdown /tmp/parity-table.md
```
