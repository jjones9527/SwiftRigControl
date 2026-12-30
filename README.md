# SwiftRigControl

[![CI](https://github.com/jjones9527/SwiftRigControl/actions/workflows/ci.yml/badge.svg)](https://github.com/jjones9527/SwiftRigControl/actions/workflows/ci.yml)
[![Docs](https://img.shields.io/badge/docs-DocC-blue)](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/)
[![Release](https://img.shields.io/badge/release-v1.7.0-blue)](https://github.com/jjones9527/SwiftRigControl/releases/tag/v1.7.0)
[![Last bench run](https://img.shields.io/badge/last%20bench%20run-2026--12--30%2C%205%20radios-lightgrey)](#hardware-verification-status)

A native Swift library for controlling amateur radio transceivers on macOS.

**Current release:** v1.7.0 (2026-12-30). Changes on `main` since then are
listed under `[Unreleased]` in [CHANGELOG.md](CHANGELOG.md).

Ongoing development targets parity across the full catalog and newly released
CAT-capable radios. See the [catalog-wide execution plan](Documentation/PARITY_EXECUTION_PLAN.md)
for remaining work, verification requirements and new-radio intake. This is
an implementation goal; individual model capabilities and hardware verification
status still apply.

## What's new in v1.7.0

Benched on 2026-12-25 on the IC-7100, IC-7600, IC-9700 (USB and LAN), K2, ID-51A Plus and TH-D72A, with operator retests on 2026-12-30 on all but the K2
([results](Documentation/RADIO_VERIFICATION_STATUS.md)); everything else is mock-, fixture- or
simulator-tested. The IC-9700 LAN cable-pull steps were not run. **Upgrading:** on Kenwood and
Yaesu (newcat) radios `getMemoryChannel` / `setMemoryChannel` now read and write the channel's
stored contents instead of recalling it; IF shift throws `unsupportedOperation` on Icom radios
that have no `14 04` command (all but the IC-703, IC-910H and IC-F8101); the rigctld bridge
refuses a level the radio's Hamlib backend does not declare (`L` answers `RPRT -11`, `l` answers
`RPRT -1`); and `\get_parm` prints the value alone, as rigctld does. The full list is under
`[1.7.0]` in `CHANGELOG.md`.

- **Memory channel sets:** `MemoryChannelSet` backs up, restores, diffs and merges memory channels
  as JSON or CHIRP-style CSV (`exportMemoryChannels` / `importMemoryChannels`), with full records
  by bank on the IC-7100 and by band on the IC-9700, and cross tones (`crossToneMode`). The
  IC-9700 reads cross tones but refuses to write them (found on the bench).
- **Unsolicited updates and spectrum scope:** `startUnsolicitedUpdates()` publishes Icom CI-V
  transceive reports on `events`; `startSpectrumScope()` streams `ScopeFrame`s.
- **Satellite work:** the `DopplerCorrection` helper, and the IC-9700 and IC-9100 follow Hamlib in
  satellite mode (mode, split frequency and split mode go to the uplink band).
- **`RigControlServer(eventHandler:)`** reports client connections, every PTT command and slow
  commands; the server no longer runs on the main queue, and `start(port: 0)` picks a free port.
- **Hamlib parity across the catalog:** Icom VFO routing and split, CI-V retries as
  `icom_transaction`, Kenwood connect (`AI`, `ID`, control band), per-radio `\dump_state` ranges,
  filters, modes and level masks, and many per-model fixes. Measured against Hamlib `ba5c3640c`
  and `2d459f237`.
- **Found on the 2026-12-30 bench and fixed:** TH-D72A `\dump_state` advertised RIT and XIT and
  `TIME` was not readable, `\get_parm` added `RPRT 0`, `R None` was read as a VFO, and the IC-9700
  rejected a memory write with a cross tone.

## What's new in v1.6.0

Benched on 2026-12-24 on the IC-7100, IC-7600, IC-9700 (USB and LAN), K2 and ID-51A Plus
([results](Documentation/RADIO_VERIFICATION_STATUS.md)); the TH-D72A was last benched on
2026-12-10, and everything else is mock-, fixture- or simulator-tested. The bench skipped the
IC-9700 LAN cable-pull steps. It found one real bug, fixed in this release (the first bullet).
**Upgrading:** `RigctldCommand` and `HamlibLevel` have new cases, so a `switch` with no `default`
needs new arms. Also: rigctld `w`/`W` raw passthrough is off unless you pass
`RigControlServer(allowsRawCommands: true)`; an out-of-range level (`L RFPOWER 50`) is refused
with `RPRT -1` instead of being clamped to full power; and Icom 0..1 levels and `setPower(_:)`
send the nearest code (50% is code 128, was 127). The full list is under `[1.6.0]` in
`CHANGELOG.md`.

- **Icom no longer stays on the Sub band or VFO B.** Reading or writing Sub (or VFO B) selected it
  and never selected the previous one again, so a Sub read left AF gain, S-meter and memory writes
  acting on Sub. Found on the IC-9700 bench; fixed and re-measured.
- **Safer levels:** rigctld refuses an out-of-range level on every vendor, Icom levels round to the
  nearest code as Hamlib does, and `L RFPOWER 0` is no longer raised to 0.05.
- **Hamlib upstream catch-up** (`75706af`..`814b01163`, re-measured at `ba5c3640c`): Icom CI-V
  frames with one `FE` preamble byte, Icom LAN packets for another client, Elecraft `AI` restore,
  K3/K3S/K4 fixes, IC-7760 attenuator steps and the handhelds' 5 W rating. Mock-tested except
  where the bench note above says otherwise.
- **New radio:** QRP Labs QCX/QDX (definition-only), the 139th catalog entry.
- **rigctld bridge:** `w`/`W` raw passthrough (opt-in), `\get_modes`, `\get_mode_bandwidths`, a 2 s
  client send timeout and per-model `power2mW` / `mW2power`.
- **Icom memory channels:** the IC-7600 and IC-7300MK2 use their manuals' `1A 00` records.
- **`RigControlDynamic` library product** for closed-source apps that must relink under the LGPL.

## What's new in v1.5.0

Benched on 2026-12-09/10 on the IC-7100, IC-7600, IC-9700 (USB and LAN), K2,
TH-D72A and ID-51A Plus ([results](Documentation/RADIO_VERIFICATION_STATUS.md));
everything else is mock-, fixture- or simulator-tested.
**Upgrading:** v1.5.0 adds public enum cases, so a `switch` with no `default`
needs new arms. Most likely to affect you: 12 new `Mode` cases and 7 new
`RigFunction` cases. The full list (also `RigctldCommand`, `AGCSpeed`,
`Manufacturer`, `ReturnCode`) is in the `CHANGELOG.md` `[1.5.0]` enum note.
Also check, if you use them: a `setPTT(true)` that throws now leaves the
cached PTT state keyed, so call `setPTT(false)` after a failed key; Icom
`setMemoryChannel`/`clearMemoryChannel` refuse channel numbers outside 0–9999;
and `RigControlServer` still listens on every interface unless you pass the new
`listenAddress:` (use `RigControlServer.loopbackAddress` for this Mac only).

- **Reliable CAT under load:** two faults that failed about one MacWinlink
  gateway tune in four on an IC-7600 are fixed. A tune and a status poll could
  interleave on the wire and take each other's replies; each operation now
  holds the radio until its last reply. And a task cancelled while its
  command waited for the reply left that reply for the next command; a
  command now runs to completion once sent, as in Hamlib. Checked on the
  IC-7600, IC-7100 and IC-9700.
- **Bench fixes:** Icom AM/FM no longer read back as AM-N/FM-N, rigctld `m`
  reports the selected filter's width, IC-9700 VFO A/B use the selected band,
  the Icom memory-channel API works on real radios, K2 power reads and TUNE
  are correct, TH-D72 PTT reads its acknowledgement, and a dropped controller
  releases its serial port.
- **New modes:** PSK/PSK-R on the Icom HF flagships, synchronous AM on the
  IC-R75/R9500, P25, dPMR, NXDN and DCR on the IC-R30/R8600, and the
  IC-F8101's second and third DATA profiles.
- **39 operations ported from Hamlib source:** FT-817/818/857/897 split and
  clarifier, Ten-Tec Orion RIT/XIT, Jupiter PTT and split, FT-100 split,
  FT-891 split mode, FT-920 tuner, FTX-1 dual watch, Eagle RF gain,
  PowerSDR/Thetis mute and squelch, SDR-Console power and break-in delay.
- **Memory channels and scan over rigctld:** `E`/`e` and `h`/`H` (refused
  while keyed), plus VFO and memory scan on more radios.
- **PTT safety:** an unkey now runs even from a cancelled task and goes ahead
  of queued commands; Icom LAN unkeys a radio left keyed when it reconnects.

- **New radio: DL2MAN (tr)uSDX** (definition-only), the 138th catalog entry.

- **Transaction safety:** all 16 physical protocol engines, including native
  SmartSDR, QMX, uSDX and Ten-Tec, now run each operation without interleaving.
- **Receiver settings and DCD:** tuning steps, repeater direction/offset,
  CTCSS/DCS, and carrier status via `rig.dcd(vfo:)` / `\get_dcd`. Check
  `rig.readableReceiverSettings`, `rig.writableReceiverSettings` and
  `rig.supportsDCD` before use ([details](Documentation/RECEIVER_SETTINGS_PARITY_2026-11-30.md)).
- **AGC:** manufacturer-documented mappings for IC-703, IC-706MKIIG, IC-905,
  IC-9100, IC-R75 (with `AGCSpeed.superfast`), IC-R9500, X6200 and partial
  X6100 ([AGC audit](Documentation/ICOM_AGC_PARITY_2026-11-30.md)).
- **Split:** Kenwood and Yaesu split reads now check whether split is actually
  on, not just which VFO transmits. Model-specific Kenwood routing (TS-990 CB/TB,
  TS-890 FT/TB, TS-480/570 FR/FT, TS-940 SP) and Yaesu ST/FT routing
  ([split audit](Documentation/SPLIT_STATUS_PARITY_2026-11-30.md)).
- **Antenna:** all 137 catalog entries audited; new receiver-targeted
  `antennaRouting(vfo:)` / `selectAntenna(_:vfo:)` and ANTn/ANT_UNKNOWN bridge
  replies. FT-2000/FTDX-5000/9000 `setReceiveAntenna` is provisional
  ([antenna audit](Documentation/ANTENNA_COMPLETION_2026-12-01.md)).

- **Icom LAN (network) control:** `IcomLANTransport` carries CI-V over the
  built-in network server of the IC-705, IC-7300MK2, IC-7610, IC-7760, IC-905
  and IC-9700, using the new `RigController(radio:transport:)` initialiser. CAT
  only (no audio). Sequence recovery, liveness and optional auto-reconnect follow
  Hamlib's network backend. **Hardware-verified on the IC-9700** (connect,
  reads, writes, link loss); the other five are tested against a simulator and
  byte-compared with Hamlib's `rigctl` ([evidence](Documentation/HAMLIB_ICOM_LAN_2026-12-07.md)).
  Known limit: the IC-9700 does not unkey itself when its LAN link drops.

- **Upstream catch-up:** caught up with Hamlib upstream master `bdd8272`.
  K3/K3S/K4 frequency and split writes are now verified by readback, K4
  replies can no longer be confused after a timeout, and the FTX-1 Sub
  IF filter can be set.

See the [parity status at release](Documentation/PARITY_STATUS_2026-12-08.md),
the [catalog and operation audit](Documentation/HAMLIB_COVERAGE_2026-12-07.md)
and `CHANGELOG.md` for the full list, evidence and limits. Parity is measured
against Hamlib upstream master.

## What's new in v1.4.1

- CW text rejects CAT delimiters and control characters before sending.
- Flex discovery uses nonblocking reads and asynchronous waits.
- FTX-1 power replies are validated safely; rigctld power fractions use
  the attached head's scale and retain fractional field-head watts.
- Xcode validation: 1,346 tests passed, 57 hardware tests skipped.
  Field-head scaling assumes external power (10 W); battery detection
  and hardware verification remain pending. See [CHANGELOG](CHANGELOG.md).

## What's new in v1.4.0

- **Hamlib parity pass** — our commands were compared byte for byte with
  Hamlib's on its simulators, and every mapped radio's capabilities were
  measured against Hamlib's caps (coverage 49% → 71%).
- **Fixes that affect common setups** — Yaesu FT-991A / FT-891 /
  FTDX-series split now works from WSJT-X; RF power is sent in each
  radio's own units (a 200 W Icom no longer keys full power at 50%);
  Icom VOX delay no longer changes VOX gain; Elecraft split mode sets
  VFO B; rigctld levels use Hamlib's units.
- **New** — CW keyer and CW text on Yaesu, Kenwood and Elecraft; Yaesu
  TX meters and calibrated S-meter; `Mode.dataAM` (AM-D); FTX-1 Main/Sub
  clarifier; `FlexRadioDiscovery` for SmartSDR radios on the network.
- **Upgrading:** `Mode` and `RigctldCommand` gained cases, and several
  rigctld levels changed units — see the Migration section of the
  [1.4.0 CHANGELOG entry](CHANGELOG.md). Mock-tested only.

## What's new in v1.3.1

- **Yaesu DATA-USB fix** — FT-710, FT-991(A), FTDX10, FTDX101 and the other
  newcat radios sent `MD09;` (RTTY-U) for `Mode.dataUSB`; they now send
  `MD0C;` (DATA-U), and `getMode` reads `A`–`F` mode codes.
- **Elecraft DATA modes** — K3 / K3S / K4 / KX2 / KX3 set the `DT` data
  sub-mode, and the K2's swapped DATA-USB / DATA-LSB codes are corrected.
  Mock-tested only; see the [1.3.1 CHANGELOG entry](CHANGELOG.md).

## What's new in v1.3.0

- **New radios (137 in the catalog)** — native Flex SmartSDR slice control
  (slices A–H over the SmartSDR TCP API on port 4992), QRP Labs QMX,
  Hamgeek uSDX and the Icom ID-52A/E PLUS. All definition-only.
- **New modes** — `Mode.dstar` (D-STAR DV), `.amN`, `.dataFMN` and `.c4fm`.
  `RadioDefinition.preferredDataMode` tells apps which mode to use for
  sound-card digital work (plain USB on the QMX).
- **Hamlib audit of every mapped radio** — fixes for Xiegu G90 RIT, the
  FTX-1 clarifier and mode table, FT-1000MP / MARK-V / FT-920 status and
  meters, FT-847 satellite mode, TH-D74/D75 mode commands and Kenwood
  handheld serial settings.
- **Upgrading:** four public enums gained cases. A `switch` that lists every
  case without a `default` arm needs updating — see the Migration section
  of the [1.3.0 CHANGELOG entry](CHANGELOG.md).

## What's new in v1.2.20

- **Safer CAT reply handling** — Elecraft boolean replies are validated,
  Yaesu newcat monitor commands use their correct wire formats, and Xiegu
  G90 power readback is clamped to the valid range.
- **Hardened rigctld bridge** — incoming command lines are capped at 4096
  bytes, complementing the decimal and non-finite-number parsing fixes from
  v1.2.17.
- **Correct command sets across major families** — v1.2.17–v1.2.19 repaired
  Icom DATA-mode and AGC handling, Kenwood DATA-mode selection, Yaesu and
  Elecraft set-command verification, FT-100/FT-920 routing, and IC-F8101
  commands.
- **Improved validation** — more than 900 automated tests, CI-gated documentation,
  and an `IcomReleaseValidator` covering the highest-risk recent Icom
  changes. See [CHANGELOG.md](CHANGELOG.md) for the full release history.

## What's new in v1.1.0

- **Vendor namespaces** — radio definitions and capabilities now
  live under `.Icom.`, `.Yaesu.`, `.Kenwood.`, `.Elecraft.`,
  `.Xiegu.`, `.Lab599.`, `.TenTec.`, `.Flex.` instead of the
  flat `icomXxx`/`yaesuXxx` form. Autocomplete filters cleanly
  by vendor. **This is a breaking change.** See
  [`Documentation/MIGRATION_v1.1.md`](Documentation/MIGRATION_v1.1.md).
- **TCP transport** — new `ConnectionType.tcp(host:port:)`
  backed by Network.framework. Drives native Flex SmartSDR
  (port 4992), configured CAT bridges, and remote `rigctld` / `RigControlServer`
  instances.
- **FlexRadio family** — three definition-only radios under the
  new `.Flex` namespace: `flex6000`, `powerSDR`, `thetis`. All
  speak Kenwood-derived CAT, matching Hamlib's approach in
  `kenwood/flex6xxx.c`.
- **Targeted auto-detection** — `RadioDiscovery.detect(_ radio:)`
  and the multi-radio overload probe serial ports for a known
  radio rather than scanning every vendor at every baud.
  Per-vendor identify queries (Icom `0x19 0x00`, Kenwood-family
  `ID;`) match against the radio's expected CI-V address or
  text-reply shape.
- **Five radios hardware-verified** — IC-7100, IC-7600, IC-9700,
  K2, and TH-D72A all re-validated on real hardware (with PTT
  keyed into dummy loads) during the v1.1.0 release pass. Each
  is tagged **[Hardware]** inline in the supported-radios list;
  everything else is implicitly definition-only. The TH-D72
  pass uncovered a half-dozen real protocol bugs that are
  fixed in this release.

More than 2,000 automated tests pass; six radios have hardware-verified definitions (IC-7100,
IC-7600, IC-9700, K2, TH-D72A, ID-51); zero runtime dependencies.

## Features

- ✅ **Modern Swift**: Swift 6.2 strict concurrency, async/await, actors
- ✅ **Dummy radio**: Develop and preview SwiftUI apps with no hardware via `RadioDefinition.dummy()` (Hamlib Model 1 equivalent)
- ✅ **Event stream**: `RigController.events` as `AsyncStream<RigStateEvent>` — push-style state updates for SwiftUI with no polling loop in user code
- ✅ **Polled state broadcaster**: opt-in `startPolling()` for S-meter monitoring and front-panel-driven changes; per-field intervals; events fan into the same stream
- ✅ **Connection-health monitor**: opt-in `startHealthMonitor()` with heartbeat probing and optional exponential-backoff auto-reconnect; degraded and reconnecting states fan into the same stream
- ✅ **Compound VFO operations** *(v1.1)*: one-call A↔B swap, copy, memory write/recall, ATU tune cycle via `performVFOOperation(.exchange)` etc.
- ✅ **Function toggles** *(v1.1)*: 28 on/off radio bits — compressor, VOX, CTCSS, lock, ATU enable, satellite mode, scope, … via `setFunction(.compressor, enabled: true)`
- ✅ **Secondary level controls** *(v1.1)*: mic gain, compressor level, monitor gain, VOX gain/delay, IF shift — the second-tier knobs every SSB/CW operator touches
- ✅ **rigctld TCP bridge**: drive a SwiftRigControl-backed app from WSJT-X, fldigi, JS8Call, or any Hamlib-compatible client via `RigControlServer`
- ⚠️ **XPC helper for sandboxed apps (experimental, unsupported)**: `RigControlXPC` / `RigControlHelper` sketch the pattern; see [its status](#mac-app-store--sandboxed-apps) before shipping it
- ✅ **Protocol-Based**: Clean abstraction supporting multiple radio protocols
- ✅ **Type-Safe**: Full Swift type safety with enums and error handling
- ✅ **Well-Tested**: More than 2,000 tests on Swift Testing framework with mock transport
- ✅ **Frequency Validation**: Safety-critical validation with amateur band support
- ✅ **S-Meter Reading**: Real-time signal strength monitoring
- ✅ **Performance Caching**: 10-20x faster queries with intelligent caching
- ✅ **Batch Configuration**: Set multiple parameters in one call
- ✅ **RIT/XIT Support**: Receiver/Transmitter incremental tuning across all protocols, on radios whose capabilities declare it
- ✅ **Memory Channels**: Universal memory channel model with manufacturer-specific features
- ✅ **Memory channel backup**: Back up, restore, diff and merge memory channels as versioned JSON (`MemoryChannelSet`, `exportMemoryChannels`, `importMemoryChannels`) on Icom, the Kenwood TS-2000 family and older Kenwood HF models, Yaesu newcat radios, and the Kenwood handhelds (export only on most); CHIRP-compatible CSV import and export (`csvString()`, `MemoryChannelSet(csv:)`; mock-tested)
- ✅ **Icom extras**: live front-panel updates between commands (`startUnsolicitedUpdates()`) and spectrum-scope streaming as `AsyncStream<ScopeFrame>` (IC-7300 / IC-7610 / IC-9700 and others; benched on the IC-9700 over USB and LAN, 2026-12-25, mock-tested elsewhere)
- ✅ **Satellite Doppler helper**: range rate in, corrected RX/TX dial frequencies out, with Main/Sub tuning that leaves your band selection alone (benched on the IC-9700, 2026-12-25; mock-tested elsewhere)
- ✅ **Level & DSP Controls**: AF/RF gain, squelch, preamp, attenuator, AGC, NB, NR, IF filter
- ✅ **Open Source**: LGPL v3.0 licensed

## Hardware verification status

SwiftRigControl v1.7.0 ships with **139 radio definitions** (v1.5.0 had 138; v1.6.0
added the QRP Labs QCX/QDX), but only a subset has been
validated against real hardware. Status categories:

- **Hardware** — exercised against the real radio via the matching
  validator in `Tools/SwiftRigControlTools/HardwareValidation/`.
  Frequency, mode, PTT, and at least one read-back operation
  confirmed working.
- **Definition** — protocol, capabilities, and command set are
  implemented (typically cross-referenced against the manufacturer
  manual and Hamlib source), but **no real-radio verification has been
  performed**. These may work; they have not been proven.

| Radio             | Status     | Validator                                                          | v1.5.0 bench (2026-12-09/10) |
| ----------------- | ---------- | ------------------------------------------------------------------ | ------------- |
| Icom IC-7100      | Hardware   | `Tools/SwiftRigControlTools/HardwareValidation/IC7100Validator`    | 14/14; PTT and CAT checks pass |
| Icom IC-7600      | Hardware   | `Tools/SwiftRigControlTools/HardwareValidation/IC7600Validator`    | Feature groups, PTT and CAT checks pass |
| Icom IC-9700      | Hardware   | `Tools/SwiftRigControlTools/HardwareValidation/IC9700Validator`    | USB and LAN pass (known limits in the results) |
| Elecraft K2       | Hardware   | `Tools/SwiftRigControlTools/HardwareValidation/K2Validator`        | 13/13 |
| Kenwood TH-D72(A) | Hardware   | `Tools/SwiftRigControlTools/HardwareValidation/THD72Validator`     | 6/6 |
| Icom ID-51(A Plus) | Hardware  | `Tools/SwiftRigControlTools/HardwareValidation/ID51Validator`      | 4/4 |
| *all others*      | Definition | —                                                                  | —            |

All six hardware-verified radios were checked on real hardware on
2026-12-09/10 against the v1.5.0 candidate, with PTT keyed into a dummy
load (the table above). The IC-7100, IC-7600, IC-9700 (USB and LAN), K2 and
ID-51A Plus were checked again on 2026-12-24 against the v1.6.0 candidate. All six
were checked on 2026-12-25 against the v1.7.0 candidate, with operator retests on
2026-12-30 on all but the K2. Step-by-step results are in
[`RADIO_VERIFICATION_STATUS.md`](Documentation/RADIO_VERIFICATION_STATUS.md).

Validators live in a separate SwiftPM project so library consumers
don't transitively compile them. To run one:

```bash
cd Tools/SwiftRigControlTools
IC7600_SERIAL_PORT="/dev/cu.usbserial-XXXX" swift run IC7600Validator
```

If you use SwiftRigControl with a Definition-status radio and confirm
that core operations (frequency, mode, PTT) work, please open an issue
or PR so we can promote it. The canonical classification policy and
hardware-verified set are recorded in
[`Documentation/RADIO_VERIFICATION_STATUS.md`](Documentation/RADIO_VERIFICATION_STATUS.md).

## Supported Radios

**139 radio definitions across 11 manufacturers in v1.7.0** (138 in v1.5.0;
v1.6.0 added the QCX/QDX). Models tagged **[Hardware]** below — and
listed in the Hardware verification status table above — are field-tested;
all others are definition-only. The authoritative list is
`RadioDefinition.allSupportedRadios` (or each vendor's `allRadios`).

### Icom (CI-V Protocol) — 52 models

**Flagship & High-End HF:**
- **IC-7851** - HF/6m flagship with spectrum scope (200W, CI-V: 0x8E)
- **IC-7850** - HF/6m flagship (200W, CI-V: 0x8E)
- **IC-7800** - HF/6m flagship dual receiver (200W, CI-V: 0x6A)
- **IC-7760** - HF/6m next-gen flagship (200W, CI-V: 0xB2)
- **IC-7700** - HF/6m high-end (200W, CI-V: 0x74)
- **IC-7610** - HF/6m SDR with dual receiver (100W, CI-V: 0x98)
- **IC-7600** **[Hardware]** - HF/6m high-performance dual receiver (100W, CI-V: 0x7A)

**Popular HF Transceivers:**
- **IC-7300** - HF/6m all-mode SDR (100W, CI-V: 0x94)
- **IC-7300MK2** - HF/6m all-mode SDR successor (100W, CI-V: 0xB6)
- **IC-7410** - HF/6m all-mode (100W, CI-V: 0x80)
- **IC-7400** - HF/6m + 2m (100W, CI-V: 0x66)
- **IC-7200** - HF/6m mid-range (100W, CI-V: 0x76)
- **IC-718** - HF entry-level (100W, CI-V: 0x5E)
- **IC-751** - HF legacy (100W, CI-V: 0x1C)
- **IC-735** - HF legacy (100W, CI-V: 0x04)
- **IC-703** - HF/6m portable QRP (10W, CI-V: 0x68)
- **IC-756PRO III** - HF/6m dual receiver (100W, CI-V: 0x6E)
- **IC-756PRO II** - HF/6m dual receiver (100W, CI-V: 0x64)
- **IC-756PRO** - HF/6m dual receiver (100W, CI-V: 0x5C)
- **IC-756** - HF/6m dual receiver (100W, CI-V: 0x50)
- **IC-746PRO** - HF/6m + 2m receive (100W, CI-V: 0x66)
- **IC-746** - HF/6m + 2m receive (100W, CI-V: 0x56)
- **IC-F8101** - HF SSB transceiver (100W, CI-V: 0x8A)

**HF + VHF/UHF Multi-Band:**
- **IC-9100** - HF/VHF/UHF dual receiver with satellite (100W, CI-V: 0x7C)
- **IC-7100** **[Hardware]** - HF/VHF/UHF all-mode (100W, CI-V: 0x88)
- **IC-705** - HF/VHF/UHF portable (10W, CI-V: 0xA4)
- **IC-7000** - HF/VHF/UHF mobile (100W HF/50W VHF/35W UHF, CI-V: 0x70)
- **IC-706MKIIG** - HF/VHF/UHF mobile (100W HF/50W VHF/20W UHF, CI-V: 0x58)
- **IC-706MKII** - HF/VHF mobile (100W HF, CI-V: 0x4E)
- **IC-706** - HF/VHF mobile (100W HF, CI-V: 0x48)

**VHF/UHF:**
- **IC-9700** **[Hardware]** - VHF/UHF/1.2GHz all-mode dual receiver (100W, CI-V: 0xA2)
- **IC-905** - VHF/UHF/SHF microwave (10W, CI-V: 0xAC)
- **IC-910H** - VHF/UHF satellite transceiver (100W 2m/75W 70cm, CI-V: 0x60)
- **IC-970** - VHF/UHF all-mode legacy (100W, CI-V: 0x2E)
- **IC-820H** - VHF/UHF satellite legacy (45W, CI-V: 0x42)
- **IC-2730** - VHF/UHF dual-band FM mobile (50W, CI-V: 0x90)
- **ID-5100** - VHF/UHF D-STAR mobile (50W, CI-V: 0x8C)
- **ID-4100** - VHF/UHF D-STAR mobile (50W, CI-V: 0x9A)
- **ID-1** - 1.2 GHz D-STAR mobile (10W, CI-V: 0x01)

**D-STAR Handhelds:**
- **ID-31A/E** - Single-band UHF D-STAR HT (5W, CI-V: 0xA0)
- **ID-51A/E / ID-51A Plus2** **[Hardware]** - Dual-band V/U D-STAR HT (5W, CI-V: 0x86; ID-51A Plus verified)
- **ID-52A/E** - Dual-band V/U D-STAR HT (5W, CI-V: 0xA6)
- **ID-52A/E PLUS** - Dual-band V/U D-STAR HT (5W, CI-V: 0xB4)
- **IC-92AD / IC-E92D** - Dual-band D-STAR HT (5W, CI-V: 0x01)

**Receivers:**
- **IC-R9500** - Professional wideband receiver (1.2kHz-3.3GHz, CI-V: 0x72)
- **IC-R8600** - Wideband receiver (10kHz-3GHz, CI-V: 0x96)
- **IC-R75** - HF receiver (30kHz-60MHz, CI-V: 0x5A)
- **IC-R30** - Wideband digital handheld receiver (100kHz-3.3GHz, CI-V: 0x9C)
- **IC-R20** - Handheld wideband receiver (150kHz-3.3GHz, CI-V: 0x6C)
- **IC-R6** - Compact handheld receiver (100kHz-1.3GHz, CI-V: 0x7E)
- **IC-RX7** - Compact handheld receiver (150kHz-1.3GHz, CI-V: 0x78)
- **IC-R7100** - VHF/UHF communications receiver (25MHz-2GHz, 1200 baud, CI-V: 0x34)

### Yaesu (CAT Protocol) — 30 models

**Flagship HF:**
- **FTDX-9000** - HF/6m 200W/400W flagship (38400 baud)
- **FTDX-5000** - HF/6m 200W flagship dual receiver (38400 baud)
- **FTDX-101MP** - HF/6m 200W flagship (38400 baud)
- **FTDX-101D** - HF/6m 100W dual receiver (38400 baud)
- **FTDX-3000** - HF/6m 100W (38400 baud)
- **FTDX-1200** - HF/6m 100W with DSP (38400 baud)

**Popular HF:**
- **FTDX-10** - HF/6m 100W entry-level SDR (38400 baud)
- **FT-991** - HF/VHF/UHF all-mode (38400 baud)
- **FT-991A** - HF/VHF/UHF all-mode (38400 baud)
- **FT-950** - HF/6m 100W with ATU (38400 baud)
- **FT-920** - HF/6m 100W with DSP (4800 baud)
- **FT-710** - HF/6m AESS (38400 baud)
- **FT-891** - HF/6m field transceiver (38400 baud)
- **FT-450** - HF/6m budget (38400 baud)
- **FT-450D** - HF/6m budget with DSP (38400 baud)
- **FT-2000** - HF/6m 100W (38400 baud)
- **FT-1000MP** - HF/6m flagship legacy (4800 baud)
- **FT-1000MP MARK-V** - HF 200W legacy flagship (4800 baud)
- **FT-1000MP MARK-V Field** - HF 100W legacy (4800 baud)

**HF + VHF/UHF Mobile:**
- **FT-897** - HF/VHF/UHF base/mobile (4800 baud)
- **FT-897D** - HF/VHF/UHF base/mobile with DSP (38400 baud)
- **FT-857** - HF/VHF/UHF mobile (4800 baud)
- **FT-857D** - HF/VHF/UHF mobile with DSP (4800 baud)
- **FT-847** - HF/VHF/UHF all-band (38400 baud)
- **FT-847UNI** - FT-847 with the unidirectional CAT mod: setters only, no read-back (38400 baud)
- **FT-100** - HF/VHF/UHF mobile (4800 baud)

**Portable/QRP:**
- **FT-818** - HF/VHF/UHF portable (38400 baud)
- **FT-817** - HF/VHF/UHF portable QRP (38400 baud)
- **FTX-1** - HF/6m/2m/70cm transceiver, 8-N-1 (38400 baud)
- **mcHF QRP** - Open-source HF QRP kit speaking FT-847 CAT (38400 baud)

### Elecraft (Text-Based Protocol) — 6 models

**High-Performance:**
- **K4** - HF/6m SDR transceiver (100W, 38400 baud)
- **K3S** - HF/6m enhanced (100W, 38400 baud)
- **K3** - HF/6m all-mode (100W, 38400 baud)

**QRP/Portable:**
- **KX3** - HF/6m portable (15W, 38400 baud)
- **KX2** - HF portable (12W, 38400 baud)
- **K2** **[Hardware]** - HF transceiver (15W, 4800 baud)

### Xiegu (CI-V Compatible) — 3 models

**Budget HF:**
- **G90** - HF 20W SDR transceiver (19200 baud, CI-V: 0x88)
- **X6100** - HF/6m 10W portable SDR (19200 baud, CI-V: 0xA4)
- **X6200** - HF/6m 8W portable SDR (19200 baud, CI-V: 0xA4)

### Kenwood (Text-Based Protocol) — 24 models

**HF Flagships:**
- **TS-990S** - HF/6m flagship with dual receiver (200W, 115200 baud)
- **TS-890S** - HF/6m with dual receiver (100W, 115200 baud)

**HF Transceivers:**
- **TS-590SG** - HF/6m all-mode (100W, 115200 baud)
- **TS-590S** - HF/6m all-mode (100W, 115200 baud)
- **TS-870S** - HF/6m all-mode (100W, 9600 baud)
- **TS-850S** - HF 100W transceiver (legacy, 4800 baud)
- **TS-950S / TS-950SDX** - HF legacy flagships (150W, 4800 baud)
- **TS-940S** - HF legacy (100W, 4800 baud)
- **TS-690S** - HF/6m legacy (100W, 4800 baud)
- **TS-450S** - HF legacy (100W, 4800 baud)
- **TS-570D** - HF/6m with DSP (100W, 4800 baud)
- **TS-570S** - HF/6m with DSP (100W, 4800 baud)
- **TS-480SAT** - HF/6m with antenna tuner (100W, 57600 baud)
- **TS-480HX** - HF/6m high power (200W, 57600 baud)

**HF + VHF/UHF:**
- **TS-2000** - HF/VHF/UHF all-mode (100W, 57600 baud)

**VHF/UHF:**
- **TH-D75** - Tri-band handheld with D-STAR and APRS (5W, 9600 baud)
- **TH-D74** - VHF/UHF handheld with D-STAR (5W, 9600 baud)
- **TH-D72A** **[Hardware]** - VHF/UHF handheld with APRS (5W, 9600 baud, CR-terminated)
- **TH-D72** **[Hardware]** - VHF/UHF handheld with APRS (5W, 9600 baud, CR-terminated)
- **TH-F6A / TH-F7E** - Handhelds (5W, 9600 baud, CR-terminated)
- **TM-D710(G) / TM-V71(A)** - Dual-band mobiles (50W, 57600 baud, CR-terminated)

### Ten-Tec — 6 models

- **Orion (TT-565) / Orion II (TT-566)** - HF dual-receiver transceivers (100W, 57600 baud)
- **Eagle (TT-599)**, **Jupiter (TT-538)**, **Pegasus (TT-550)** - HF transceivers (100W, 57600 baud)
- **RX-320** - HF receiver (1200 baud)

### Lab599 — 1 model

- **TX-500** - Portable HF transceiver (10W, 9600 baud, Kenwood-compatible CAT)

### QRP Labs — 2 models

- **QCX/QDX** (`.QRPLabs.qcxQDX`) - *New in v1.6.0.* Definition-only, follows Hamlib model 2052:
  a TS-480 command subset (frequency, mode, PTT, split, RIT/XIT, levels, meters,
  CW text) including the QDX's short `IF` reply. Use `preferredDataMode` (`USB`)
  for digital audio. The radio clock (`TM`) is not implemented.
- **QMX** - Definition-only TS-480-subset control with QMX power/SWR
  metering; applications should use `preferredDataMode` (`USB`) for digital
  audio rather than the radio's `DiGi` packet mode.

### Hamgeek — 1 model

- **uSDX** - Definition-only, VFO-A-only TS-480 subset over USB serial or
  Bluetooth. Supports frequency, mode, and PTT with model-specific reply and
  digital-mode handling.

### DL2MAN — 1 model

- **(tr)uSDX** (`.DL2MAN.truSDX`) - Definition-only, 3.5–29.7 MHz QRP transceiver
  over USB serial: one VFO, LSB/USB/CW/AM/FM, PTT and power-on, following Hamlib
  model 2055. A different radio from the Hamgeek uSDX.

### FlexRadio family — 13 definitions

All are **definition-only** (no hardware verification yet). The native
SmartSDR definitions use FlexRadio's TCP API; the compatibility and
software-radio definitions retain their Hamlib-matched CAT protocols.

- **SmartSDR Slice A–H** - Native SmartSDR TCP API (`.tcp(host:port: 4992)`)
- **Flex 6000-series** - 6300/6400/6500/6600/6700 via a configured Kenwood CAT bridge
- **PowerSDR** - FlexRadio/Apache Labs PowerSDR via virtual serial CAT
- **Thetis** - TAPR open-source PowerSDR fork via virtual serial CAT
- **SDR-Console** - TS-2000-compatible virtual CAT
- **PiHPSDR** - TS-2000-compatible CAT on Linux/Raspberry Pi

## Installation

### Swift Package Manager

Add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/jjones9527/SwiftRigControl.git", from: "1.7.0")
]
```

Or in Xcode: File → Add Package Dependencies → Enter repository URL

## Quick Start

### Develop without hardware (SwiftUI previews, demos, tutorials)

SwiftRigControl ships an in-memory **dummy radio** — the Swift
analogue of Hamlib's Model 1. It implements the full `RigController`
API but holds state in memory instead of talking to a serial port,
so you can build, preview, and demo apps with no rig connected.

```swift
import RigControl

// No radio? No problem.
let rig = try RigController(radio: .dummy(), connection: .mock)
try await rig.connect()

try await rig.setFrequency(14_230_000, vfo: .a)
try await rig.setMode(.usb, vfo: .a)
let f = try await rig.frequency()   // 14_230_000
```

Override capabilities to simulate a different rig (VHF-only, QRP,
receive-only):

```swift
let vhf = RigCapabilities(
    supportedModes: [.fm, .fmN],
    frequencyRange: FrequencyRange(min: 144_000_000, max: 148_000_000)
)
let rig = try RigController(
    radio: .dummy(name: "2m FM Mobile", capabilities: vhf),
    connection: .mock
)
```

See `Examples/BasicUsage/DummyRadioExample.swift` for the full pattern
including a SwiftUI preview snippet.

### Push-style state updates (no polling)

`RigController.events` is an `AsyncStream<RigStateEvent>` that fires
whenever the radio's state changes. SwiftUI views and `@Observable`
view models can react to state changes without a polling loop:

```swift
Task {
    for await event in rig.events {
        switch event {
        case .frequencyChanged(let vfo, let hz):
            viewModel.frequency[vfo] = hz
        case .modeChanged(let vfo, let mode):
            viewModel.mode[vfo] = mode
        case .pttChanged(let on):
            viewModel.transmitting = on
        case .connectionStateChanged(let state):
            viewModel.connectionState = state
        default:
            break
        }
    }
}
```

Multiple subscribers can observe the same controller simultaneously
(each `rig.events` access returns its own stream; the controller
fans events out). Buffering is bounded — slow consumers see the most
recent 64 events. See `Examples/BasicUsage/DummyRadioExample.swift`
for the full `@Observable` view-model pattern.

For state the radio doesn't push (S-meter, front-panel knob and mic
PTT), opt into the polled broadcaster:

```swift
await rig.startPolling()   // sensible defaults: 200 ms S-meter,
                            // 1 s frequency, 2 s mode, 100 ms PTT
// ... events arrive on rig.events as state changes ...
await rig.stopPolling()
```

Polled values feed the same `events` stream, so consumer code
doesn't have to distinguish setter-driven from poll-driven changes.
`disconnect()` stops polling automatically.

For long-running sessions where the radio could disappear (USB
cable yanked, RF interference, etc.), enable the connection-health
monitor — optionally with auto-reconnect:

```swift
// Heartbeat only — surfaces .degraded on the events stream when
// the radio stops responding, recovers to .connected when it
// answers again.
await rig.startHealthMonitor()

// Or with auto-reconnect: exponential backoff, retries forever.
await rig.startHealthMonitor(.init(
    heartbeatInterval: 5,
    degradeAfter: 3,
    retryPolicy: RigController.RetryPolicy()
))
```

State transitions emit `.connectionStateChanged(.degraded(...))`
and `.connectionStateChanged(.reconnecting(attempt: N))` so UI can
show a "Reconnecting…" indicator without any extra plumbing.

### Basic Usage (Non-Sandboxed Apps)

```swift
import RigControl

// Create a rig controller
let rig = try RigController(
    radio: .Icom.ic9700(),
    connection: .serial(path: "/dev/cu.usbserial-A1B2C3", baudRate: 19200)
)

// Connect to the radio
try await rig.connect()

// Set frequency to 14.230 MHz (20m SSTV calling frequency)
try await rig.setFrequency(14_230_000, vfo: .a)

// Set mode to USB
try await rig.setMode(.usb, vfo: .a)

// Key the transmitter
try await rig.setPTT(true)

// ... transmit audio ...

// Unkey the transmitter
try await rig.setPTT(false)

// Disconnect
await rig.disconnect()
```

### Reading Radio State

```swift
// Get current frequency (with caching for performance)
let freq = try await rig.frequency(vfo: .a)
print("Current frequency: \(freq) Hz")

// Get current mode
let mode = try await rig.mode(vfo: .a)
print("Current mode: \(mode)")

// Get PTT state
let isTransmitting = try await rig.isPTTEnabled()
print("Transmitting: \(isTransmitting)")

// Get RF power level (if supported)
if await rig.capabilities.powerControl {
    let power = try await rig.power()   // native units: percent on Icom/Xiegu, watts elsewhere
    print("Power: \(power) \(await rig.capabilities.powerUnits.displayUnit)")
}

// NEW in v1.1.0: Read signal strength
let signal = try await rig.signalStrength()
print("Signal: \(signal.description)")  // "S7" or "S9+20"

if signal.isStrongSignal {
    print("Strong signal: S9 or better!")
}
```

### Batch Configuration

```swift
// Set up for FT8 on 20m in one call
try await rig.configure(
    frequency: 14_074_000,
    mode: .dataUSB,
    power: 50
)

// Quick band change
try await rig.configure(frequency: 7_074_000)

// Mode change only
try await rig.configure(mode: .cw)
```

### Compound VFO Operations (v1.1)

Front-panel "swap A↔B", "copy A→B", and "tune ATU" buttons map
to single-call operations:

```swift
// Swap VFO A and B contents.
try await rig.performVFOOperation(.exchange)

// Copy the active VFO to the other VFO.
try await rig.performVFOOperation(.copyVFO)

// Start an ATU tune cycle (radios with built-in tuner).
try await rig.performVFOOperation(.tune)

// Recall the selected memory channel into the active VFO.
try await rig.performVFOOperation(.memoryToVFO)
```

Per-radio support is gated by `capabilities.supportedVFOOperations` — calling
an op the radio doesn't support throws `RigError.unsupportedOperation`.
See `VFOOperation` for the full set of 11 cases.

### Function Toggles (v1.1)

On/off radio bits — speech compressor, VOX, CTCSS, lock, ATU
enable, satellite mode, scope, etc. — via a single curated enum
covering 28 of Hamlib's most-used `RIG_FUNC_*` bits:

```swift
// Engage the speech compressor.
try await rig.setFunction(.compressor, enabled: true)

// Engage front-panel lock so the operator can't fiddle.
try await rig.setFunction(.lock, enabled: true)

// IC-9700 satellite mode.
try await rig.setFunction(.satelliteMode, enabled: true)

// Read a function bit.
let voxOn = try await rig.getFunction(.vox)
```

Per-radio support is gated by `capabilities.supportedFunctions`.
See `RigFunction` for the full set.

### Secondary Level Controls (v1.1)

The second-tier knobs every SSB/CW operator touches — exposed
as a 0-100 normalized scale:

```swift
try await rig.setMicGain(60)
try await rig.setCompressorLevel(40)        // distinct from on/off toggle
try await rig.setMonitorGain(20)             // sidetone monitor
try await rig.setVOXGain(50)
try await rig.setVOXDelay(30)
try await rig.setIFShift(50)                 // 50 = center, 0 = -1200 Hz, 100 = +1200 Hz
```

### Performance Caching

```swift
// Cached reads are 10-20x faster (default behavior)
let freq1 = try await rig.frequency(cached: true)  // ~50ms first time
let freq2 = try await rig.frequency(cached: true)  // <5ms from cache

// Force fresh query when needed
let freshFreq = try await rig.frequency(cached: false)

// Manually invalidate cache after manual radio adjustments
await rig.invalidateCache()
```

### Frequency Validation

SwiftRigControl includes comprehensive frequency validation to prevent invalid commands and ensure safe operation:

```swift
// Access radio capabilities
let capabilities = await rig.capabilities

// Check if a frequency is valid for the radio
if capabilities.isFrequencyValid(14_200_000) {
    try await rig.setFrequency(14_200_000)
}

// Check if radio can transmit on a frequency
if capabilities.canTransmit(on: 14_200_000) {
    print("Can transmit on 20m")
} else {
    print("Receive only on this frequency")
}

// Get supported modes for a specific frequency
let modes = capabilities.supportedModes(for: 14_200_000)
print("Supported modes: \(modes)")  // [.usb, .cw, .rtty, .dataUSB]

// Get band name for a frequency
if let band = capabilities.bandName(for: 14_200_000) {
    print("Frequency is in \(band) band")  // "20m"
}

// Look up amateur band allocations
// Region 2 (Americas - default)
if let band = Region2AmateurBand.band(for: 14_200_000) {
    print("Amateur band: \(band.displayName)")  // "20m"
    print("Band range: \(band.frequencyRange)")
    print("Common modes: \(band.commonModes)")
}

// Region 1 (Europe/Africa/Middle East)
if let band40m = Region1AmateurBand.band(for: 7_100_000) {
    print("\(band40m.displayName): \(band40m.frequencyRange)")  // "40m: 7000000...7200000"
}

// Region 3 (Asia-Pacific)
if let band40m = Region3AmateurBand.band(for: 7_100_000) {
    print("\(band40m.displayName): \(band40m.frequencyRange)")  // "40m: 7000000...7300000"
}

// Check if frequency is in amateur band for configured region
if capabilities.isInAmateurBand(14_200_000) {
    print("Frequency is within amateur allocation")
}

// Get amateur band name based on radio's region
if let amateurBand = capabilities.amateurBandName(for: 14_200_000) {
    print("Amateur band: \(amateurBand)")  // "20m"
}
```

**Safety Features:**
- Prevents transmitting outside radio capabilities (protects hardware)
- Identifies receive-only frequency ranges
- Validates modes for specific frequency ranges
- Supports all 3 ITU regions (Region 1: Europe/Africa, Region 2: Americas, Region 3: Asia-Pacific)
- Regional amateur band validation (configurable per radio)
- Comprehensive error messages with recovery suggestions

**Regional Band Differences:**

Amateur radio frequency allocations vary by ITU region. Key differences:
- **40m**: Region 1 (7.0-7.2 MHz), Region 2 (7.0-7.3 MHz), Region 3 (7.0-7.3 MHz)
- **80m**: Region 1 (3.5-3.8 MHz), Region 2 (3.5-4.0 MHz), Region 3 (3.5-3.9 MHz)
- **6m**: Region 1 (50-52 MHz), Region 2 (50-54 MHz), Region 3 (50-54 MHz)

Configure radio region during initialization (defaults to Region 2):

```swift
let caps = RigCapabilities(
    region: .region1,  // Europe/Africa/Middle East
    // ... other properties
)
```

```swift
do {
    try await rig.setFrequency(150_000_000)  // Outside IC-7300 range
} catch RigError.frequencyOutOfRange(let freq, let model) {
    print("Frequency \(freq) Hz is outside \(model) capabilities")
    // Check error.recoverySuggestion for guidance
}
```

### Error Handling

```swift
do {
    try await rig.setFrequency(14_230_000, vfo: .a)
} catch RigError.notConnected {
    print("Radio is not connected")
} catch RigError.timeout {
    print("Radio did not respond - check cables")
} catch RigError.commandFailed(let reason) {
    print("Command failed: \(reason)")
} catch {
    print("Unexpected error: \(error)")
}
```

### Mac App Store / Sandboxed Apps

> **Status: experimental and unsupported.** `RigControlXPC` and
> `RigControlHelper` are unchanged since v1.4.1 and have no automated tests.
> Known gaps:
> - The helper accepts a connection from any local process; it does not
>   check the client's code signature.
> - Its documented install path, `SMJobBless`, is deprecated since macOS 13
>   in favour of `SMAppService`.
> - If a client crashes or disconnects while transmitting, the helper does
>   not unkey the radio.
>
> Treat it as sample code, and fix these before shipping it in a product.

For Mac App Store applications, the XPC helper sketches the pattern:

```swift
import RigControlXPC

// Connect to the XPC helper
let client = XPCClient.shared
try await client.connect()

// Connect to radio through helper
try await client.connectToRadio(radio: "IC-9700", port: "/dev/cu.IC9700")

// Use same API as RigControl
try await client.setFrequency(14_230_000, vfo: .a)
try await client.setMode(.usb, vfo: .a)
try await client.setPTT(true)

// Disconnect
await client.disconnectRadio()
await client.disconnect()
```

**Note:** The XPC helper must be installed once (requires admin password). See [XPC Helper Guide](Documentation/XPC_HELPER_GUIDE.md) for complete details.

## Finding Serial Ports

On macOS, Icom radios typically appear as:

```bash
ls /dev/cu.* | grep -i icom
```

Common patterns:
- `/dev/cu.SLAB_USBtoUART` - Silicon Labs USB-to-serial
- `/dev/cu.usbserial-*` - Generic USB serial
- `/dev/cu.IC9700` - Direct Icom naming (if driver installed)

## Quick Reference

### Radio Specifications

Values below come from each model's `RadioDefinition` (`defaultBaudRate`)
and `RigCapabilities` (`maxPower`, `frequencyRange`, `hasDualReceiver`,
`hasATU`, `hasSplit`); read those at run time rather than relying on this table.

#### Icom Radios (CI-V Protocol)

| Model | Baud Rate | Max Power | Frequency Range | Dual RX | ATU | Split |
|-------|-----------|-----------|-----------------|---------|-----|-------|
| IC-7851 | 19200 | 200W | 30 kHz - 60 MHz | Yes | Yes | Yes |
| IC-7800 | 19200 | 200W | 30 kHz - 60 MHz | Yes | Yes | Yes |
| IC-7700 | 19200 | 200W | 30 kHz - 60 MHz | No | Yes | Yes |
| IC-7610 | 115200 | 100W | 30 kHz - 74.8 MHz | Yes | Yes | Yes |
| IC-7600 | 19200 | 100W | 30 kHz - 60 MHz | Yes | Yes | Yes |
| IC-7300 | 115200 | 100W | 30 kHz - 74.8 MHz | No | Yes | Yes |
| IC-7410 | 19200 | 100W | 30 kHz - 60 MHz | No | Yes | Yes |
| IC-7200 | 19200 | 100W | 30 kHz - 60 MHz | No | Yes | Yes |
| IC-7100 | 19200 | 100W | 30 kHz - 470 MHz | No | Yes | Yes |
| IC-7000 | 19200 | 100W | 30 kHz - 470 MHz | No | Yes | Yes |
| IC-9700 | 19200 | 100W | 30 kHz - 1.3 GHz | Yes | No | Yes |
| IC-9100 | 19200 | 100W | 30 kHz - 1.3 GHz | Yes | No | Yes |
| IC-705 | 19200 | 10W | 30 kHz - 470 MHz | No | Yes | Yes |
| IC-756PROIII | 19200 | 100W | 30 kHz - 60 MHz | Yes | Yes | Yes |
| IC-756PROII | 19200 | 100W | 30 kHz - 60 MHz | No | No | Yes |
| IC-756PRO | 19200 | 100W | 30 kHz - 60 MHz | No | No | Yes |
| IC-756 | 19200 | 100W | 30 kHz - 60 MHz | Yes | No | Yes |
| IC-746PRO | 19200 | 100W | 30 kHz - 174 MHz | No | No | Yes |
| IC-746 | 19200 | 100W | 30 kHz - 174 MHz | No | No | Yes |
| IC-706MKIIG | 19200 | 100W | 30 kHz - 470 MHz | No | No | Yes |
| IC-706MKII | 19200 | 100W | 30 kHz - 200 MHz | No | No | Yes |
| IC-706 | 19200 | 100W | 30 kHz - 200 MHz | No | No | Yes |
| IC-910H | 19200 | 100W | 144 MHz - 1.3 GHz | Yes | No | Yes |
| ID-5100 | 19200 | 50W | 118 MHz - 470 MHz | Yes | No | Yes |
| ID-4100 | 19200 | 65W | 118 MHz - 470 MHz | Yes | No | Yes |
| ID-52 | 9600 | 5W | 108 MHz - 550 MHz | Yes | No | No |
| ID-51 | 9600 | 5W | 118 MHz - 550 MHz | Yes | No | No |
| ID-31 | 9600 | 5W | 400 MHz - 479 MHz | No | No | No |
| IC-92D | 38400 | 5W | 495 kHz - 999.99 MHz | Yes | No | No |
| IC-R8600 | 115200 | N/A | 10 kHz - 3 GHz | No | No | No |
| IC-R30 | 9600 | N/A | 100 kHz - 3.305 GHz | Yes | No | No |

#### Elecraft Radios (Text Protocol)

| Model | Baud Rate | Max Power | Frequency Range | Dual RX | ATU | Split |
|-------|-----------|-----------|-----------------|---------|-----|-------|
| K4 | 38400 | 100W | 500 kHz - 54 MHz | Yes | Yes | Yes |
| K3S | 38400 | 100W | 500 kHz - 54 MHz | Yes | Yes | Yes |
| K3 | 38400 | 100W | 500 kHz - 54 MHz | Yes | Yes | Yes |
| KX3 | 38400 | 15W | 500 kHz - 54 MHz | Yes | Yes | Yes |
| KX2 | 38400 | 12W | 500 kHz - 30 MHz | No | Yes | Yes |
| K2 | 4800 | 15W | 500 kHz - 30 MHz | No | Yes | Yes |

#### Yaesu Radios (CAT Protocol)

| Model | Baud Rate | Max Power | Frequency Range | Dual RX | ATU | Split |
|-------|-----------|-----------|-----------------|---------|-----|-------|
| FTDX-101D | 38400 | 100W | 30 kHz - 56 MHz | Yes | Yes | Yes |
| FTDX-10 | 38400 | 100W | 30 kHz - 56 MHz | No | Yes | Yes |
| FT-991A | 38400 | 100W | 30 kHz - 470 MHz | No | Yes | Yes |
| FT-710 | 38400 | 100W | 30 kHz - 56 MHz | No | Yes | Yes |
| FT-891 | 38400 | 100W | 30 kHz - 56 MHz | No | Yes | Yes |
| FT-817 | 38400 | 5W | 100 kHz - 470 MHz | No | No | Yes |

#### Kenwood Radios (Text Protocol)

| Model | Baud Rate | Max Power | Frequency Range | Dual RX | ATU | Split |
|-------|-----------|-----------|-----------------|---------|-----|-------|
| TS-990S | 115200 | 200W | 30 kHz - 60 MHz | Yes | Yes | Yes |
| TS-890S | 115200 | 100W | 30 kHz - 60 MHz | Yes | Yes | Yes |
| TS-590SG | 115200 | 100W | 30 kHz - 60 MHz | No | Yes | Yes |
| TS-2000 | 57600 | 100W | 30 kHz - 1.3 GHz | No | Yes | Yes |
| TS-480SAT | 57600 | 100W | 30 kHz - 60 MHz | No | Yes | Yes |
| TH-D75 | 9600 | 5W | 100 kHz - 524 MHz | Yes | No | No |

#### Lab599 Radios (Kenwood-Compatible CAT)

| Model | Baud Rate | Max Power | Frequency Range | Dual RX | ATU | Split |
|-------|-----------|-----------|-----------------|---------|-----|-------|
| TX-500 | 9600 | 10W | 300 kHz - 30 MHz | No | No | Yes |

### Protocol Command Comparison

Typical wire commands for the main protocol families. Individual models
differ (older Yaesu radios use binary 5-byte CAT, Kenwood TH/TM radios end
commands with CR, and several radios route split or VFO selection with
model-specific commands); the per-protocol sources are authoritative.

| Feature | Icom CI-V | Elecraft | Yaesu CAT (newcat) | Kenwood |
|---------|-----------|----------|--------------------|---------|
| **Protocol Type** | Binary | Text (ASCII) | Text (ASCII) | Text (ASCII) |
| **Terminator** | 0xFD | ; (semicolon) | ; (semicolon) | ; (semicolon) |
| **Set Frequency** | Cmd 0x05 + BCD | `FA00014230000;` | `FA014230000;` (9 digits on most models) | `FA00014230000;` |
| **Get Frequency** | Cmd 0x03 | `FA;` | `FA;` | `FA;` |
| **Set Mode** | Cmd 0x06 | `MD2;` (USB) | `MD02;` (USB) | `MD2;` (USB) |
| **PTT On** | Cmd 0x1C 0x00 0x01 | `TX;` | `TX1;` | `TX;` |
| **PTT Off** | Cmd 0x1C 0x00 0x00 | `RX;` | `TX0;` | `RX;` |
| **Split On** | Cmd 0x0F 0x01 | `FT1;` | `ST1;` or `FT` (model-dependent) | `FT1;` |
| **S-Meter** | Cmd 0x15 0x02 | `SM;` | `SM0;` | `SM0;` |
| **Set-command reply** | ACK/NAK (`FB`/`FA`); some radios also echo the command | None | None | None |

### Supported Modes

Mode support is per model, not per manufacturer. Check
`capabilities.supportedModes` (or `supportedModes(for:)` for a frequency)
before calling `setMode`; an unsupported mode throws a `RigError`.

### Common Use Cases

| Task | Command |
|------|---------|
| **Set 20m SSTV frequency** | `try await rig.setFrequency(14_230_000, vfo: .a)` |
| **Set USB mode** | `try await rig.setMode(.usb, vfo: .a)` |
| **Enable split (+5kHz)** | `try await rig.setFrequency(14_195_000, vfo: .a)`<br>`try await rig.setFrequency(14_200_000, vfo: .b)`<br>`try await rig.setSplit(true)` |
| **Set QRP power (5W)** | `try await rig.setPower(5)` (watts radios; Icom/Xiegu take a percentage, see `capabilities.powerUnits`) |
| **Read current frequency** | `let freq = try await rig.frequency()` |
| **Check if transmitting** | `let isTX = try await rig.isPTTEnabled()` |

## Architecture

### Module Structure

```
Sources/
├── RigControl/              # Core library
│   ├── Core/                # CATProtocol + capability traits, RadioDefinition, catalog
│   ├── RigController/       # Public facade actor, one extension per feature
│   ├── Protocols/           # Icom, Elecraft, Yaesu, Kenwood (+ derived vendors),
│   │                        # TenTec, Xiegu, FlexSmartSDR, Dummy
│   ├── Transport/           # IOKit serial, TCP, Icom LAN, mock
│   ├── Network/             # rigctld-compatible server and command handler
│   ├── Discovery/           # Serial-port and Flex network discovery
│   ├── Events/              # RigStateEvent stream
│   ├── Cache/               # RadioStateCache
│   ├── Models/              # Mode, VFO, RigCapabilities, RigError, capability databases
│   └── Utilities/           # BCD encoding, calibration tables
│
├── RigControlXPC/           # XPC client/server (experimental)
└── RigControlHelper/        # XPC helper executable (experimental)
```

### Protocol Abstraction

Every radio protocol is an actor conforming to `CATProtocol`, a narrow core
covering connection, frequency, mode, PTT and VFO selection:

```swift
public protocol CATProtocol: Actor {
    var transport: any SerialTransport { get }
    var capabilities: RigCapabilities { get }
    func connect() async throws
    func disconnect() async
    func setFrequency(_ hz: UInt64, vfo: VFO) async throws
    func getFrequency(vfo: VFO) async throws -> UInt64
    func setMode(_ mode: Mode, vfo: VFO) async throws
    func getMode(vfo: VFO) async throws -> Mode
    func setPTT(_ enabled: Bool) async throws
    func getPTT() async throws -> Bool
    func selectVFO(_ vfo: VFO) async throws
}
```

Everything else (split, power, levels, RIT/XIT, memory, scan, …) lives in
`Supports*` capability traits that a protocol adopts only when the radio can do
it; `RigController` throws `RigError.unsupportedOperation` otherwise. See the
DocC article *Capability traits and vendor dispatch*.

Current implementations: `IcomCIVProtocol` (Icom and Xiegu), `ElecraftProtocol`,
`YaesuCATProtocol`, `YaesuFT100CAT`, `YaesuFT847CAT`, `YaesuFT1000MPCAT`,
`YaesuPortableCAT`, `KenwoodProtocol`, `THD72Protocol`, `THFamilyCAT`,
`TMFamilyCAT`, `QRPLabsQMXProtocol`, `HamgeekUSDXProtocol`, `TRUSDXProtocol`,
`TenTecOrionProtocol`, `TenTecLegacyProtocol`, `FlexSmartSDRProtocol` and
`DummyCATProtocol`.

## Testing

### Unit and protocol tests

```bash
swift test
```

Tests use Swift Testing and cover encoding, frame construction and parsing,
every protocol against `MockTransport`, the rigctld bridge, and error handling.

### Hardware tests (requires a radio)

Hardware tests in `Tests/RigControlTests/HardwareTests/` are skipped unless the
radio's port is set:

```bash
IC7600_SERIAL_PORT="/dev/cu.usbserial-XXXX" swift test --filter IC7600HardwareTests
```

The variables are `IC7100_SERIAL_PORT`, `IC7600_SERIAL_PORT`,
`IC9700_SERIAL_PORT` and `K2_SERIAL_PORT`. Full per-radio validators live in
`Tools/SwiftRigControlTools/HardwareValidation/` (see above).

## Documentation

The canonical reference is the **[hosted DocC site](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/)** —
built from `Sources/RigControl/RigControl.docc/` on every push to
main. Includes the landing page, curated topic groups, and full
symbol-level reference plus articles on the reactive event stream,
the dummy radio, verification status, adding radios, and Hamlib
migration.

### For App Developers

- **[API Reference (DocC)](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/)** - Every public symbol, with articles on everyday control, the radio catalog and memory channels. The how-to guides below stay in `Documentation/`.
- **[Usage Examples](Documentation/USAGE_EXAMPLES.md)** - Common use cases and patterns
- **[Troubleshooting Guide](Documentation/TROUBLESHOOTING.md)** - Problem solving
- **[Serial Port Guide](Documentation/SERIAL_PORT_GUIDE.md)** - Connection setup
- **[XPC Helper Guide](Documentation/XPC_HELPER_GUIDE.md)** - Mac App Store integration
- **[Hamlib Migration](Documentation/HAMLIB_MIGRATION.md)** - Migrating from Hamlib

### For Contributors

- **[Contributing Guide](CONTRIBUTING.md)** - How to contribute
- **[Adding Radio Support](Documentation/ADDING_RADIOS.md)** - Step-by-step guide for adding new radios
- **[Icom Radio Architectures](Documentation/Development/Icom/ICOM_RADIO_ARCHITECTURES.md)** - Detailed Icom VFO models and quirks

## Contributing

Contributions are welcome! We have extensive documentation to help you get started.

### Adding a New Radio

See our comprehensive [Adding Radio Support Guide](Documentation/ADDING_RADIOS.md) for step-by-step instructions.

**Quick Start:**

1. Check the [Adding Radios Guide](Documentation/ADDING_RADIOS.md)
2. Study similar radios in the codebase
3. Reference official CAT command manual
4. Add radio definition and capabilities
5. Create tests
6. Test with real hardware
7. Submit PR

**We currently support:**
- Icom CI-V protocol (52 radios)
- Yaesu CAT protocol (30 radios)
- Kenwood protocol families (24 radios)
- Elecraft text protocol (6 radios)
- Ten-Tec protocol (6 radios — Orion family + Legacy)
- Xiegu (CI-V compatible) (3 radios)
- Kenwood-derived QRP radios: Lab599 TX-500, QRP Labs QMX, Hamgeek uSDX,
  DL2MAN (tr)uSDX (1 each; QRP Labs also has the QCX/QDX, new in v1.6.0)
- Flex/software-radio protocols (13 definitions, including native SmartSDR slices A–H)

Adding a radio using an existing protocol typically takes 30-60 minutes!

## License

GNU Lesser General Public License v3.0 or later - see [COPYING.LESSER](COPYING.LESSER), [COPYING](COPYING) and [NOTICE](NOTICE).

**What this means for you:**
- ✅ **Use freely** in commercial or open source applications
- ✅ **Link as a library** - your application code remains under your chosen license
- ✅ **Distribute freely** - no restrictions on redistribution
- ⚠️ **Share modifications** - if you modify SwiftRigControl itself, those changes must be shared under LGPL v3.0
- ✅ **Attribution** - minimal requirement to mention you use SwiftRigControl

This follows the same licensing model as [Hamlib](https://hamlib.github.io/), the industry-standard radio control library.

**Closed-source apps** (including Mac App Store apps) should link the
`RigControlDynamic` product rather than `RigControl` (new in v1.6.0). SwiftPM links
`RigControl` statically, while `RigControlDynamic` builds the same code as a
framework embedded in the app's `Contents/Frameworks`, which a user can
replace with a modified build, as the LGPL requires. Also ship the licence
texts (`COPYING`, `COPYING.LESSER`, `NOTICE`) and a link to this repository
with the app, for example in its About window or acknowledgements.

## Authors

- VA3ZTF (Jeremy Jones)

## Acknowledgments

- [Hamlib](https://hamlib.github.io/) and the Hamlib Group: protocol behaviour, calibration tables,
  channel names and the Icom LAN design are derived from its LGPL-licensed library (see [NOTICE](NOTICE))
- Icom CI-V protocol documentation
- Amateur radio community
- SSTV application (original implementation)

## Support

- Issues: https://github.com/jjones9527/SwiftRigControl/issues
- Email: va3ztf@gmail.com

## Roadmap

See [ROADMAP.md](ROADMAP.md) for planned and completed work, and [CHANGELOG.md](CHANGELOG.md) for the release history.

---

**73 de VA3ZTF**
