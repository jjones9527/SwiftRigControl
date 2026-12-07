# Radio parameters (`P` and `p`): SwiftRigControl vs Hamlib (2026-12-07, second run)

Extends [HAMLIB_PARAMETERS_2026-12-07](HAMLIB_PARAMETERS_2026-12-07.md), which compared `P` only and
is kept as that measurement record. `Scripts/hamlib-parameter-diff.py` now follows every `P` with a
`p`, against a CI-V radio that serves written settings back (`hamlib-set-matrix.py`, `regs`), and
compares the frames and the printed value. Evidence:
[HAMLIB_PARAMETERS_GET_2026-12-07.json](HAMLIB_PARAMETERS_GET_2026-12-07.json).

**Measured Hamlib revision:** `rigctl` reports `SHA=49e08d4` (built from upstream `bdd8272`).

## Result

17 Icom models, 40 commands each (20 `P`, 20 `p`): **680 comparisons, 296 identical, 368 refused by
both sides before any I/O, 16 different.** All 16 differences are the IC-746PRO and IC-7400 (below);
the other 15 models have none.

## What the read comparison found

- **IC-7760 `p BACKLIGHT` failed on every radio reply** (library bug, fixed). It is the one
  parameter on `14 19` rather than `1A`, and the reply check compared the command byte without the
  subcommand. Only the write had a fixture.
- **IC-746PRO, IC-7400 and IC-R75 refused parameters Hamlib implements** (ported). Their backends
  code `set_parm` / `get_parm` themselves instead of using `extcmds`, so the manifest generator did
  not see them. IC-R75 (`BACKLIGHT`, `BEEP`, `APO`, `TIME` over `1A 02`): identical to `rigctl`.

## The 16 differences: a Hamlib setter bug

`ic746_set_parm` (`ic746.c:773-845`) builds the value at `prmbuf + 1` but sends from `prmbuf[0]`, so
`rigctl` writes an uninitialised byte followed by only the first value byte:

| Command | `rigctl` sends | We send |
| --- | --- | --- |
| `P BACKLIGHT 0.5` | `1A 05 02 98 01` | `1A 05 02 01 27` |
| `P BEEP 1` | `1A 05 06 00` | `1A 05 06 01` |

The `98` is whatever was in the buffer. Hamlib's getter reads the two-byte layout we write, and each
`p` difference is the read-back of the preceding `P`. The addresses come from Hamlib alone; no
IC-746PRO manual was checked and no radio was available.

## Not covered

- **Non-Icom parameters** (TH-F6A/F7E, TM-D710/V71, TH-D72/D74): wire fixtures only.
- **`ANN` and `BANDSELECT`**: still not ported, for the reasons in the completion plan.
- **Hardware.** Nothing here ran against a radio. The fake serves back whatever was written, so a
  `MATCH` on `p` shows both sides parse the same bytes the same way, not that a radio sends them.
