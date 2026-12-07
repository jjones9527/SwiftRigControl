# (tr)uSDX: SwiftRigControl vs Hamlib (2026-12-07)

Milestone 8. `Scripts/hamlib-trusdx-diff.py` drives Hamlib's `rigctl -m 2055`
(`rigs/kenwood/trusdx.c`) and `HamlibDiffClient` against one fake radio and
compares the frames each wrote. Evidence:
[HAMLIB_TRUSDX_DIFF_2026-12-07.json](HAMLIB_TRUSDX_DIFF_2026-12-07.json).

**Measured Hamlib revision:** `rigctl` reports `SHA=49e08d4` (upstream `bdd8272`).

## Result

16 commands (frequency read and write, five modes, two refused modes, PTT on,
off and read, VFO select and read): **13 identical, 3 refused by both, 0
differences.**

- Hamlib's open reads `FA;` and answers the first frequency read from that
  cache; the script counts it as that command's read.
- For a refused mode Hamlib may read `MD;` before refusing; this library
  refuses before any I/O. Neither writes a setting.

**Not hardware evidence.** The fake radio was written for this comparison from
Hamlib's backend. Reply details such as what a real (tr)uSDX sends after `RX;`
are unverified, and the radio stays "definition-only".
