# Simulator audit: SwiftRigControl vs Hamlib (2026-12-07)

Milestone 9 item. `Scripts/hamlib-diff-audit.py` runs the same `rigctl` commands through Hamlib and
`HamlibDiffClient`, each against a fresh Hamlib simulator. **Measured Hamlib revision:** `rigctl`
reports `SHA=49e08d4` (built from upstream `bdd8272`). The raw capture (1.6 MB) is not committed;
regenerate it with:

```
HAMLIB_BUILD=$HOME/Developer/hamlib-build python3 Scripts/hamlib-diff-audit.py --json audit.json --markdown audit.md
```

## First run, before the fixes below

19 radios, 1,904 comparisons.

| Result | Count |
| --- | ---: |
| Same frames and value | 465 |
| Same value through a different query | 27 |
| Same, no verification reply | 4 |
| Simulator did not answer | 512 |
| Error on our side only | 389 |
| Different set frames | 255 |
| Different value | 175 |
| Error on both sides | 54 |
| Error on Hamlib's side only | 19 |
| Unsupported on both sides | 4 |

The counts are not a parity score. Many rows say more about the simulators than the libraries
(below), and the run was **not repeated** after the fixes; the fixed commands were compared one by
one.

## Faults found and fixed

| Radios | Fault |
| --- | --- |
| Kenwood protocol | `getRIT`/`getXIT` sent `RC;`, which clears the offset, and reported 0 |
| Kenwood protocol | Offset written as `RU+0500;`; Hamlib uses three other forms, by model |
| Elecraft | Offset read included the RIT flag (+500 read as 5001); found while reading the parser |
| K3 family | `setRIT`/`setXIT` dropped the offset |
| Yaesu newcat | `setXIT` dropped the offset; `getXIT` reported 0 |
| TS-890S | `SM0;` for the S-meter, `PR1;` for the compressor switch, `AG0nnn;` for AF gain |

After the fixes, the offset frames for `J`/`Z` are those `rigctl` sends on the TS-890S, K3 and
FTDX-101D (we also send the `RT`/`XT` switch, because `setRIT` sets both). `rigctl` cannot drive
`simts590` here (no `RT;` reply). `l STRENGTH`, `l AF` and `U COMP 1` on the TS-890S are identical.

## Differences that stay

- **`M <mode> 0`.** Hamlib also sets the mode's default filter width (`SH`, `NA`, `BW`, `SF`) and
  `m` reads the real width. We set the mode only and `m` reports a nominal width.
- **`F` on newer Yaesu radios.** Hamlib recalls the band stack (`BS`) when the band changes.
- **`U NR 1`.** From off, our bridge also writes a mid noise-reduction level; Hamlib only switches
  it on. **Open:** this overwrites the radio's stored level.
- **Rounding.** `SQL`, `RF` and `RFPOWER` differ by one step on some radios.
- **FT-991A `l VOXDELAY`.** We read with the scale Hamlib's setter uses (documented in the tests).
- **K2 RIT offset.** Still not set: it has no `RO`, only `RU`/`RD` steps. Hamlib's step loop
  computes zero steps (`kenwood.c:2893`), so there is no working reference.

## Open, needing a manual or a radio

- AF gain on the TS-570, TS-850S, TS-870S and older Kenwoods: we send `AG0nnn;`. Hamlib picks the
  form by probing the radio (`AG`, `AG1`, `AG0`), so its source does not say which these take.
- FT-891 RIT: Hamlib's command table says it has no `RT` or `XT`. We send them and would report the
  radio's refusal.

## Simulator limits

- `simic7100` stores the terminator byte as the mode after `06`, so our next `m` fails; several CI-V
  simulators do not answer `21`, `14` or `15` reads.
- `simelecraft` answers `TQ;` with a fixed `TQ0;`, and does not answer `RT;`, `OM;` or `PO;`.
- `simftdx101` answers `PC;` with two digits.
- `simyaesu` identifies as an FT-991 and answers `FA;` with eight digits, whatever model is run.
- `simkenwood`/`simts590` do not answer `RT;` or `NR;`.
- Hamlib's `L AF` on `simts590`/`simts890` sends unprintable bytes.
- `rigctl` cannot open the K2 or K4 simulators, so those rows compare nothing.

Nothing here ran against a radio.
