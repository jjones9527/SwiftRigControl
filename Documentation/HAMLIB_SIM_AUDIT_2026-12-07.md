# Simulator audit: SwiftRigControl vs Hamlib (2026-12-07)

Milestone 9 item. `Scripts/hamlib-diff-audit.py` runs the same `rigctl` commands through Hamlib and
`HamlibDiffClient`, each against a fresh Hamlib simulator. **Measured Hamlib revision:** first run
`SHA=49e08d4` (built from upstream `bdd8272`); second run `8fbfedd` (below). The raw captures (1.6 MB
each) are not committed; regenerate with:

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
- **`U NR 1`.** Changed 2026-12-07 (owner decision: match Hamlib). The bridge now only switches
  noise reduction, as Hamlib `RIG_FUNC_NR` does, and leaves the radio's stored level alone. Set
  frames now equal Hamlib's: `NR01;` on newcat (was `NR01;` + `RL008;` on the FT-710), `NR1;` on
  the TS-590SG and K3, `16 40 01` on Icom. Before, five newcat radios, the TS-590SG and the Icoms
  read the state first and failed when the simulator did not answer. Two documented exceptions:
  - **Ten-Tec Eagle:** noise reduction is a level only (0 is off), and Hamlib has no NR function
    for it (`TT599_FUNCS`). Switching on from 0 still writes a mid level.
  - **Elecraft K4:** `NRmmn` carries the level with the switch, so the bridge reads the stored
    level and writes it back (`NR;`, then `NR071;` for level 7). The level is kept, but the frames
    differ from Hamlib's bare `NR1;`.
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

## Second run, after PR #81 (Hamlib `8fbfedd`)

Re-run 2026-12-07 against upstream master `8fbfedd` (`rigctl` reports `SHA=8fbfedd`; clone and
build at the same commit). The 19 radios ran with the `main` client (after PR #81); the eight
CI-V radios were then re-run with the `parity/m9-close` client, whose results are used below.

The first run's counts were inflated by a parser fault in `hamlib-diff-audit.py`: `rigctl` prints a
bare `error =` line before its trace, and the script read that line and the trace as values, so
Hamlib failures counted as "error on our side only" or "different value". Fixed
(`is_error_line`, `Scripts/test_hamlib_diff_audit.py`). Both runs re-read with the fix:

| Result | First run | Second run |
| --- | ---: | ---: |
| Same frames and value | 465 | 468 |
| Same value through a different query | 27 | 30 |
| Same, no verification reply | 4 | 4 |
| Simulator did not answer | 742 | 751 |
| Error on our side only | 159 | 151 |
| Different set frames | 255 | 257 |
| Different value | 175 | 175 |
| Error on both sides | 54 | 45 |
| Error on Hamlib's side only | 19 | 19 |
| Unsupported on both sides | 4 | 4 |

Rows are per command run, so a read repeated after each mode set counts each time.

### Fixed in this pass

| Radios | Fault |
| --- | --- |
| Icom (all) | A late reply to an earlier command (`14 0A` before an ACK) was taken as the answer. Replies that are neither ACK/NAK nor start with the sent command and sub-command are now skipped (Hamlib `frame.c:438-454`). IC-7600 and IC-9700 `S 1 VFOB` now match |
| Icom (all) | Function reads accepted any reply, so a bare ACK read as "on". They now need the command, sub-command and one status byte (`icom.c:7738`) |
| PowerSDR, Thetis | PR #81 removed RIT/XIT entirely; Hamlib still switches them with `RT1;`/`XT1;` (`flex6xxx.c:1174` falls through to `kenwood_set_func`). The switches are back; the offset stays refused, as in Hamlib |

### Disposition of every remaining difference

**Intentional** (we do this on purpose; the reason is in the code or the bridge parity document):

| Rows | Difference |
| --- | --- |
| Icom `F`, `M`, `m` (IC-7100, IC-7600, IC-9700, IC-7300/MK2, IC-705, IC-7610) | We select the target VFO (`07 00`/`07 D0`) and use `05`/`06`/`04`; Hamlib uses the VFO-targeted `25`/`26` on radios that have them |
| Icom `S` | Hamlib selects the RX VFO before `0F`; our `setSplit` only switches split and leaves the selected VFO alone |
| Icom/newcat/Kenwood `m` width | Hamlib reads the filter width (`1A 03`, `SH`); we report a nominal width per filter |
| Newcat and Kenwood `M <mode> 0` | Hamlib also writes the mode's default width |
| Newer Yaesu `F` | Hamlib recalls the band stack (`BS`) on a band change |
| Kenwood/Yaesu `J`/`Z` | We also send the `RT`/`XT` switch, and `RU0000` for 0; Hamlib also sends `VS0` |
| KX3 `S 1 VFOB` | Hamlib also copies the frequency to VFO B |
| TS-590SG, K2 `S 0` | Hamlib skips the write when its cache says split is already off |
| K3/KX3 `L RFPOWER` | Hamlib scales to 110 W because `simelecraft` reports a KPA3/KPA100; we scale to the radio's rated power |
| KX3/K4 `l RFPOWER_METER` | Hamlib reads `TQ` first and returns 0 when receiving; we read `PO` |
| `\get_powerstat` (19) | Hamlib reports without asking the radio; we read the frequency to see that it answers |
| Icom `s` | We print `VFOA`/`VFOB`; Hamlib prints `currVFO`/`otherVFO`. Both are valid VFO names |
| `U NR 1` (newcat, TS-590SG, Icom) | Fixed after this run (owner decision): frames now equal Hamlib's; the K4 and Eagle exceptions are under "Differences that stay" |
| Rounding and print precision | `SQL`, `RF`, `RFPOWER`, `MICGAIN`, `SWR` differ by one step or in the sixth digit |
| FT-991A `l VOXDELAY` | We read with the scale Hamlib's setter uses |

**Simulator limits** (the simulator, not either library):

| Rows | Cause |
| --- | --- |
| Icom `l RFPOWER`, `l RFPOWER_METER`, G90 `l AF` | The simulators answer `20 00`, `10 00`, `55 00`: out of the 0000–0255 range. Hamlib prints 7.84 and 1.2 |
| Icom `l KEYSPD`, IC-9700 `l AF`/`SQL`/`RF`/`COMP`/…, IC-7610 `l KEYSPD`, `m` | The simulators send `cmd FB` without `FD`, echo our command back, or send a one-byte level or `FB` as the filter byte. We reject the frame; Hamlib's run did not get these bytes |
| Icom `M <mode>` on IC-705, IC-7600, IC-9700, G90; IC-7610/IC-9700 `S 0 VFOA` | Depend on bytes left from earlier commands in the long session. `S 0 VFOA` succeeds when run alone |
| IC-7610 `L <level>` | Neither side gets an answer (`simic7610` does not answer `14` sets) |
| Kenwood/Elecraft/Yaesu `j`/`z` | We read `RT;`/`XT;`; the text simulators do not answer them (FT-891: also needs a manual, below) |
| FT-710 `J`/`Z` | We read `CF000;` first to keep the other clarifier switch; `simft710` does not answer it |
| FT-710 `S 1 VFOB` | `simft710` does not report the new `ST`, so Hamlib retries 8 times |
| FT-891 `F` | `simyaesu` identifies as an FT-991, so Hamlib uses 8 digits; the FT-891 takes 9 |
| FTDX-10/101D `l RFPOWER`, newcat/TS-590SG `L RFPOWER` | Two-digit `PC` replies; Hamlib's verify fails |
| TS-590SG `L MICGAIN`, `L AF`; TS-890S `L AF` | Hamlib probes the range (`MG000`/`MG255`) and the simulator accepts 255; Hamlib's `AG` write is unprintable bytes |
| FT-991A `J`/`Z`/`T`, TS-890S `PREAMP`, TS-590SG `l ATT` | Hamlib errors against the simulator; ours completes |
| K2 and K4 rows | `rigctl` cannot open these simulators, so nothing is compared |
| K4 `l ATT`/`L ATT`/`NR`/`VX`/`AP`, K2 `GT`/`LK` | `simelecraftk4`/`simelecraft` do not answer these reads |

**Needs a manual or a radio:**

- FT-891 RIT/XIT: Hamlib's command table says it has no `RT`/`XT`.
- AF gain form on the TS-570, TS-850S, TS-870S and older Kenwoods (`AG0nnn;` versus `AGnnn;`).
- K2 RIT offset: it has only `RU`/`RD` steps and Hamlib's step loop computes zero steps.

**Owner decision (2026-12-07):** `U NR 1` matches Hamlib: switch only, stored level kept. Done
after this run; the FT-710, TS-590SG and IC-7300 frames were re-checked against the simulators
one command at a time (the simulators do not answer these writes, so both sides time out).

Nothing here ran against a radio.
