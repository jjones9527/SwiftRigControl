# Hamlib parity status for v1.5.1 (2026-12-14)

> Superseded by [PARITY_STATUS_2026-12-22](PARITY_STATUS_2026-12-22.md) (digest to `814b01163`).

Supersedes [PARITY_STATUS_2026-12-08](PARITY_STATUS_2026-12-08.md), which recorded the v1.5.0
release against Hamlib `75706af`. This page covers the upstream digest `75706af`..`c615128f2`
(64 commits), what was ported, what was skipped and why, what needs a decision, and which radios
need a bench check.

**Measured Hamlib revision:** upstream master `c615128f2` (2026-12-13; pulled 2026-12-14,
nothing newer). The reference build at `.build/HamlibParityReference` was rebuilt from the same
commit and `rigctl --version` reports `SHA=c615128f2`. Hamlib lines cited below are at that
revision.

**Where the code is:** branch `parity/hamlib-digest-2026-12-14`, on top of `main` `2e780c5`
(PR #91). It is not merged or pushed. The ports were made on four branches and merged with no
conflicts: `digest/bridge`, `digest/qmx`, `digest/elecraft` and `digest/ftx1`. The Icom fix was
committed directly. The QRP Labs QCX/QDX definition is on a separate branch
(`radio/qrplabs-qdx`) and is not part of this digest.

**Evidence:** every port has a MockTransport test that was run against the old code first and
failed there, apart from a few that guard the new behaviour and are listed with their tests.
`swift build -Xswiftc -warnings-as-errors` is clean, and `swift test` passes 2348 tests in 224 suites.
**Nothing here is hardware-verified.**

## Summary

| Area | Ported | Already matches | Not applicable | Needs decision |
| --- | --- | --- | --- | --- |
| Icom CI-V framing | `1d925e133` single-`FE` replies and echoes (serial) | — | `765904d4a` raw `w`/`W` passthrough | Whether to implement `w`/`W` at all |
| Icom LAN | — | `8ba7f6ba7` SIGPIPE, `ae9e12cd3` high fds | `fe388f2ab` TX audio drain | — |
| Elecraft K4 | `c7f2f3f0a`, `d5b95d29e`, `5ea476381` (partial) | `c926cfe5c` reverse RTTY | — | `OM` `P` meaning; cache `OM` at connect |
| QRP Labs QMX | `cd545fb9f`, `0c7609ec3`, `fa018a65c` (partial) | — | `c5c50731d` (pure move) | SSB width API, `preferredDataMode`, cache invalidation |
| rigctld bridge | `11a3d065b` `get_vfo_list`; `c615128f2` antenna range | `c615128f2` reopen policy, reply delivery | Windows, stream, rotctl commits | Send timeout, extended-mode error header, `set_channel` prompts, `get_modes` |
| Yaesu FTX-1 | 13 commits (exchange integrity, power and offset rounding, ENAVAIL with no head) | 2 | 15 | `9c1ad5fac` / `ce7af9e01` (lower `PC` read-back, battery probe) |
| Core (`src/`) | — | `1928e45c0` frequency overflow, `56d81bedc` credential logging | stream, conf, event-loop, ADAT and Alinco commits | — |

## Triage of every commit

Labels: **port** (done here, with a test), **already-matches** (our code already behaves like the
fixed Hamlib), **not-applicable** (we don't have the feature, or it is Hamlib-internal),
**needs-decision** (not implemented; the owner decides).

| Commit | Date | Area | Label | Reason |
| --- | --- | --- | --- | --- |
| `a5b3515d6` | 2026-12-12 | Icom CI-V | not-applicable | Merge of `765904d4a` |
| `765904d4a` | 2026-04-04 | Icom CI-V | not-applicable | Raw `w`/`W` passthrough fix. Our bridge answers `send_cmd`/`send_cmd_rx` with `RPRT -11` by design (`RigctldCommandParser+Session.swift:13-25`); implementing it is a feature decision |
| `1d925e133` | 2026-12-06 | Icom CI-V | port | Serial/USB: a single-`FE` frame addressed to `E0`/`00` and a shortened echo that matches the sent frame are now accepted (`IcomCIVProtocol+SinglePreamble.swift`; `frame.c:187-197,338-342`). LAN already restored the byte (`IcomLANSession+Receive.swift:198-204`) |
| `fe388f2ab` | 2026-12-04 | Icom LAN | not-applicable | TX audio drain; we carry CAT only (`IcomLANTransport.swift:9`) |
| `cc6e7dade` | 2026-12-09 | Icom LAN | not-applicable | Hamlib test timing only |
| `8ba7f6ba7` | 2026-12-04 | Icom LAN | already-matches | Each attempt uses a plain UDP socket, `connect()`ed, with `SO_NOSIGPIPE` set (changed 2026-12-25; it was an `NWConnection`, `IcomLANSocket.swift:43,143,153`); the raw socket in `reserveLocalPorts` never sends |
| `ae9e12cd3` | 2026-12-09 | Icom LAN | already-matches | No `select`/`fd_set` anywhere in `Sources/`; serial reads are non-blocking; network I/O is a plain UDP socket per attempt with one reader thread and a 100 ms receive guard, no `select` (changed 2026-12-25; it was an `NWConnection`) |
| `5ea476381` | 2026-12-09 | Elecraft K4 | port (partial) | rigctld `X` writes VFO B mode and restores the observed split (`k3.c:1726`); mute confirmed by one `AG` read (`k3.c:3195`); VOX reply checked against the mode group (`k3.c:3372-3442`). NB on/off already matched; VFO-B mute/NB not applicable (no VFO argument in our function API) |
| `d5b95d29e` | 2026-12-09 | Elecraft K4 | port | Nominal 10 W / 110 W scale from `OM`, `PCX` units, `PCnnnL/H` writes, refused on a transverter band (`k3.c:2412-2511`). K4-only (`ElecraftProtocol+K4Power.swift`) |
| `c7f2f3f0a` | 2026-12-07 | Elecraft K4 | port | Frequencies 100 kHz to 99,999,999,999 Hz read back and confirmed; out-of-range refused before I/O (`k3.c:1434-1437`) |
| `c926cfe5c` | 2026-12-06 | Elecraft K4 | already-matches | RTTY-R already sends `MD9` + `DT2` (`ElecraftProtocol+Mode.swift:127`; `k3.c:1287`) |
| `8b50cb1d2` | 2026-12-09 | Elecraft | not-applicable | Hamlib test synchronisation only |
| `fa018a65c` | 2026-12-05 | QRP Labs QMX | port (partial) | `MD;` confirmation, `SP`/`FR`/`FT` split routing with retry, global levels, split mode via VFO B (`qmx.c:236-241,293-321,404-451,627-628`). SSB filter width needs a passband API: needs-decision |
| `0c7609ec3` | 2026-10-03 | QRP Labs QMX | port | `MD6` PKTUSB / `MD9` PKTLSB sideband (`qmx.c:113-122`) |
| `c5c50731d` | 2026-10-03 | QRP Labs QMX | not-applicable | Pure move of the driver from `ts480.c` to `qmx.c` |
| `cd545fb9f` | 2026-10-03 | QRP Labs QMX | port | Mode table, refused modes, `MD8` unsupported, `FR2` split on, `FR`-based split off and `get_vfo` (`qmx.c:113-122,170,208-210,335-390`) |
| `c615128f2` | 2026-12-14 | rigctld | port (partial) | `set_ant` 1...32 / `get_ant` 0...32 checked before the rig (`rigctl_parse.c:218,5665,5687`). Reopen policy and whole-reply delivery already match (`RigControlServer.swift:448-560`). 2 s client send timeout: needs-decision |
| `4281c89b0` | 2026-12-11 | rigctld | not-applicable | Merge of `5764964b5` |
| `11a3d065b` | 2026-12-06 | rigctld | port (partial) | `get_vfo_list` ends with the separator only (`rigctl_parse.c:3490`). `get_modes` / `get_mode_bandwidths` and their reverse-mode passbands are not implemented (`RPRT -11`) |
| `9e405e9db` | 2026-10-21 | rigctld | not-applicable | UDP audio stream sends; no `stream_*` commands |
| `5764964b5` | 2026-09-09 | rigctld | not-applicable | Windows (MinGW) double close |
| `ca5221c35` | 2026-11-27 | rotctl | not-applicable | Rotators are out of scope |
| `2520bcabf` | 2026-12-12 | Yaesu FTX-1 | not-applicable | Merge of the menu-units series |
| `511f01002` | 2026-12-12 | Yaesu FTX-1 | not-applicable | Merge of the power-fix series |
| `65085e27f` | 2026-12-11 | Yaesu FTX-1 | port | `PC` exchange opens with `AI;`; unrequested frames skipped |
| `1d9922e06` | 2026-12-11 | Yaesu FTX-1 | not-applicable | Comment only |
| `76082c81c` | 2026-12-11 | Yaesu FTX-1 | port | Resync before dial-step and offset reads and sets |
| `72d2200d2` | 2026-12-11 | Yaesu FTX-1 | port | Resync before menu reads (tuner type); address check already in place |
| `c538a25b6` | 2026-12-11 | Yaesu FTX-1 | not-applicable | C `int` overflow; Swift `Int` is 64-bit |
| `4ddd3c7d1` | 2026-12-11 | Yaesu FTX-1 | port | Resync after a `PC` exchange that stopped early |
| `62747ef3c` | 2026-12-11 | Yaesu FTX-1 | not-applicable | Comment only |
| `ad79815df` | 2026-12-11 | Yaesu FTX-1 | not-applicable | NEWS text |
| `86e354fe0` | 2026-12-11 | Yaesu FTX-1 | not-applicable | APRS menu addresses we don't expose |
| `34d662936` | 2026-12-11 | Yaesu FTX-1 | not-applicable | Exposes new ext parms |
| `7794ae412` | 2026-12-11 | Yaesu FTX-1 | port | Dial step set through the checked path; a held FM step 4-6 accepted |
| `a8b4d4fd3` | 2026-12-11 | Yaesu FTX-1 | port | Resync with rotating marker menu items so a late reply can't pass for a later EX exchange |
| `d737b6f90` | 2026-12-11 | Yaesu FTX-1 | port | Checked EX menu-setting exchange, including the `?;`-but-held rule |
| `cf888ef50` | 2026-12-11 | Yaesu FTX-1 | not-applicable | CAT-port menu flags; we don't write those items |
| `43ec6ab0e` | 2026-12-11 | Yaesu FTX-1 | not-applicable | Ext-parm factory defaults |
| `00e52ede1` | 2026-12-11 | Yaesu FTX-1 | not-applicable | Ext-parm step metadata |
| `fa61aaf89` | 2026-12-11 | Yaesu FTX-1 | port (partial) | Repeater offset rounds to the menu step; other items not exposed |
| `dceead590` | 2026-12-11 | Yaesu FTX-1 | not-applicable | Digit widths for menu items we don't expose |
| `654d9b2c4` | 2026-12-11 | Yaesu FTX-1 | not-applicable | Field MAX POWER ext-parm units (menus not exposed); our offset ranges already matched |
| `299bdb1f5` | 2026-12-11 | Yaesu FTX-1 | not-applicable | Removes unused Hamlib menu helpers |
| `ce7af9e01` | 2026-12-10 | Yaesu FTX-1 | needs-decision | Tests for the `9c1ad5fac` menu checks |
| `f3ee70597` | 2026-12-10 | Yaesu FTX-1 | port | Late reply can't end a later `PC` exchange (implemented as the `4ddd3c7d1` resync that replaced it) |
| `a0dc55d87` | 2026-12-10 | Yaesu FTX-1 | port | `power2mW`/`mW2power` return ENAVAIL with no head; one head per reading |
| `2aedba782` | 2026-12-10 | Yaesu FTX-1 | not-applicable | Readme/NEWS text |
| `669596180` | 2026-12-10 | Yaesu FTX-1 | already-matches | 10 W Field scale with no open-time probe |
| `9c1ad5fac` | 2026-12-10 | Yaesu FTX-1 | needs-decision | Explains a lower `PC` read-back from the MAX POWER menus and probes the battery limit by writing power; tied to head detection |
| `5ee2c622a` | 2026-12-10 | Yaesu FTX-1 | port (partial) | Strict `PC1ddd`/`PC1d.d`/`PC2ddd` parsing, `?;` rejected, read-back above the setting rejected. Lower read-back: see `9c1ad5fac` |
| `45f4290b5` | 2026-12-09 | Yaesu FTX-1 | not-applicable | Rebuilds Hamlib's per-head caps; we hold no head state |
| `a52850917` | 2026-12-09 | Yaesu FTX-1 | port | SPA-1 power rounds to the radio's step; Field stays in tenths; non-finite refused |
| `8e7062d1a` | 2026-12-09 | Yaesu FTX-1 | not-applicable | Merge of `8dc5d39e1` |
| `8dc5d39e1` | 2026-12-07 | Yaesu FTX-1 | already-matches | Battery scale superseded by `669596180`'s 10 W Field scale, which we already use |
| `f7a5c8783` | 2026-12-13 | Core | not-applicable | Stream ring buffer; no audio streaming |
| `a1cb13b99` | 2026-12-13 | Core | not-applicable | `stream_resample_quality` config |
| `56d81bedc` | 2026-12-13 | Core | already-matches | Icom LAN passwords are never logged or put in an error description (`IcomLANConfiguration.swift:11`) |
| `5c4e9929e` | 2026-12-04 | Core | not-applicable | Hamlib's event poll thread. Related note: `RadioStateCache` ages entries by wall clock (`RadioStateCache.swift:40`); follow-up |
| `40c42a587` | 2026-12-09 | Core | not-applicable | Stream codec close; no audio streaming |
| `1928e45c0` | 2026-12-07 | Core | already-matches | The bridge rejects `nan`, `inf` and > 2^53 Hz before conversion (`RigctldDecimal.swift:74,85-89`, tested in `RigctldDecimalParsingTests`); the API takes `UInt64`; no Doppler digit heuristic |
| `9cab68931` | 2026-12-09 | Tests | not-applicable | Hamlib peer-thread test budgets |
| `bff788f95` | 2026-12-09 | ADAT | not-applicable | No ADAT radio in the catalog |
| `ce74e6acc` | 2026-09-21 | Alinco | not-applicable | No Alinco adapter (`RadioDefinition.Alinco.allRadios` is empty) |

## Harness results

All against the reference build at `SHA=c615128f2`, on this branch. "Before" is the latest
committed evidence.

| Harness | Before | Now | Newly refused |
| --- | --- | --- | --- |
| `hamlib-bridge-diff.py` | 76 MATCH, 44 CAPABILITY, 2 DIFF of 122 ([2026-12-02](HAMLIB_BRIDGE_DIFF_2026-12-02.json)) | Same: 76 / 44 / 2; no command changed verdict | 0 |
| `hamlib-icom-lan-diff.py` | 3/3 MATCH ([2026-12-07](HAMLIB_ICOM_LAN_2026-12-07.md)) | 3/3 MATCH | 0 |
| `hamlib-trusdx-diff.py` | 13 MATCH, 3 BOTH-REFUSE, 0 DIFF ([2026-12-07](HAMLIB_TRUSDX_DIFF_2026-12-07.md)) | Same | 0 |
| `hamlib-level-diff.py` | 249 MATCH, 598 BOTH-REFUSE, 17 DIFF ([2026-12-07](HAMLIB_LEVELS_2026-12-07.json)) | Same; no row changed verdict | 0 |
| `hamlib-coverage.py --directions` | 130 radios: 4855 yes, 4809 attempt, 74 local, 857 no, 316 bridge ([8fbfedd, 2026-12-07](HAMLIB_OPERATIONS_8fbfedd_2026-12-07.json)) | 130 radios: 4978 yes, 4768 attempt, 73 local, 779 no, 316 bridge. 98 rows newly accepted (v1.5.0 work after the baseline, plus QMX split mode and PKTUSB/PKTLSB) | 20, none from this digest (see below) |
| `hamlib-diff-audit.py` (IC-7100, IC-7600, IC-9700, K2, K4) | `main` `2e780c5`, same simulators and reference build: 29 MATCH, 90 SET-DIFF, 55 VALUE-DIFF, 60 OURS-ERROR, 20 BOTH-ERROR, 207 SIM-NO-REPLY | 29 MATCH, 89 SET-DIFF, 54 VALUE-DIFF, 62 OURS-ERROR, 20 BOTH-ERROR, 207 SIM-NO-REPLY. Only 5 K4 rows changed; every IC-7100, IC-7600, IC-9700 and K2 row is identical, TX frames included | 2 K4 rows, a simulator gap (see below) |

Notes:
- No harness covers the QMX or the FTX-1 exchange paths. Hamlib has no QMX simulator, and the
  FTX-1 is not in the audit's radio list. Their evidence is the MockTransport suites
  (`QRPLabsQMXHamlibParityTests`, `FTX1ExchangeTests`), which follow `tests/testqmx.c` and
  `tests/testnewcatset.c`.
- `hamlib-bridge-diff.py` masks blank lines, so it scored the old `get_vfo_list` `\n\n` as a
  MATCH. The fix is checked byte for byte in `RigctldFramingTests.vfoListEndsLikeHamlib`.
- **Audit: the two K4 rows that now error** are `L RFPOWER 0.5` and `l RFPOWER`. They send
  `OM;` then `PCX;`, as Hamlib `c615128f2` does (`k3.c:2441`). The simulator answers only the
  old `PC;` (`simulators/simelecraftk4.c:295`), so the `PCX` read times out. Hamlib's own side
  produces no traffic at all against this simulator, so there is nothing to compare. The other
  three changed K4 rows are the ported mute confirmation (`ID;` before `AG`), the `OM;` read
  before `PO;` and the `MD;` read before `VX;`. The audit was limited to the five radios this
  digest touches. Running all 22 radios takes hours, and none of the others share changed code.
- **Coverage: the 20 newly refused rows are all `L METER 0`** on 17 Yaesu newcat radios, the
  TS-2000, the TS-480HX/SAT and SDR-Console. `main` refuses them too (checked with the same
  probe), so they are from v1.5.0, not this digest. They match Hamlib: meter 0 is
  `RIG_METER_NONE`, which `newcat_set_level` (`newcat.c:4443`) and `ts480.c:411-412` refuse with
  `-RIG_EINVAL`. The 2026-12-07 baseline accepted the value by mistake.
- QMX rows changed as the port intends. `get_vfo` reads `FR` (local → attempt). CW and CW-R
  now wait for the `MD;` confirmation, which the fake radio can't give (yes → attempt). Hamlib's
  new caps add AM, USB and LSB rows.
- `hamlib-level-diff.py` needs `simpowersdr`, which `make -C simulators` doesn't build by default:
  run `make -C $HAMLIB_BUILD/simulators simpowersdr` first.

## Needs a decision (owner)

1. **K4 `OM` `P`.** Hamlib reads `P` in the `OM` reply as "PA fitted" and uses a 110 W scale;
   without it the scale is 10 W (`k3.c:2412-2511`). If a stock 100 W K4 doesn't report `P`,
   power above 10 W is refused. Confirm on a K4. Also choose between reading `OM` on every power
   call (what we do now; one extra round trip) and caching it at connect (what Hamlib does).
2. **K4 `setPower(0)`** now throws `invalidParameter`, as in Hamlib; before, it sent `PC000`.
3. **FTX-1 lower `PC` read-back** (`9c1ad5fac`, `ce7af9e01`). Should a read-back below the
   setting be checked against the MAX POWER menus? Hamlib also probes the battery limit by
   writing power one step above it. This is tied to the open head-detection decision from
   2026-12-08; today any lower read-back from the same head is accepted.
4. **QMX**:
   - SSB filter width needs a passband API, so it belongs in a minor release.
   - `preferredDataMode`: keep `.usb` (`MD2`), or use `.dataUSB` (`MD6`, which WSJT-X selects
     in Data/Pkt mode)?
   - Clear the mode cache for both VFOs and update `selected_vfo` after a split change.
   - Bridge `S` with an explicit RX VFO of VFOB: Hamlib returns EINVAL.
5. **rigctld bridge**:
   - Add a send timeout that closes a client which has stopped reading (Hamlib 2 s)?
   - Print the extended-mode header before `RPRT -1` on a parse error?
   - Send the `set_channel` prompts in extended mode?
   - Implement `w`/`W` raw passthrough and `get_modes` / `get_mode_bandwidths`?
6. **Carried over from 2026-12-08:** FTX-1 head detection, KX2/KX3 split-on copy, Icom
   `getMemoryChannel`, and the rest of that page's list. None changed with this digest.

## Bench checks before v1.5.1

The Icom receive path changed (single-`FE` restore in `IcomCIVProtocol.receiveFrame`). It only
changes frames that used to throw, but the IC-7100, IC-7600 and IC-9700 are hardware-verified,
so re-run these steps from the [v1.5.0 bench run sheet](BENCH_RUN_SHEET_v1.5.0.md). The
single-`FE` condition itself can't be provoked on the bench; these are regression checks.

| Radio | Steps | Why |
| --- | --- | --- |
| IC-7100 (USB) | 1.1, 1.2, 1.5, and 2.7 (`IC7100HardwareTests/commandAfterACancelledCommand`) | Echoes every command: the echo-skip path sits next to the new shortened-echo check |
| IC-7600 (USB) | 2.2, 2.6, 2.7 | Reply path under a 20 ms poll, and after a cancelled command |
| IC-9700 (USB) | 3.1, and 2.7 at 145 MHz | Reply path |
| IC-9700 (LAN) | 3.3, 3.4, 3.5 | LAN code is unchanged, but its frames go through the same `receiveFrame` |
| K2 (optional) | 5.1 | Shared `ElecraftProtocol` files changed for the K4. Every new path checks for the K4 first and returns before any I/O on other models, so this is belt and braces |

Every other change (K4, QMX, FTX-1, bridge) is on radios or paths that are not hardware-verified,
and is labelled mock-tested in `CHANGELOG.md`.

## Follow-ups (not blocking)

- `RadioStateCache` ages entries by wall clock (`Date()`), so a clock step can make a cached
  value look fresh or stale. Hamlib moved its poll waits to the monotonic clock (`5c4e9929e`).
  Switch to `ContinuousClock`.
- `RigctldCommandHandler+Channel.swift:99,106` convert a `Double` channel frequency with
  `UInt64(max(x, 0))`, which traps on NaN or infinity. The values come from radio decoders and
  are finite today; harden it anyway.
- `RigctldCommandHandler.swift` is over the 500-line soft cap; split it.
- QMX: `TM` clock through the existing clock trait. Add the QMX to `hamlib-split-diff.py` once
  it has a QMX split style.
- `RigctldWireFormat.swift`'s header still says it was verified against `49d0aeb`; update it at
  the next full bridge measurement.
