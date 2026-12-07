# Hamlib-unit level set frames, re-measured (2026-12-07)

Milestone 9 item: the captures behind [LEVEL_PARITY](LEVEL_PARITY_2026-12-02.md) had no saved
command list. `Scripts/hamlib-level-diff.py` now holds it (24 `L` commands over 17 levels) and
compares our set frames with `rigctl`'s per model. Evidence:
[HAMLIB_LEVELS_2026-12-07.json](HAMLIB_LEVELS_2026-12-07.json). The command list is new, so the
counts are not comparable with the earlier table.

**Measured Hamlib revision:** `rigctl` reports `SHA=49e08d4` (built from upstream `bdd8272`).

## Result

| Family | Models | Identical | Both refuse | Different |
| --- | ---: | ---: | ---: | ---: |
| Icom / Xiegu | 12 | 132 | 156 | 0 |
| Yaesu newcat | 11 | 89 | 162 | 13 |
| Kenwood / Elecraft / Flex / Lab599 | 13 | 28 | 280 | 4 |
| **Total (864)** | **36** | **249** | **598** | **17** |

## The 17 differences

None is a library fault.

- **12: Yaesu `ANTIVOX`** on FT-891/950/2000 and FTDX-1200/3000/5000. These borrow `simyaesu`,
  which identifies as an FT-991, so `rigctl` sends the FT-991's `EX145`. Ours are each model's own
  menu, as in `newcat.c:251-268`.
- **4: TS-590S/SG `SLOPE_LOW` / `SLOPE_HIGH`.** Hamlib picks the code from its cached mode, which a
  one-shot `rigctl` does not have, so it refuses. With `m` read in the same session it sends `SL04`
  and `SH07`, exactly our frames.
- **1: FT-991 `BKIN_DLYMS`.** Hamlib's level mask declares it but `newcat.c` has no case, so
  `rigctl` refuses. We send the FT-991 CAT manual's `SD` command (deliberate).

## Not covered

- **Elecraft K4:** `rigctl` cannot open `simelecraftk4` (its `ID` reply is refused).
- **FlexRadio 6000-series:** `simflex` is a network simulator, not a serial one.
- Set frames only; reads have wire fixtures. A simulator is not the radio, and nothing here ran
  against one.
