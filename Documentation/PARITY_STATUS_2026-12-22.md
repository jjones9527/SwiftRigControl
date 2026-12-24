# Hamlib parity status for v1.6.0 (2026-12-22)

Supersedes [PARITY_STATUS_2026-12-14](PARITY_STATUS_2026-12-14.md), which covered the digest
`75706af`..`c615128f2`. This page covers the next upstream digest, `c615128f2`..`814b01163`
(55 commits, none of them merges). It records what was ported, what was skipped and why, the
owner's decisions, and which radios need a bench check.

**Measured Hamlib revision:** upstream master `814b01163` (2026-12-19; pulled 2026-12-22).
The reference build at `.build/HamlibParityReference` was moved from `c615128f2` to the same
commit and rebuilt (simulators and `simpowersdr` included). `rigctl --version` reports
`SHA=814b01163`. Hamlib lines cited below are at that revision.

**Where the code is:** branch `parity/hamlib-digest-2026-12-22`, on top of `main` `3e32d5c`
(PR #95). It is not merged or pushed.

**Evidence:** every port has a MockTransport (or `FakeIcomRadio`) test. The LAN test was run
against the old code first and timed out there, which is the failure Hamlib describes.
`swift build --build-tests -Xswiftc -warnings-as-errors` is clean, and `swift test` passes 2399
tests in 228 suites (2348 at the 2026-12-14 digest).
**Nothing here is hardware-verified.**

## Summary

| Area | Ported | Already matches | Not applicable | Needs decision |
| --- | --- | --- | --- | --- |
| Icom levels | `fc2ef3320` nearest code, refuse off-range; IC-7760 ATT 24/36/45 (raised by `5a33af2cb`) | `b309474fe`, `876a42fb4`, `a2b6bd90b` | `e8d1f9304`, `e7e6a8690`, range metadata of `5a33af2cb` | — |
| rigctld bridge | Out-of-window 0..1 levels refused on every vendor (decision 1) | `814b01163`, `490cd45ec`, `16300be62`, `f639c5c4a` | netrigctl caps storage (`e99230692`) | — |
| Icom LAN | `5e30a4cdb` drop packets for another client | — | `910ff253a`, `c193f640e`, `40714495a`, `fd2d9bd59` (TX audio) | — |
| Icom scope | `2ff314973` level names only (generated table) | — | IC-905 scope edges | — |
| Elecraft | `5a880dd70` K3S dB attenuation, `e910b7f5e` AI restore, `28189d1ab` K3 squelch from `IC`, `d9940a8a7` K4 NB | `458e31e60` SMH by MCU revision | — | — |
| Yaesu | — | — | `1d0e2cd27` (no Yaesu clock), `e99230692` `PARM_BANDSELECT` | — |
| Kenwood | — | `27b177741` Morse abort | `32e54fd5f` | — |
| Core, network, registry, tests | — | — | 29 commits | — |

## Owner decisions (2026-12-22)

1. **Out-of-range levels are refused on every vendor.** In the rigctld bridge, a 0..1 level
   whose product with 255 is not in (-0.5, 255.5) returns `RPRT -1` and sends nothing, on
   Icom, Kenwood, Yaesu and Elecraft alike (the window of `icom_level_code`,
   `icom.c:3405-3418`). Through v1.5.0 the bridge clamped, so `L RFPOWER 50` asked for full
   power. This is the safety fix of this digest.
2. **K3S detection follows Hamlib:** the `R` in the `OM` reply (`elecraft.c:233-237`), not
   `model == .k3S`. A K3S connected as "K3" gets the K3S attenuator behaviour.
3. **K4 noise blanker follows the selected receiver:** `NB$` when VFO B is selected
   (`k4_receiver_vfo`, `k3.c:3228-3242`). Public signatures are unchanged; the DocC says
   which receiver it acts on.

Rounding: the decision asked for round-to-nearest wherever we truncate. Where the 0..255 value
is the Icom CI-V code (Icom protocol levels and parameters, NR, and the bridge's AF/RF/SQL/NR
byte on Icom), it is now the nearest code, as Hamlib sends. Elsewhere the bridge's byte is
rescaled by the vendor protocol, and the Hamlib backends for those vendors still truncate
`val.f * 255` (`kenwood.c:4026`, `kenwood.c:4131`; Ten-Tec `orion.c:1232`). There it stays
truncated, so those frames still match Hamlib. Rounding them would create a difference that
`hamlib-level-diff.py` would flag.

## Triage of every commit

Labels: **port** (done here, with a test), **already-matches** (our code already behaves like the
fixed Hamlib), **not-applicable** (we don't have the feature, or it is Hamlib-internal),
**needs-decision** (none open in this digest).

| Commit | Date | Area | Label | Reason |
| --- | --- | --- | --- | --- |
| `fc2ef3320` | 2026-12-06 | Icom levels | port | A 0..1 level goes out as the nearest code, and off-range values are refused (`icom.c:3405-3418`, used at `3480`, `3781`; `ic746.c:813`; `icr75.c:504`). Ported to `IcomCIVProtocol+HamlibLevels.swift`, `+Parameters.swift` (BACKLIGHT), `+NoiseControl.swift` (NR, scale 240 on the IC-R75) and the bridge (`RigctldCommandHandler+LevelControl.swift`). Shared helper `Utilities/HamlibLevelCode.swift` |
| `b309474fe` | 2026-12-08 | Icom levels | already-matches | NB was already a 0..1 float in the bridge (`RigctldCommandHandler+Channel.swift:288`) and rounded |
| `876a42fb4` | 2026-12-08 | Icom levels | already-matches | Read and write already used one scale (`nrWireMaximum`) |
| `e8d1f9304` | 2026-11-02 | Icom levels | not-applicable | Refactor of `level_gran_icom.h` guards; no behaviour change |
| `5a33af2cb` | 2026-11-02 | IC-7760 | not-applicable (+ port) | `level_gran` ranges, which we don't publish. It raised an old gap: our step switch refused the IC-7760's 24, 36 and 45 dB (`ic7760.c:326`; BCD dB, `icom.c:3878-3883`, `4938`). Fixed |
| `a2b6bd90b` | 2026-12-08 | IC-746PRO | already-matches | Hamlib now sends backlight and beep from the start of the data, which is what we always sent (`ic746.c:810-827`). The divergence comment is gone; the backlight code is rounded under `fc2ef3320` |
| `e7e6a8690` | 2026-11-27 | Icom/Yaesu | not-applicable | Backend registry reload |
| `2ff314973` | 2026-11-27 | IC-905 scope | not-applicable (+ names) | We don't implement scope edges. Level bits 53/54 (`SPECTRUM_EDGE_LOW_KHZ`/`HIGH_KHZ`) added to the generated `HamlibChannelNames.swift` |
| `5e30a4cdb` | 2026-11-11 | Icom LAN | port | A tracked data packet whose receiver (0x0c) isn't our id is dropped before it is noted (`network_session.c:640-650`). `IcomLANSession+Receive.swift` `track`. `FakeIcomRadio.previousStreamSequence` reproduces the failed open |
| `910ff253a` | 2026-12-04 | Icom LAN | not-applicable | TX audio replay fencing; we carry CAT only |
| `c193f640e` | 2026-12-14 | Icom LAN | not-applicable | TX stream drain |
| `40714495a` | 2026-12-14 | Icom LAN | not-applicable | TX audio encode errors |
| `fd2d9bd59` | 2026-12-14 | Icom LAN | not-applicable | TX audio send status |
| `458e31e60` | 2026-12-18 | Elecraft | already-matches | `RVM` was already read on its own with integer parsing, and the K4 uses `SM`. Now shares the cached MCU revision (`k3.c:2714`) |
| `5a880dd70` | 2026-12-17 | Elecraft K3S | port | `RA00/05/10/15` in dB, `RA01` for 10 dB from MCU 5.35 (`k3.c:2603-2614`, `2921-2937`; `elecraft.c:592-596`). K3S detected from the `R` in `OM` (decision 2). `ElecraftProtocol+ReceiverLevels.swift`, `+RadioOptions.swift` |
| `e910b7f5e` | 2026-12-17 | Elecraft | port | `AI;` read at connect, `AI<n>;` sent back on disconnect (`elecraft.c:380-392`, `426-431`) |
| `28189d1ab` | 2026-12-17 | Elecraft K3/K3S | port | DCD from the binary `IC` status from MCU 3.76 (`k3.c:1790-1830`, `elecraft.c:611-615`, `kenwood.c:528-531`). `ElecraftProtocol+DCD.swift`; the K2, KX and K4 keep `BY` |
| `d9940a8a7` | 2026-12-09 | Elecraft K4 | port | `NB$` on the selected receiver, `NBn`/`n0`/`nnm`/`nnmf` replies (`k3.c:3483-3535`, `3342-3352`). Decision 3 |
| `589b3a381`, `3e56afd94`, `7582a4945`, `0308938d3`, `5bb7c7c2f` | 2026-12-14 | Elecraft | not-applicable | Hamlib test synchronisation only |
| `1d0e2cd27` | 2026-12-17 | Yaesu | not-applicable | `DT2` clock offset sign; we have no Yaesu clock |
| `e99230692` | 2026-12-18 | Core/Yaesu/netrigctl | not-applicable | FT-991 `PARM_BANDSELECT` list (we don't implement the parameter; our `BAND_SELECT` level is unchanged); netrigctl per-handle caps; CM108, PSTRotator, multicast removal |
| `27b177741` | 2026-12-16 | Core/Kenwood | already-matches | The `KY1` wait gives way to a Morse abort. Ours is bounded (200 × 50 ms) and cancellable (`KYMorseSending.swift:37-46`). The Icom LAN part is an atomic status store |
| `32e54fd5f` | 2026-12-15 | Core/Kenwood | not-applicable | Atomic transaction flag |
| `814b01163` | 2026-12-19 | netrigctl | already-matches | Client refuses `RPRT` without a code; we always send one (`RigctldProtocol.swift:124`) |
| `490cd45ec`, `16300be62`, `f639c5c4a` | 2026-12-11..17 | netrigctl | not-applicable | Client stream parsing; we answer every `stream_*` with `RPRT -11` (`RigctldCommandParser+Session.swift:26-28`) |
| `ebb7c05c3` | 2026-12-06 | Tests | not-applicable | rigctld test globals |
| `ddc3325da`, `735590d16`, `ecaab3455`, `00593bec7`, `c6176e106`, `1dcc91f2e`, `49fd8cf66`, `8908ef760`, `ca51fadca`, `3ab42d078`, `68539a525`, `c3d84418f`, `e21c7d267` | 2026-11-28..12-16 | Core | not-applicable | Lifecycle, async reader, Morse FIFO, debug and cache locks; the actor model covers these |
| `b86dec24f`, `6af3263a2`, `c19dcdf8f`, `61e27a3a6`, `2b11c1024`, `f93f4dad4`, `2d63ff834` | 2026-12-07..15 | Network | not-applicable | Multicast, Windows pipes, socket fd 0 |
| `4552ece07`, `cf5dfa1b1`, `00d7c2547` | 2026-10-20..12-09 | Registry | not-applicable | Backend registry |

## Harness results

Both harnesses ran against the reference build at `SHA=814b01163`, on this branch.

| Harness | Before | Now | Newly refused |
| --- | --- | --- | --- |
| `hamlib-level-diff.py` | 249 MATCH, 598 BOTH-REFUSE, 17 DIFF ([2026-12-07](HAMLIB_LEVELS_2026-12-07.json), Hamlib `8fbfedd`) | 249 MATCH, 598 BOTH-REFUSE, 17 DIFF ([2026-12-22](HAMLIB_LEVELS_2026-12-22.json)); no row changed verdict | 0 |
| `hamlib-icom-lan-diff.py` | 3/3 MATCH ([2026-12-07](HAMLIB_ICOM_LAN_2026-12-07.md)) | 3/3 MATCH | 0 |

Notes:
- **52 level rows changed bytes on both sides together.** Every Icom and Xiegu X6100
  `L <level> 0.5` row (PBT_IN, PBT_OUT, APF, ANTIVOX, BAL, NOTCHF_RAW, USB_AF) now writes code
  `01 28` in Hamlib and in ours, where both wrote `01 27` before. Without the `fc2ef3320` port
  each of them would be a DIFF.
- The 17 DIFF rows are the ones from 2026-12-07: Yaesu `ANTIVOX` menu numbers, the FT-991
  `BKIN_DLYMS` and the TS-590S/SG `SLOPE_LOW`/`SLOPE_HIGH`. None involve code changed here.
- No harness covers the bridge's refusal of out-of-range values. `hamlib-level-diff.py` only
  sends in-range values, and the Hamlib-side refusal is Icom-only. The evidence is
  `HamlibLevelCodeTests.bridgeRefusesAPercentageForAFractionOnEveryVendor`.
- No harness covers the Elecraft K3/K3S/K4 changes. Hamlib's simulators don't model `IC`, `RA`
  in dB or `NB$`. The evidence is `ElecraftHamlibDigest20261222Tests`, which uses Hamlib's own
  `OM` fixtures (`tests/testelecraft.c:4415`, `4509`).
- `hamlib-bridge-diff.py`, `hamlib-coverage.py` and `hamlib-diff-audit.py` were not re-run for
  this digest.

### Follow-up re-run (RFPOWER, IC-R75 PBT)

After the three follow-up fixes, `hamlib-level-diff.py` gained `L RFPOWER 0.5 / 0.02 / 0`,
`L PBT_IN -150` and the IC-R75, and was re-run against `SHA=814b01163`: **298 MATCH, 657
BOTH-REFUSE, 81 DIFF** over 1036 rows
([HAMLIB_LEVELS_2026-12-22.json](HAMLIB_LEVELS_2026-12-22.json), overwritten). The 864 rows
from the first run are byte-for-byte unchanged. The 172 new rows were also run with the
`1046dff` client (before the fixes) through `hamlib-set-matrix.py`:

| Rows | Before | Now |
| --- | --- | --- |
| `RFPOWER` on the 10 Icom models, G90 and X6100 (36) | 36 DIFF: `01 27` for 0.5, `00 12` (the 0.05 floor) for 0.02 and 0 | 36 MATCH: `01 28`, `00 05`, `00 00` |
| `RFPOWER 0.02` / `0` on the TS-570D and TS-870S (4) | 4 DIFF (`PC005`) | 4 MATCH (`PC002`, `PC000`); their set_level has no `check_level_param` |
| IC-R75 `PBT_IN -150`, `PBT_IN 0`, `PBT_OUT 1` (3) | 3 DIFF (refused, or sent as 0..1) | 3 MATCH (`01 13`, `01 28`, `02 55`) |
| `RFPOWER` on the other 22 text models (64) | 64 DIFF | 64 DIFF |

The 64 text `RFPOWER` DIFFs are:
- **`0.02` and `0` (44 rows):** Hamlib refuses under the model's `level_gran` minimum
  (`check_level_param`, `misc.c:1131`); we send it. Before, we sent the 0.05 floor, which was
  also a DIFF. The FT-450, FT-2000 and FTDX-5000 pass `0.02` (minimum 5/255) and then fail on
  the simulator. Follow-up below.
- **`0.5` (16 rows) are simulator artefacts:** the newcat simulators don't answer `PC` (Hamlib
  "Protocol error"); TS-480/TS-2000/TX-500 Hamlib reads a power_max of 0 from the simulator
  and sends `PC000`; TS-990S/PowerSDR read-modify-write against the simulator's `PC`. The
  TS-450S and TS-850S have no RFPOWER in Hamlib ("Feature not available").
- **Elecraft K3 (3 rows):** Hamlib sends the extended `PCnnnr` form scaled by the radio's
  maximum (`k3.c:2673-2676`, `PC0551` for 0.5); we send `PCnnn` watts. This predates the digest.

**Re-run after the Kenwood/newcat RFPOWER minimum and the K3 `PCnnnr` port** (same reference
build, JSON overwritten again): **301 MATCH, 698 BOTH-REFUSE, 37 DIFF** over 1036 rows. 41
`RFPOWER 0.02`/`0` rows moved from DIFF to BOTH-REFUSE (`RPRT -1` on both sides, or `-11` on the
TS-450S/TS-850S, which also covers their `0.5`), and the three K3 rows moved to MATCH (`PC0551`,
`PC0220`, `PC0000`). No other row changed verdict. The 37 DIFFs are the 17 from 2026-12-07
(Yaesu `ANTIVOX` menus, FT-991 `BKIN_DLYMS`, TS-590S/SG `SLOPE_*`) and 20 `RFPOWER` rows that
depend on what the simulator answers:
- 12 at 0.5 and 3 at 0.02 on newcat and TS-590S/SG models: Hamlib reports "Protocol error"
  after its own check passes. simyaesu, simft991 and simts590 have no `PC` handler. simftdx101
  has one, and the FTDX-101D/FTDX-10 failure there was not investigated. The 0.02 rows are the
  FT-450, FT-2000 and FTDX-5000, whose 5/255 minimum lets 0.02 through, as ours does.
- TS-480SAT, TS-2000 and TX-500 at 0.5: Hamlib reads a `power_max` of 0 from simkenwood and
  sends `PC000`.
- TS-990S and PowerSDR at 0.5: Hamlib reads `PC` back from the simulator for its range
  (read-modify-write).

`hamlib-level-diff.py` compares set frames only. The `l RFPOWER` and `l PBT_IN` reads are
covered by `PowerUnitsTests` and `IcomR75PassbandTuningTests`, with expected strings computed
by the same C expressions as Hamlib (`(float)code/255` printed with `%f`).

### Power conversion and the remaining level DIFF rows (branch `parity/power-and-diff-rows`)

Measured against the same reference build (`SHA=814b01163`). Line numbers are at that revision.

**Newcat `RFPOWER` rounding.** `newcat_set_level` sends `(int)((val.f / step.f) + 0.5f)`
(`newcat.c:4180`); we truncated watts. We now compute the same float expression with the
model's step (1/100, or 1/200 on the FTDX-101MP, `ftdx101mp.c:121`): `L RFPOWER 0.507` is
`PC051;`. The FT-450, FT-2000, FTDX-5000 and FTDX-9000 keep watts against Hamlib's 1/255 step
(`level_gran_yaesu.h:47`), because their CAT manuals take `PC` in watts. That is the only
newcat `RFPOWER` divergence left.

**rigctld `power2mW` / `mW2power`.** Ported per backend in `HamlibPowerConversion`, with the
TX ranges of every catalog radio generated by `Scripts/generate-hamlib-power-table.py`:

| Hamlib routine | Radios | What it does |
| --- | --- | --- |
| `rig_power2mW` (`rig.c:7462-7513`) | generic | 0...1 check, the first TX range holding the frequency and mode (state list, then caps lists 1-5), `%.0f` of `power * high_power`; off every range `RPRT -1` |
| `rig_mW2power` (`rig.c:7536-7587`) | generic, K3/KX | 0 mW is `RPRT -1` for every backend (`7545`); state list only; a clamped result returns `RIG_ETRUNC` positive (`7586`), printed `RPRT 10` |
| `rig_init` (`rig.c:1228-1236`) | IC-706/706MKII, TH-D72/D72A/D74, TS-950S/SDX, TT-550 | RX list 1 is empty, so the state TX list is RX list 2 (`1233`, power -1): `power2mW` answers -1 or 0 and `mW2power` `RPRT 10` |
| `icom_power2mW` / `icom_mW2power` (`icom.c:9369-9421`) | IC-705, IC-905, IC-9700, IC-7300, IC-7300MK2 | TX list 1 only, 100 W when nothing matches, truncated; `mW2power` over 100 W is `RPRT -1`, otherwise `/ 100000` |
| `newcat_power2mW` / `newcat_mW2power` (`newcat.c:3546-3716`) | Yaesu newcat | 200 W for `ID` 0252/0362/0101/0102, 400 W for 0103, else 100 W (the FTDX-101MP's 0682 too); `mW2power` is not clamped |
| `k3_power2mW` (`k3.c:2443-2453`) | K3, K3S, KX2, KX3 | `%.0f` of `power * k3_get_maxpower * 1000` |
| `k4_power2mW` / `k4_mW2power` (`k3.c:2461-2479`) | K4 | `lround`; above the nominal maximum `RPRT 10` (`2478`) |
| `ft817_*` (`ft817.c:2042-2058`) | FT-817, FT-818 | 6 W full scale, `(int)` truncation, no clamp |

Divergence: rigctld closes the client after the positive `RPRT 10` (`rigctld.c:1659` loops only
while the code is 0 or a soft negative error). We print the same `RPRT 10` and keep the
connection. `Scripts/hamlib-power-diff.py` sends 30 `power2mW` and 28 `mW2power` commands to
every serial catalog radio and compares the value or return code:
**7540 MATCH, 0 DIFF, 58 SKIPPED** over 130 radios
([HAMLIB_POWER_2026-12-22.json](HAMLIB_POWER_2026-12-22.json)). The skipped radio is the
"Ten-Tec Orion II (TT-599)" alias in `hamlib-coverage.py`, which is not a catalog name. The script
leaves out the FTX-1 (its head-scale path, unchanged here) and the SmartSDR slices.

**Icom power read-back.** `setPower(50)` sent `01 27` and `power()` read 127 as 49%. It now sends
Hamlib's nearest code (`icom_level_code`, `icom.c:3405-3418`: `01 28`) and reads the nearest
percentage of `(float) code / 255` (`icom.c:4942`), so every whole percentage reads back
unchanged. The other Icom percent levels (mic gain, compressor, monitor, VOX gain) still
truncate; see ROADMAP.

**The 17 long-standing level DIFF rows.**
- **Yaesu `ANTIVOX` (12 rows): simulator artefact.** simyaesu always answers `ID0570;`, the
  FT-991 (`simulators/simyaesu.c:140`), and newcat picks the `ANTIVOX` menu by that ID
  (`antivox_cmd_table`, `newcat.c:243-271`). Our per-model menus are that table's: FT-891
  `EX1619`, FT-950 `EX117`, FT-2000 `EX042`, FTDX-1200/FTDX-3000 `EX183`, FTDX-5000 `EX176`. The
  harness relay now rewrites the `ID` reply to the model under test (`simyaesu@id=NNNN`), and all
  12 rows match.
- **FT-991 `BKIN_DLYMS` (1 row): Hamlib bug; we keep ours.** `ft991.h:57` advertises the level
  with a 30...3000 ms range (`level_gran_yaesu.h:29`), but `newcat_set_level` and
  `newcat_get_level` have no case for it and fall to `default: RETURNFUNC(-RIG_EINVAL)`
  (`newcat.c:4972-4973`). We send `SD0300;`, which is exactly what Hamlib's own `BKINDL` path
  writes on the FT-991 (`SD%04d` milliseconds, `newcat.c:4655-4669`). Worth reporting upstream.
- **TS-590S/SG `SLOPE_LOW 300` / `SLOPE_HIGH 2400` (4 rows): harness artefact.**
  `kenwood_find_slope_filter_for_frequency` (`kenwood.c:3899-3955`) takes the mode from the cache;
  one-shot `rigctl` has none, so it treats 300 Hz as a raw index and refuses it
  (`kenwood.c:4217-4251`). With a `m` read earlier in the same `rigctl` session, Hamlib sends
  `SL04;` and `SH07;` (tables at `ts590.c:1675-1719`), our bytes. Checked by hand; the harness
  still runs one command per process, so the rows stay DIFF.

**FTDX-101D / FTDX-10 `RFPOWER`: simulator artefact.** simftdx101 answers `PC50;` unpadded
(`simftdx101.c:202`), and `newcat_set_cmd_validate` compares the read-back with `strcmp`, retries
and returns "Protocol error". The relay's `pc3` quirk pads the reply; Hamlib then sends `PC050;`
and `PC051;` (0.507), ours. simyaesu and simft991 have no `PC` handler at all; the `pcecho` quirk
answers `PC;` with the last value written.

**Level harness re-run** ([HAMLIB_LEVELS_2026-12-22.json](HAMLIB_LEVELS_2026-12-22.json),
overwritten; an `RFPOWER 0.507` row was added for each of the 37 radios): **344 MATCH, 701
BOTH-REFUSE, 28 DIFF** over 1073 rows, from 301 / 698 / 37 over 1036. On the 1036 old rows, 19
moved from DIFF to MATCH (12 `ANTIVOX`, 7 newcat `RFPOWER 0.5`), no other verdict changed, and no
MATCH row changed bytes. The new rows are 24 MATCH, 3 BOTH-REFUSE and 10 DIFF. The 28 DIFFs:

| Rows | Reason |
| --- | --- |
| FT-450, FT-2000, FTDX-5000 `RFPOWER 0.5 / 0.02 / 0.507` (9) | Known divergence: Hamlib's 1/255 step gives `PC127;`/`PC005;`/`PC129;`; we send watts |
| FT-991 `BKIN_DLYMS 300` (1) | Hamlib bug, above |
| TS-590S/SG `SLOPE_LOW` / `SLOPE_HIGH` (4) | Cold mode cache in one-shot `rigctl`, above |
| TS-590S/SG `RFPOWER 0.5 / 0.507` (4) | simts590 has no `PC` handler; Hamlib "Protocol error" |
| TS-480SAT, TS-2000, TX-500 `RFPOWER 0.5 / 0.507` (6) | Hamlib's scale (`priv->power_max`, `kenwood.c:4044-4060`) is 0 against simkenwood, so it sends `PC000;`; it probes only when `rig_get_mode` succeeds with a new mode. Not traced further |
| TS-990S, PowerSDR `RFPOWER 0.5 / 0.507` (4) | Hamlib probes the range by writing `PC000;` and `PC255;` and reading back (`kenwood.c:3731-3880`); the simulator accepts 255, so the scale is the simulator's, not the radio's |

## Bench checks before v1.6.0

In addition to the checks listed in [PARITY_STATUS_2026-12-14](PARITY_STATUS_2026-12-14.md):

| Radio | Check | Why |
| --- | --- | --- |
| IC-7100, IC-7600, IC-9700 | Set AF/RF/SQL through rigctld (`L AF 0.5`) and read back | The code sent for 0.5 is now 128, not 127. `L RFPOWER 50` must now return `RPRT -1` |
| IC-7100, IC-7600, IC-9700 | rigctld `L RFPOWER 0.5`, then `l RFPOWER` and the front-panel power | Now sends code 128 (`14 0A 01 28`) instead of 50% = 127, and reads `0.501961`, not `0.500000` |
| IC-7100, IC-7600, IC-9700 | `setPower(50)` then `power()` through the library | Now sends `14 0A 01 28` (was `01 27`) and must read back 50, not 49 |
| Any newcat radio (FT-991, FTDX-10, ...) | rigctld `L RFPOWER 0.507` | Now `PC051;` (was `PC050;`); not hardware-verified |
| IC-7600 (dummy load) | rigctld `L RFPOWER 0`, then `l RFPOWER` | Sends `14 0A 00 00` (was raised to 0.05); the radio's own minimum applies, and the read is no longer floored at 0.050000 |
| IC-R75 (any owner) | rigctld `L PBT_IN -150`, `l PBT_IN`, and the same at +1280 | Hz now go out as code `(Hz / 10) + 128` (`14 07 01 13`); the knob should move to -150 Hz and read back `-150.000000`. Not hardware-verified |
| TS-590SG or any 0.05-minimum Kenwood/newcat radio | rigctld `L RFPOWER 0.04`, then `L RFPOWER 0.05` | `RPRT -1` and nothing sent, then `PC005` |
| K3 / KX3 (any owner) | Connect, `L RFPOWER 0.5`, `l RFPOWER`, disconnect | Connect sends `K2;` and `K22;`; the set is `PCnnnr` (`PC0551` with a KPA3); disconnect restores the `K2` level. Not hardware-verified |
| IC-9700 (LAN) | Open, close and reopen several times in a row | The receive tracker now drops packets addressed to another client |
| K2 | Connect and disconnect; `get_dcd` unchanged | Connect now reads `AI;` and disconnect writes it back |
| ID-51A Plus | `ID51Validator` (bench run sheet v1.6.0 step 7.3) | Hardware-verified and on the same Icom receive loop as the IC-7100, IC-7600 and IC-9700, so the single-`FE` restore of the 2026-12-14 digest reaches it, as do the 2026-12-24 controller cache changes. Added 2026-12-24: the earlier sheet said nothing in this release reached it |
| IC-7600, IC-7100, IC-9700 | Program a channel from the front panel (name, tone), then `getMemoryChannel(n)` through the library; read a blank channel too | IC-7600: `1A 00 00 0n` must decode frequency, mode, filter, tone and name (blank: `commandFailed`). IC-7100 / IC-9700: emulated read (`08`, `08`, `03`/`04`, `07`) of the selected bank or band; the radio is left in VFO mode on the channel |
| IC-7300MK2 (any owner) | Same as above, plus a split channel | `1A 00` record from the CI-V guide p. 17; the transmit frequency must come back as `txFrequency`. Not hardware-verified |

The K3, K3S and K4 changes are on radios that aren't hardware-verified. A K3/K3S owner should
confirm `IC` squelch and the `RA` dB values, and a K4 owner `NB$` with VFO B selected.

## Follow-ups (not blocking)

- ~~Icom `RFPOWER` through the bridge still goes through the percentage API.~~ **Done:**
  `.rfPower` is an Icom Hamlib-unit level (`14 0A`), so `L RFPOWER 0.5` sends `01 28`
  (`icom.c:3781`, `3946-3948`) and `l RFPOWER` prints `(float) code / 255` (`icom.c:4942`),
  on Xiegu too, with the G90's read clamped at 1.0 (`xiegu.c:1548-1556`).
- ~~The bridge still raises `RFPOWER` below 0.05 to 0.05.~~ **Done:** the floor is gone on
  set and read. Per backend at `814b01163`: Icom/Xiegu send the code as is (`icom.c:3781`),
  K3/KX send `val * maxpower` (`k3.c:2673-2674`), the Orion `val * 100` (`orion.c:1202`), and
  none raises a low value. `kenwood_set_level` and `newcat_set_level` refuse a value under the
  model's `level_gran` minimum (`check_level_param`, `misc.c:1131`, from `kenwood.c:4020` and
  `newcat.c:4168`; 0.05 in `level_gran_kenwood.h:53`, 0.025 in `ftdx101mp.c:121`, 5/255 in
  `level_gran_yaesu.h:47` for the FT-450, FT-2000, FTDX-5000 and FTDX-9000; the FT-450D is 0.05, `yaesu.c:72`), and `kenwood_set_level` also
  clamps the watts to the radio's reported minimum (`kenwood.c:4058`). That refusal is still a
  follow-up: the bridge sends the value.
- ~~The IC-R75's `PBT_IN`/`PBT_OUT` are in Hz in Hamlib, but we encode them as 0..1.~~
  **Done:** set sends `(int)(Hz / 10 + 128)` capped at 255 (`icom.c:3767-3777`), read gives
  255 as +1280 Hz and otherwise `(code - 128) * 10` (`icom.c:4951-4968`). Hamlib declares
  ±1280 Hz (`icr75.c:140-141`) but doesn't enforce it; it caps above and would send a negative
  code as malformed BCD at -1290 Hz and below, which we refuse. The bridge skips its 0..1
  window for levels the radio takes in another unit (`RigController.hamlibLevelUnit(_:)`).
- ~~Kenwood and Yaesu newcat `RFPOWER` below the model's `level_gran` minimum.~~ **Done**
  (`HamlibRFPowerLimit`). Survey of each bridged model's Hamlib set path at `814b01163`:

  | Hamlib set path | Models | RFPOWER check | Bridge answer below the minimum |
  | --- | --- | --- | --- |
  | `kenwood_set_level` (`kenwood.c:4020`), directly or as RFPOWER default (`ts2000.c:516-517`, `ts480.c:427`, `ts590.c:682`, `ts890s.c:54`, `flex6xxx.c:726-727`) | TS-2000, SDR-Console, TS-480SAT/HX, QCX/QDX, TS-590S/SG, TS-890S, TS-990S, TX-500, PowerSDR, Thetis | 0.05 ... 1 (`level_gran_kenwood.h:53`) | `RPRT -1` |
  | `kenwood_set_level` (`k2.c:240`) | Elecraft K2 | 0.05 ... 1 (`level_gran_elecraft.h:28`) | `RPRT -1` |
  | `flex6k_set_level` | FlexRadio 6000 | above 1.0 only (`flex6xxx.c:757`) | sent |
  | `ts570_set_level`, `ts870s_set_level`, `pihpsdr_set_level` | TS-570D/S, TS-870S, PiHPSDR | none (`ts570.c:379-383`, `ts870s.c:275-278`, `pihpsdr.c:819-822`) | sent |
  | no RFPOWER in `has_set_level` (`settings.c:90-92`) | TS-450S, TS-690S, TS-850S, TS-940S, TS-950S/SDX | `-RIG_ENAVAIL` | `RPRT -11` for any value |
  | `newcat_set_level` (`newcat.c:4168`) | FT-450D (`yaesu.c:72`), FT-710, FT-891, FT-950, FT-991/A, FTDX-10, FTDX-101D, FTDX-1200, FTDX-3000 | 0.05 ... 1 | `RPRT -1` |
  | `newcat_set_level` | FTDX-101MP | 0.025 ... 1 (`ftdx101mp.c:121`) | `RPRT -1` |
  | `newcat_set_level` | FT-450, FT-2000, FTDX-5000, FTDX-9000 | `(float)(5.0/255.0)` ... 1 (`level_gran_yaesu.h:47`) | `RPRT -1` |
  | `ftx1_set_power` | FTX-1 | none (its own head minimum, already ported) | unchanged |

  The comparison is `check_level_param`'s: `float` against `float`, no epsilon, on the value
  as typed (before any clamping). Also refused above 1.0. `kenwood_set_level`'s later clamp
  to the radio-reported `power_min` watts (`kenwood.c:4058`) is not reproduced.
- ~~Elecraft K3 `RFPOWER` uses the extended `PCnnnr` form.~~ **Done** for the K3, K3S, KX2 and
  KX3: the fraction is over `k3_get_maxpower` (`k3.c:2387-2439`: 110 W with `P` in `OM`, the
  KX band limit from `BN`, else 15 W), written as `PCnnnr` with `%03.f` of the `float` product
  (`k3.c:2673-2676`) and read from `PCnnn`/`PCnnnr` (`k3.c:3048-3075`). Because `PCnnnr`
  needs K22, connect now reads `K2;`, sends `K22;` and disconnect restores the level
  (`elecraft.c:170-190`, `411-415`). Hamlib does that on every Elecraft but the XG3; we do it
  only on these four (the K2 is hardware-verified and the K4 has its own `PCX` path).
  `setPower(_:)` on these four also writes `PCnnnr`. `power2mW` still uses the catalog maximum
  (Hamlib's `k3_power2mW` uses `k3_get_maxpower`).
- Elecraft `selectVFO` sends `FR`/`FT`. Hamlib's `k3_set_vfo` only records the selection.

## Addendum: upstream `814b01163..ba5c3640c` (triaged 2026-12-24)

Seven commits, all dated 2026-12-23, all in Hamlib's core (`src/rig.c`, `src/cache.*`,
`src/settings.c`, `src/tones.c`, `src/stream.*`, `src/event.c`, `src/misc.c`) and tests. They
are the core half of Hamlib PR #2429 (Main and Sub cached separately from A and B). Nothing
under `rigs/` changed, and no backend sets the new declaration
(`rig_set_independent_main_sub_vfos`), so no radio behaves differently yet. The IC-9700 half of
#2429 is still open.

| Commit | Change | For us |
| --- | --- | --- |
| `afa876031` | Cache grouped by VFO (refactor) | Not applicable |
| `31e7ebc89` | Tests | Not applicable |
| `4ec803a7f` | Shared temporary VFO selection and restore; error paths kept (`rig.c:516-525`) | Already matches |
| `f09ee10d7` | Stream cancellation callback | Not applicable (no streaming) |
| `0953ba60c` | A backend can declare its own A and B on Main and Sub | Decide when #2429's Icom half merges |
| `2aca5db18` | Main/Sub cache entries, with overlap invalidation (`cache.c:171-245`, `1076-1081`) | Port the idea; see below |
| `ba5c3640c` | Poller detects Main/Sub changes (`event.c:231`) | Not applicable (no multicast) |

Every behaviour change is gated on a flag no backend sets, so no wire output should change.
Measured on 2026-12-24 against a build of `ba5c3640c`: no row changed verdict
([PARITY_STATUS_2026-12-24](PARITY_STATUS_2026-12-24.md)).

Reading `2aca5db18` against our cache found a gap of our own, fixed the same day (see below). The
cache keys are `freq_<vfo>` and `mode_<vfo>`, a write invalidates only its own key
(`RigController+Frequency.swift:27`, `+Mode.swift:24`), and `selectVFO` invalidates nothing
(`+VFO.swift:16`). On the IC-9700, `.a` and `.main` can name the same register, so for the
0.5 s cache lifetime:

- `frequency(.a)`, `setFrequency(_, .main)`, `frequency(.a)` returns the old frequency;
- `frequency(.a)`, `selectVFO(.sub)`, `frequency(.a)` returns the Main band's frequency for
  what is now Sub's VFO A.

Fixed 2026-12-24 (`RigController+CacheInvalidation.swift`): a frequency or mode write drops the
whole `freq_*` or `mode_*` family, and `selectVFO`, VFO operations and memory select/write/clear
also drop the receiver-scoped settings. Transceive frames were stored under `.a` whichever VFO
was selected, which a test confirmed; they now invalidate the cache instead. Mock-tested.

The same review found that our Icom select-then-operate does not restore the previous VFO, as
Hamlib does (`icom.c:1786-1787`). That is not changed yet: section 9 of
[BENCH_RUN_SHEET_v1.6.0](BENCH_RUN_SHEET_v1.6.0.md) measures it on the IC-9700 first.

Watched upstream PRs, all still open on 2026-12-24: #2431 (IC-9700 satellite-mode writes),
#2381 (Icom LAN reconnect), #2429 (Icom half), #2432 (flex6xxx split and CW-R).
