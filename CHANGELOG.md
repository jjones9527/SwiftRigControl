# Changelog

All notable changes to SwiftRigControl will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

> **Version-numbering note (Phase 0 reconciliation, 2026-05-22):**
> The actual released git tags through April 2026 are `v1.0.0`,
> `v1.0.1`, `v1.0.2`, `v1.0.3`, `v1.0.4`, and `v1.0.6` (1.0.5 was
> skipped). The earlier `[1.1.0]`, `[1.2.0]`, and `[1.3.0]`
> headings that appear lower in this file describe **real shipped
> work that was bundled into the `v1.0.6` release tag on
> 2026-04-30**, not separately released versions. They are
> preserved as historical feature batches.
>
> The **second** `[1.1.0]` heading below — dated 2026-05-29 — is
> the *real* v1.1.0 release, the first feature release after
> v1.0.6. From this release forward, CHANGELOG version headings
> match the git tag they ship under.

## [Unreleased]

## [1.7.0] - 2026-12-30

> Released as v1.7.0: new public API (memory channel sets, cross tones, unsolicited updates, the
> spectrum scope, the Doppler helper, server events) makes this a minor release. Covers backlog
> waves 1 to 6 (2026-12-24 to 27). Waves 1 to 4 were benched on 2026-12-25 on the IC-7100, IC-7600, IC-9700 (USB and LAN), K2,
> ID-51A Plus and TH-D72A (see `Documentation/BENCH_RUN_SHEET_v1.7.0.md`). Waves 5 and 6 (2026-12-26 and
> 27) are mock-tested only but for the operator retests of 2026-12-30 (TH-D72A, ID-51A Plus, IC-7600,
> IC-9700 over USB, IC-7100; the IC-9700 LAN cable pull was not run). 3261 tests pass. Items say
> "Mock-tested only" unless the bench exercised them.

### Added

- **`RigControlServer(eventHandler:)`** reports clients connecting, being turned away and leaving,
  every `T` (PTT) command with its reply and duration, and any other command slower than
  `RigControlServer.slowCommandThreshold` (1 s), for the host app's log (`RigControlServerEvent`).
- **Unsolicited updates.** `RigController.startUnsolicitedUpdates()` / `stopUnsolicitedUpdates()` /
  `isListeningForUnsolicitedUpdates`: an opt-in background reader that publishes Icom CI-V
  transceive reports (frequency, mode, PTT) on `events` between commands (Hamlib's `async`
  option). It takes turns with commands (an unkey waits at most one 20 ms read) and never changes
  the radio's transceive setting; turn that on with `setFunction(.civTransceive, enabled: true)`.
  Refused on non-Icom radios and on the IC-7100 and IC-705 (the library flushes the port before
  each command there). Unsolicited `0x03` broadcasts are decoded as frequency updates, as Hamlib.
  Bench 2026-12-25: works on the IC-9700 (USB and LAN) and on the IC-7600 with CI-V transceive on in its menu (no events with it off); the IC-7100 refuses it; the ID-51A Plus sends no transceive frames.
- **Spectrum scope.** `RigController.startSpectrumScope() -> AsyncStream<ScopeFrame>` /
  `stopSpectrumScope()` / `isStreamingSpectrumScope` and the `ScopeFrame` type: Icom `27 00` sweeps
  reassembled from USB divisions or single LAN frames, with Main/Sub scope, Center/Fixed/Scroll
  modes, edges, centre, span, out-of-range flag and amplitudes. IC-7300, IC-7300MK2, IC-7610,
  IC-7760, IC-7850/7851, IC-905, IC-9700 and IC-R8600 (Hamlib's scope caps); the IC-705 is not
  included (refused, see above). No rendering. Bench 2026-12-25 on the IC-9700: over USB at 115200 baud 4.1 sweeps/s, over LAN 29.5 sweeps/s, 475 amplitudes per sweep; stop, cancel and disconnect each send `27 11 00`. The IC-7100 and IC-7600 refuse it.
- **Satellite Doppler helper.** `DopplerCorrection` (receive = downlink * (1 - v/c), transmit =
  uplink * (1 + v/c) from an app-supplied range rate, positive = receding; no orbit prediction or
  TLE parsing), `LinearTransponder`, `DopplerTracker` / `DopplerUpdatePolicy` (`.linear` 20 Hz,
  `.fm` 1 kHz), `SatelliteFrequencyPair`, `SatelliteVFORouting`, and
  `RigController.prepareSatelliteOperation(routing:)`, `applyDopplerCorrection(_:routing:)`,
  `setSatelliteFrequencies(receive:transmit:routing:)`, `defaultSatelliteRouting()`. On the
  IC-9700, IC-9100 and IC-910H an update is `07 D0`, `05 rx`, `07 D1`, `05 tx`, `07 D0` (Main
  receive, Sub transmit, per Hamlib `icom.c:3070-3077`); it never keys the radio and leaves the
  selected band as it was. Bench 2026-12-25 on the IC-9700: SAT on, Main downlink and Sub uplink with Main still selected, a 20-step pass applied, SAT off and the frequencies restored.
- **CSV for memory channel sets.** `MemoryChannelSet.csvString()`, `MemoryChannelSet(csv:)`,
  `MemoryChannelSet.importCSV(_:)` (CHIRP-compatible generic CSV, written from the format's column
  set, not checked against a CHIRP release; RFC 4180 quoting; the import result lists skipped rows
  and dropped values by line). The JSON format is unchanged. Mock-tested only.
- **IC-7100 / IC-9700 full memory records by bank / band.** `IcomMemoryBank` (A to E),
  `IcomMemoryBand` (144/430/1200), `getMemoryChannel(_:bank:)` / `setMemoryChannel(_:bank:)`
  (IC-7100, channels 1-109) and `getMemoryChannel(_:band:)` / `setMemoryChannel(_:band:)` (IC-9700,
  channels 1-107; split refused). Layout from the Icom CI-V manuals; the read request form
  `1A 00 <group> <channel>` is inferred. Mock-tested only.
- **`IcomCIVProtocol.setMode(_:passband:vfo:)` / `RigController.setMode(_:passband:vfo:)`**
  (Hamlib's passband rule; implemented for the IC-9100 and IC-910H). Mock-tested only.
- **`Scripts/hamlib-diff-audit.py --rows-json`** writes per-row results that
  `hamlib-parity-compare.py` can compare between runs.

- **`MemoryChannelSet`: back up, restore, diff and merge memory channels.** A `Codable`, `Sendable`
  set of memory channels with a stable, versioned JSON form (`jsonData()` / `init(jsonData:)`).
  Unknown fields are ignored, so backups stay readable across releases. `diff(to:ignoring:)` reports
  added, removed and changed channels with the fields that differ, and `merging(_:onConflict:)`
  combines two sets with an explicit `keepExisting` or `preferIncoming` policy.
  `RigController.exportMemoryChannels(_:progress:)` and `importMemoryChannels(_:options:progress:)`
  back up and restore channel ranges one channel at a time. They report empty, written, failed and
  skipped channels, take a stop or continue-and-report failure policy and an off-by-default option
  to clear unlisted channels, and stop cleanly on task cancellation. Supported on Icom (full records
  on the IC-7600 and IC-7300MK2, frequency and mode on the others) and the Dummy radio. Refused
  before any I/O on Kenwood, Yaesu and Elecraft, whose memory commands only recall a channel. CSV
  form added later (see below). Mock-tested only.
- **`CIVCommandSet.controllerAddress`** (default `0xE0`) and a `controllerAddress:` parameter on
  `StandardIcomCommandSet`. Mock-tested only.
- **`YaesuPortableVFOSelection`** (`.ft817`, `.ft857`, `.currentOnly`) and a `vfoSelection:` init
  parameter on the portable Yaesu adapter, default `.currentOnly`. Mock-tested only.
- **`Scripts/generate-hamlib-filter-manifest.py`**, which generates
  `Sources/RigControl/Network/HamlibFilterManifest.swift` from reference `rigctl -m N -u` (run with
  `HAMLIB_BUILD=.build/HamlibParityReference`).
- **Kenwood handhelds and mobiles (TH-D72/D72A, TH-D74/D75, TH-F6A/F7E, TM-D710/V71) support
  `getMemoryChannel` and memory-set export** through their Hamlib channel reads (blank channels are
  skipped), with import on the TH-F6A/F7E and clear on the TH-D75. Import is refused on the
  TH-D72/D74 (Hamlib's write is a stub: `thd72.c:1269`, `thd74.c:2158`), the TH-D75 and the
  TM-D710/V71 (the write needs a tuning step `MemoryChannel` cannot carry). TH-F6A tone writes are
  refused: Hamlib reads the tone as a 0-based index (`th.c:2113`) but writes index + 1
  (`th.c:2278`). Mock-tested only.
- **`ElecraftProtocol.recallMemoryChannel(_:)`** (`MCnnn;`, 0-199, refused on the K2) and
  **`currentMemoryChannel()`** (`MC;`). Mock-tested only.
- **`Scripts/generate-hamlib-mode-list-manifest.py`** and the generated
  `Sources/RigControl/Network/HamlibModeListManifest.swift`.
- **Parity evidence.** `Documentation/PARITY_STATUS_2026-12-24_wave3.md` and first JSON baselines
  for the bridge-connection (`HAMLIB_BRIDGE_CONNECTION_2026-12-24.json`), split
  (`HAMLIB_SPLIT_DIFF_2026-12-24.json`), Kenwood and Yaesu antenna
  (`HAMLIB_KENWOOD_ANTENNA_2026-12-24.json`, `HAMLIB_YAESU_ANTENNA_2026-12-24.json`), SmartSDR
  (`HAMLIB_SMARTSDR_DIFF_2026-12-24.json`) and serial-audit (`HAMLIB_SERIAL_AUDIT_2026-12-24.json`)
  harnesses, plus the level, Icom LAN and receiver baselines (`HAMLIB_LEVELS_2026-12-24.json`,
  `HAMLIB_ICOM_LAN_2026-12-24.json`, `HAMLIB_RECEIVER_DIFF_2026-12-24.json`, updated).
- **`RigCapabilities.supportsIFShift`** (default `true`; `false` on every Icom and Xiegu entry except
  the IC-703, IC-910H and IC-F8101). The dummy radio honours it. Mock-tested only.
- **Tools.** `Bench170`, the bench driver for the run sheet (`id`, `ifshift`, `refusals`, `health`,
  `mem-export`, `mem-import`, `mem-read`, `listen`, `scope`, `doppler`, `ptt-latency`, `sat-tx`);
  `RigctldEmulator --trace` and `-r TH-D72A`. `Bench170 sat-tx` needs `--uplink-band` and refuses
  to key unless the SAT transmit band reads inside it. `THD72Validator` puts the power level back.
  `IcomReleaseValidator --baud N`.
- **Documentation.** The IC-9700 spectrum scope over USB needs CI-V USB baud 115200 and "CI-V USB
  Port" set to "Unlink from [REMOTE]" (at 19200 it NAKs `27 11 01`).
- **Cross tones on memory channels.** `MemoryChannel.crossToneMode` (`CrossToneMode`:
  `.dcsTransmitOnly`, `.toneToDCS`, `.dcsToTone`, `.toneToTone`) says which direction
  `toneFrequency` (transmit), `toneSqelchFrequency` (receive) and `dcsCode` apply to. Follows
  Hamlib `thd74_channel_tones` (`thd74.c:2234`, `ba5c3640c`) and CHIRP `CrossMode`. Additive:
  defaulted init parameter, old JSON decodes. `validate(for:)` refuses a cross mode without exactly
  the values it names. Mock-tested only.
- **IC-9700 split tone types 6-9** read through `crossToneMode` (numbering inferred from the CI-V
  manual `16 5D` table and bench records of type 7). They are not written:
  `setMemoryChannel(_:band:)` refuses a channel with a `crossToneMode` before any I/O, because the
  radio rejects those types in a `1A 00` write. Bench 2026-12-30 on 144 MHz channel 99: a
  byte-for-byte copy of a stored type 7 record was answered `FA`, as were types 4-9, while 0-3 were
  stored; through the library, no tone, TONE, TSQL and DTCS channels were written and read back,
  and the channel was blanked again. This is the first bench run of the IC-9700 banded write.
- **TH-D74/D75 memory reads report cross tones.** Mock-tested only.
- **Memory sets carry cross tones:** JSON key `crossToneMode`, `MemoryChannelField.crossToneMode`,
  CHIRP CSV `Cross` rows (`DTCS->`, `Tone->DTCS`, `DTCS->Tone`, `Tone->Tone`; receive code from
  `RxDtcsCode`). Mock-tested only.
- **`SerialTransport.readUntil(terminator:orAnyOf:timeout:)`**; the default implementation keeps
  existing conformers unchanged. Mock-tested only.
- **`ScopeFrame.filledRanges` and `ScopeFrame.isGapFilled`.** Mock-tested only.
- **IC-7100 and IC-705: `startUnsolicitedUpdates()` now works, and `startSpectrumScope()` on the
  IC-705.** The pre-command port flush is skipped while the background reader runs, as Hamlib with
  `async` on (`misc.c:2494-2503`, `ba5c3640c`). Hamlib offers no async on the IC-7100 (a
  divergence). Mock-tested only.
- **Yaesu FT-710, FT-891, FT-991, FT-991A, FTDX-10, FTDX-101D, FTDX-101MP, FTX-1: noise-blanker
  depth (`NL`):** `YaesuCATProtocol.setNoiseBlankerLevel(_:)`, `noiseBlankerLevel()`,
  `supportsNoiseBlankerLevel`. Bridge `L NB` / `l NB` use Hamlib's units (0...10; `L NB 5` sends
  `NL0005;`; FTX-1 x10 clamped, `NL0010;`). Before, `L NB 5` answered RPRT -1. Mock-tested only.
- **`IcomCIVProtocol.isSatelliteModeRouting`.** Mock-tested only.
- **IC-9700 in satellite mode: mode set on VFO B / Sub, as Hamlib** (owner decision 2026-12-28,
  satellite mode only). `setMode(_:vfo: .b)`, `.sub`, and `.a` after `selectVFO(.b)` (Main) send
  Hamlib's sequence on the band: `07 Dx`, the reads `04`, `1A 03`, `1A 06`, then `06 mode [filter]`,
  `1A 03 width`, `1A 06 data filter` (`icom_set_mode`, `icom.c:2422-2665` at `ba5c3640c`), then the
  previous band again: `setMode(.usb, vfo: .b)` sends `07 D1`, `04`, `1A 03`, `1A 06`, `06 01`,
  `1A 03 28`, `1A 06 00 00`, `07 D0`. Until now `.b` was refused (RPRT -11) and `.sub` sent
  `07 D1`, `06 mode FIL1`, `1A 06`, `07 D0`. `setMode(_:passband:vfo:)` and the bridge's `M`
  passband apply there. Hamlib's `26 00` attempts are not sent (the radio NAKs `26` in satellite
  mode). Mode-set bytes outside satellite mode, and on the IC-7100, IC-7600 and ID-51, are
  unchanged and now pinned by tests. Mock-tested only; not yet benched.
- **rigctld bridge, IC-9700 in satellite mode: `I` and `X` write the Sub (uplink) band** after
  `S 1 Sub` / `S 1 Main`, as Hamlib master: `I` sends `16 5A`, `07 D1`, `03`, `03`, `05 f`, `03`,
  `03`, `07 D0`, `03`, `03` (first `07 D0`, `03`, `03` twice while Hamlib's current VFO is
  unknown); `X` sends `16 5A`, `07 D1`, `03`, `03`, the mode set above, `07 D0`, `03`, `03`.
  `S 0 VFOA` then `s` prints `0 Main`. They answered RPRT -1 (bench recheck 2026-12-27). With the
  cached split off they still answer RPRT -1 with nothing sent; the IC-9100 is unchanged.
  Mock-tested only.
- **`Scripts/generate-hamlib-range-manifest.py`; `hamlib-level-diff.py` INTENTIONAL table.**


### Fixed

- **rigctld: `R None` / `\set_rptr_shift None` set simplex.** `None` is also a VFO name, so the
  bridge took it as the VFO and answered RPRT -1 with nothing sent; a leading token is now a VFO
  only when the shift follows it (`R VFOB None`). Hamlib reads anything but `+` / `-` as no shift
  (`misc.c:1821-1837`). Bench 2026-12-30 on the ID-51A Plus: both forms send `0F 10`.
- **TH-D72 / TH-D72A: `\dump_state` no longer advertises RIT and XIT, and `TIME` is readable.**
  The capabilities left `supportsRIT` / `supportsXIT` at their default (true), so the bridge
  printed function masks `0x81008430` for Hamlib's `0x8430` (`thd72.c:40-43`; the backend has no
  `set_rit` / `set_xit`); `setRIT` / `setXIT` are now refused before any I/O. `parameter(.time)`
  reads `RT`: the radio answers `RT yyyymmddhhmmss`, which is the layout Hamlib's offset-11 parse
  assumes (`thd72.c:1206-1216`); any other layout is refused. `has_get_parm` is now `0x22` as
  Hamlib; `has_set_parm` stays `0x2` (Hamlib declares `TIME` but `thd72_set_parm` refuses it).
  Bench 2026-12-30 on the TH-D72A: masks match `rigctl -m 2033 dump_state` (4.7.2) but for that
  set bit; `\get_parm TIME` read 36974 against `RT 20261230101614`.
- **TH-D74, TH-D75, TM-D710, TM-V71, TH-F6A and TH-F7E: no RIT / XIT.** The same default as on the
  TH-D72: `\dump_state` advertised RIT and XIT, which none of these Hamlib backends has
  (`thd74.c:44-47`, `tmd710.c:101-115`, `thf6a.c:39`, `thf7.c:33` at `2d459f237`; no `set_rit` /
  `set_xit`). The function masks now equal Hamlib's, but for TBURST on the TM and TH-F set masks
  (the bridge does not serve the tone burst). `setRIT` / `setXIT` are refused before any I/O.
  Mock-tested only.
- **rigctld: `\get_parm` prints the value alone**, as rigctld does (`get_parm` is an ARG_OUT
  command, `rigctl_parse.c:345`); the bridge added a stray `RPRT 0` line, which a client would
  read as the next command's reply. `\get_parm ?` / `\set_parm ?` list the names in mask-bit
  order, each followed by a space, as `rig_sprintf_parm` prints them. Bench 2026-12-30 on the
  TH-D72A.
- **`RigControlServer` no longer runs on the main queue.** Its listener and client connections
  ran on `DispatchQueue.main`, so while the host app's main thread was busy no client was admitted
  or answered, not even `T 0`, and a radio keyed by one client could not be unkeyed from another
  (MacWinlink #841, IC-9700 on the air). They now run on a queue of the server's own.
  `RigControlServerMainThreadTests`.
- **Icom radios without select routing: an explicit VFO other than the selected one is reached by
  selecting it, then the selected VFO is selected again.** On the IC-7000, IC-703, IC-718,
  IC-7200, IC-735, IC-7410, IC-751, IC-R6, IC-R7100, IC-R75, IC-RX7, ID-31, ID-51, ID-52 and
  ID-52 PLUS, frequency, mode, receiver-setting and DCD commands act on the selected VFO and
  nothing selected another one, so after `selectVFO(.b)` (rigctld `V VFOB`) `setFrequency(_, vfo:
  .a)` wrote VFO B, and `.b` with A selected wrote A. Now, as Hamlib's `rig_set_freq` /
  `rig_set_mode` / `rig_get_freq` / `rig_get_mode` do for these `targetable_vfo = 0` models
  (`rig.c:2992-3001`, `3094-3100`, `ic7200.c:184`, `id51.c:126` at `ba5c3640c`): select the
  target (`07 00` / `07 01`, `07 D0` / `07 D1` on the ID-51 / ID-52), operate, select the
  previous VFO again, also when the operation fails (its error is reported). Writing the selected
  VFO is still one frame with no select, so the bench-verified ID-51's common-case bytes are
  unchanged; only a call naming the other VFO changes. The IF filter write (`setIFFilter`) now
  reads the selected VFO's mode instead of VFO A's. The Xiegu G90, X6100 and X6200 are unchanged
  (Hamlib addresses them with `0x25`, not modelled). Mock-tested only.
- **Icom radios without select routing: receiver settings and DCD on the other VFO are routed
  too.** On the same 15 radios, `setReceiverSetting` / `receiverSetting` (rigctld `N`, `C`, `D`,
  `R`, `O` and their reads) and `dcd(vfo:)` / `\get_dcd` naming VFO B while A is selected were
  refused before any I/O; they now select B, operate and select A again, also when the operation
  fails (ID-51: `07 D1`, `15 01`, `07 D0`). Hamlib switches for each of them (`rig_get_dcd`
  `rig.c:5043-5055`, `rig_set_ts` `rig.c:7130-7139`, the repeater calls and `tones.c:129-137` at
  `ba5c3640c`). The selected VFO is still one bare frame. Radios with no select for B and the
  Xiegu G90 / X6100 / X6200 still refuse. Decided 2026-12-28 (#16). Mock-tested only.

- **QRP Labs QCX/QDX `\dump_state` no longer advertises levels the bridge refuses.** It
  advertised `VOXDELAY` and `IF`, which `L` / `l` refused. Hamlib gives this radio the TS-480's
  level masks (`ts480.c:1663-1664` at ba5c3640c); the QCX/QDX now reports them less `VOXDELAY`,
  `SLOPE_LOW`, `SLOPE_HIGH`, `BKIN_DLYMS` and `METER`, which we do not serve on it (excluded by
  decision, with the reason in `HamlibLevelManifest.swift`). Levels outside that row are refused
  as rigctld refuses them: `l RAWSTR` and `l RFPOWER_METER_WATTS`, which used to be read, now
  answer `RPRT -1` (`l STRENGTH` still reads). The (tr)uSDX, whose Hamlib backend declares no
  levels, now answers `l` with `RPRT -1` and `L` with `RPRT -11`, as rigctld; it served no
  level before either. The library API is unchanged. `HamlibLevelManifest` is regenerated from
  `HAMLIB_CATALOG_2026-12-27.json`; no other radio's row changed. Mock-tested only.

- **TCP, Icom LAN and chunked Icom reads take a reply that already arrived before timing out**,
  the stall fixed for serial reads below. `TCPSerialTransport` checks bytes the connection has
  delivered when a read's timer fires (they used to wait on a task that could be stalled); an Icom
  LAN frame read waits at its deadline for the datagrams the socket had already received; and an
  Icom command read in chunks while unsolicited updates or the scope run (`nextIncomingFrame`)
  takes what has arrived after its deadline. Hamlib waits with `select(2)` in each case.
  Mock- and loopback-tested only.

- **Icom LAN send failures are recorded against the socket**, as Hamlib's `send_raw` does
  (`network_session.c:452-469`). A session that then falls silent is reported lost with
  `.socketError` instead of `.linkTimeout`. Mock- and loopback-tested only.
- **Icom LAN: a CI-V command fails at once when its send fails or the CI-V socket has an error
  pending**, as Hamlib's `icom_network_civ_send` (`network_session.c:2616-2620` at `ba5c3640c`),
  instead of waiting out the reply timeout. It throws `RigError.serialPortError("Icom LAN CI-V
  socket error: <reason> (<errno>)")` (rigctld `RPRT -6`, Hamlib's `-RIG_EIO`), as the serial and
  TCP transports report a failed write. The frame is still sent and kept for retransmit; the
  next packet from the radio clears the error. Mock- and loopback-tested only.

- **Kenwood-protocol queries read past a reply with the wrong prefix**, as Hamlib
  `kenwood_transaction` does (`kenwood.c:680-707` at ba5c3640c), instead of throwing
  `invalidResponse` on it. A late reply to an earlier command, or an unsolicited frame, is skipped
  and the next one read, without writing the command again, up to the Hamlib backend's `.retry`
  (TS-890S and PiHPSDR 1; TS-590S/SG, TS-480, TS-2000, SDR Console, QCX/QDX, QMX, handhelds,
  Hamgeek uSDX and (tr)uSDX 3; Elecraft K3, K3S, KX2, KX3 5; TS-990S, TS-870S, TS-850S, TS-570D/S,
  TS-450S, TS-690S, TS-940S, TS-950S/SDX, TX-500, PowerSDR, Thetis and K2 10; Flex 6000 13); then
  it still throws `invalidResponse`. `?;`, `N;`, `E;` and `O;` are not read past. A timeout still
  throws (Hamlib writes the command again). The `ID;` set-verification loops keep their own budgets.
- **Elecraft (but the K4), TH/TM handhelds and mobiles, TH-D72/D74/D75, Hamgeek uSDX and (tr)uSDX
  discard stale input before each operation and read past wrong-prefix replies**, as their Hamlib
  backends do through `kenwood_transaction` (`kenwood.c:400-401`). The K4 keeps its `ID`-boundary
  recovery, which models Hamlib's separate `k4_query` path. The K2 keeps its timing (the flush adds
  no wait). Mock-tested only.
- **QMX connect verifies `AI0` with `ID`** and fails when the radio rejects it, as Hamlib
  `qrplabs_qmx_open` does (`qmx.c:477-481`); through v1.6.0 it sent an unverified `AI0;` and no
  `ID;`. The QMX's own queries (`MD`, `PC`, `SW`, split, power-scale probe) now flush first and
  read past wrong-prefix replies too.

- **K2 `setIFFilter` selects the filter it names.** It sent the basic `FWxxxx;`, which the K2
  ignores the value of and steps to the next crystal filter (KIO2 Programmer's Reference rev E);
  it now sends `K22;` `FW0000n;` `K20;` for FLn, as Hamlib `k2_set_mode` (`k2.c:391-415`).
  `getIFFilter` returns the filter number from the extended `FW` reply instead of a width bucket;
  FL4 has no `IFFilter` case and reads as `.filter3`. Mock-tested only.

- **K2 connect saves the extension level and disconnect restores it.** Connect reads `K2;` and
  selects `K20;`, the level `k2_open` ends at (`k2.c:681-712`); disconnect sends the saved
  `K2n;` before `AI`, as `elecraft_close` (`elecraft.c:411-421`). Before, a K2 left at `K22` by
  the operator ended the session at `K20` after any `m` / `getIFFilter`. A K2 that doesn't answer
  `K2;` still connects (Hamlib fails the open) and nothing is restored. Mock-tested only.

- **Pegasus (TT-550) `l RAWSTR` reads `?X`**, as Hamlib `tt550_get_level` (`tt550.c:1236-1255`),
  and prints `(byte1 << 8) + byte2` with the C `char` sign extension of the macOS Hamlib build.
  It printed the `?S` S digit. Mock-tested only.

- **Yaesu newcat `selectVFO` (rigctld `V`) selects the receive VFO with `VS0;` / `VS1;`**, as
  Hamlib `newcat_set_vfo` (`newcat.c:1981-2125`) and `ftx1_set_vfo`, on the FT-450 / 450D, FT-950,
  FT-2000, FTDX-1200 / 3000 / 5000 / 9000, FTDX-10, FTDX-101D / MP, FT-710 and FTX-1. It sent the
  `FT` transmit-VFO command, so `V Sub` on an FTDX-101D moved TX instead of the receiver. The
  FT-991 / 991A send nothing (`ft991_set_vfo` only records the VFO) and the FT-891 refuses `V`
  (no `set_vfo` in Hamlib). Split on radios without `ST` still uses `FT`. Connect now reads `VS;`
  where the selected-VFO read already used it (all of those but the FTDX-10, FT-2000 and FT-450 /
  450D), as `rig_open` calls `get_vfo` (`rig.c:2179-2183`). Mock-tested only.

- **The default `readExact` takes a reply that arrived while its task was stalled past the
  deadline**, instead of timing out and leaving it for the next command, as `IOKitSerialPort` does
  since the fix above. Affects transports that use the protocol's default (TCP and test fakes).
  Found on the slower Intel CI runner.

- **A reply that arrives after its timeout is no longer read as the next command's reply.**
  Serial reads (`IOKitSerialPort`) look at the port once more after their deadline, so a reply
  that arrived while the process was stalled is taken instead of being left for the next command
  (Hamlib waits with `select(2)`, `iofunc.c:742-758`). Kenwood and Kenwood-derived radios also
  discard stale input before each operation, as Hamlib `kenwood_transaction` flushes before each
  command (`kenwood.c:400-401`). Found from a CI failure on a loaded runner, where a cancelled
  read's late `FA` reply was returned as the next frequency read. Receive-only recheck on
  2026-12-28 on the IC-7100, IC-7600, IC-9700 and K2: frequency, mode, split and PTT reads clean.

- **Elecraft `m` passband.** The rigctld bridge printed a nominal width for every Elecraft (2400
  for SSB). The K2 now reads the filter width as Hamlib `k2_get_mode` does (`k2.c:429-482`): `MD;`
  `K22;` `FW;` `K20;`, leaving the radio at K20 (no `ID;` after `K20;`). The K3, K3S, K4, KX2 and
  KX3 read `BW;` (`BW$;` for VFO B on the K3, K3S and K4) as `k3_get_mode` does (`k3.c:1161-1170`).
  A failed width read now fails `m`, as in Hamlib. `getIFFilter` on the K2 reads the same extended
  width (basic `FW;` reports only 0000 or 2500 in SSB). Confirmed on a real K2 on 2026-12-27:
  `USB 1600`, as rigctl 4.7.2 prints; the K3 family is mock-tested only. `M <mode> <passband>` on
  the K2 still sends only `MD`.
- **Bench tools refuse unknown arguments.** `RigctldEmulator` ignored options it did not know; on
  the 2026-12-27 bench `--stop-bits 1` was ignored and the K2 ran at 8-N-2, garbling every reply.
  It now exits 2 with a message before opening any port, and accepts `--stop-bits N` as an alias
  of `-C stop_bits=N`. `Bench170` refuses unknown options, and the environment-configured
  validators (IC-7100, IC-7600, IC-9700, ID-51, K2, TH-D72, RadioDiscovery) refuse any argument.

- **rigctld bridge, IC-9700 in satellite mode: `i` and `x` read the Sub (uplink) band** after
  `S 1 Sub`, as Hamlib does (`icom.c:6340-6366`, `6561-6583`): `16 5A`, `07 D1`, `03`, `03`,
  [`04`, `1A 06`], `07 D0`, `03`, `03`. `i` printed Main's frequency, and `x` answered `RPRT -8`
  after the radio refused `26 01`. `S 0 VFOA` then `s` prints `0 Main` (was `0 currVFO`). Found
  and confirmed on a real IC-9700 on 2026-12-27, against rigctl 4.7.2 on the same radio and
  Hamlib master `ba5c3640c`. The IC-9100 and IC-910H are unchanged.

- **rigctld `H` (set_channel): after a refused value, the rest of the line is read as commands**,
  as rigctld does. Mock-tested only.
- **IC-9100: the Doppler/satellite path and VFO selects use a satellite-mode flag** (see Changed).
  Mock-tested only.
- **rigctld bridge: a command with no VFO (or `currVFO`) no longer sends a VFO select on Icom
  radios.** `f` is a plain `03` on the IC-7100 and IC-7600, as in Hamlib (`rig.c:3300-3314`,
  `icom.c:10142-10148` at `ba5c3640c`), so a client connecting (`rigctl -m 2` reads the frequency
  when it opens) no longer moves an operator on VFO B or Sub back to A or Main. Library calls are
  unchanged (`rig.frequency()` still defaults to `.a` and selects). Kept divergence: an explicit
  token naming the current VFO (`f VFOA`) still sends the select; Hamlib skips it
  (`icom.c:10177-10179`). Bench 2026-12-25: IC-7100 on VFO B and IC-7600 on Sub send plain reads with no `07`.
- **IC-7600, IC-7610, IC-7760, IC-7800 and IC-785x read the selected receiver (`07 D2`) when
  connecting**, as Hamlib's `rig_open` does (`rig.c:2180-2184`; `icom_get_vfo` is registered only in
  `ic7600.c:335`, `ic7610.c:471`, `ic7760.c:459`, `ic7800.c:313`, `ic785x.c:459`), so an operator
  who was on Sub stays on Sub after operations on the other receiver. A NAK is retried once after a
  `03` read (`icom.c:3027-3045`); a radio that does not answer still connects, assuming Main.
  Bench 2026-12-25 on the IC-7600: `07 D2` at connect reports Sub and the radio stays on Sub.
- **rigctld `I` (split TX frequency) on Icom now follows `icom_set_split_freq`**
  (`icom.c:6004-6200`): `25 01` on the IC-7300/IC-7300MK2/IC-705 (absolute Main/Sub `25` on the
  IC-7610/7760/785x), exchange-write-exchange (`07 B0`, `05`, `07 B0`) on radios with VFO exchange
  such as the IC-7100 and IC-7600, and select-write-restore otherwise. Known divergences: Hamlib
  wraps the exchange in `07 01` ... `07 00` on the IC-746PRO/IC-7400 class (`rig.c:5495-5560`) and
  we do not (unconfirmed which is right on a radio); a failed write exchanges back before reporting
  the error; the IC-9100 path is unchanged. Bench 2026-12-25: IC-7100 and IC-7600 send `0F`, `0F 01`, `07 B0`, `05`, `07 B0`.
- **Every Icom and Xiegu definition except the IC-92D now skips its own command echo**
  (`echoesCommands: true`), as Hamlib does for every Icom (`icom.c:1095`, `728-765`; `frame.c:303`,
  `504-508`; only the IC-92D is `serial_full_duplex`, `ic92d.c:93`). Before, on a link that echoes
  (a single-wire CI-V jack: IC-746, IC-746PRO, IC-756 family, IC-718, IC-706 family and others) the
  echo was read as the reply and every command failed. Skipping is a no-op when the link does not
  echo (mock-proven). 54 definitions changed, including the hardware-verified ID-51A Plus, which has
  not been re-benched with it. `StandardIcomCommandSet.init` and `IC746CommandSet.init` keep their
  public default of `false`. Known divergence: on a non-echoing link a collision byte (`FC`) in a
  reply is now retried where Hamlib returns busy. Mock-tested only.
- **Icom `setIFShift(_:)` sends the nearest `14 04` code and `ifShift()` reads the nearest
  percentage**, so 50 is the knob centre (code 128, previously 127) and reads back as 50
  (previously 49). Values outside 0-100 are refused with `invalidParameter` instead of clamped.
  rigctld `L IF` / `l IF` already sent the raw code, as Hamlib does (`icom.c:3758-3761`, `3845`,
  `3900-3902`). Mock-tested only.
- **rigctld bridge on the Xiegu G90, X6100 and X6200: `L`/`l` answer `RPRT -11` without sending
  anything for a level the Hamlib backend does not declare** (`xiegu.c:141`, `xiegu.c:54`;
  `settings.c:91-94`, `175-178`), and `dump_state` no longer advertises them. G90: MICGAIN,
  MONITOR_GAIN, VOXGAIN, NB; X6100/X6200: MONITOR_GAIN, NB, IF, APF, ANTIVOX. `setMicGain(_:)` on
  the G90 through the library is unchanged. Mock-tested only.
- **K2: a direct `ElecraftProtocol.setPower(_:)` call is clamped to 0-15 W**, as on the K3 family
  and as `kenwood_set_level` clamps (`kenwood.c:4058-4060`), so `setPower(-5)` no longer writes the
  malformed `PC-05;`. Mock-tested only.
- **Elecraft K3/K3S/KX2/KX3 memory recall accepts memory 0 and the per-band quick memories
  100-199** (`MCnnn;`, K3 Programmer's Reference rev. G4 p. 15) and refuses 200 and above. On the
  K2, whose KIO2 reference has no `MC` command, `setMemoryChannel`/`getMemoryChannel` throw
  `unsupportedOperation` instead of sending a command the radio ignores. (K4 assumed to use the K3
  range.) Mock-tested only.
- **Icom: on a link that does not echo, a CI-V collision in the reply fails as busy at once.** On
  USB with CI-V echo off, LAN and the ID-51 cable it was resent up to 20 times; resends now happen
  only once the link has echoed, as in Hamlib (`frame.c:303`, `379-393`, `560-563` at `ba5c3640c`).
  Mock-tested only.
- **IC-92D: frames are sent from controller address 0x80**, as Hamlib does for this full-duplex
  radio (`frame.c:178-182`); previously 0xE0. Mock-tested only.
- **IC-9100 / IC-910H: the split transmit frequency and mode go to Main's VFO B** (`07 01` ...
  `07 00`), as Hamlib does; they were written to the Sub band. Mock-tested only.
- **K2: `memoryChannelCount()` returns 0**, consistent with memory recall and read being
  unsupported (the KIO2 reference has no `MC` command). Bench 2026-12-25: K2 returns 0.
- **FT-100, FT-817, FT-818, FT-857, FT-857D and FT-897D: frequency and mode for another VFO select
  it, operate and select the previous VFO again**, as Hamlib does; previously the `vfo` argument was
  ignored and the selected VFO was written. The FT-897 has no CAT VFO read in Hamlib, so VFO B (and
  `selectVFO`) now throws `unsupportedOperation` instead of writing VFO A. Mock-tested only.
- **Ten-Tec Orion, Orion II and Eagle: `selectVFO(.main)` / `.sub` send `*KM` / `*KS`** to select
  the receiver, as Hamlib does (`orion.c:573-596`); previously they sent nothing. Mock-tested only.
- **Ten-Tec Jupiter: frequency and mode work on VFO B** (`*B` / `?B`, and the B slot of `*M`), as
  Hamlib does; previously VFO B threw. Its rigctld VFO list now shows `VFOA VFOB`. Mock-tested only.
- **rigctld: `\get_dcd`, the `b` (send_morse) mode check and receiver settings sent without a VFO
  (`c`, `n`, `\get_ctcss_sql`, ...) read the current VFO**, as rigctld does, instead of VFO A. An
  Icom on VFO B or Sub is no longer switched to A and back, and a TH-D72 on band B reads band B.
  Bench 2026-12-25: IC-7100 on VFO B sends no `07` for `c`, `get_ctcss_sql` or `b`; TH-D72A `\get_dcd` sends `BY 0` on band A and `BY 1` after `V VFOB`.
- **rigctld: `\dump_state` lists each radio's Hamlib filter widths** instead of a fixed 3000/500 Hz
  for every mode, and `\get_modes` / `\get_mode_bandwidths` report real Narrow and Wide widths. A
  Hamlib `rigctl -m 2` client now caches the radio's normal width (for example 2400 Hz on the
  IC-7100 in USB). Generated from Hamlib (reference build `814b01163`; no filter changes in `rigs/`
  up to `ba5c3640c`) for every radio in the Hamlib catalog; the truSDX and QCX/QDX keep nominal
  per-mode widths. Bench 2026-12-25: filter lines and mode lists equal Hamlib on the K2, IC-7600, IC-7100, IC-9700 and ID-51A Plus; the TH-D72A matches Hamlib's model 2033 (AM FM FMN); IC-7100 `m` reads USB 2400.
- **rigctld: `h` (get_channel) on radios where it is emulated reads the repeater offset, tuning
  step, CTCSS and DCS values**, as Hamlib's `generic_save_channel` does, instead of printing 0.
  Mock-tested only.
- **rigctld: `y` (get_ant) answers `RPRT -11` for any antenna number on Icom and Kenwood radios that
  have no antenna switching**, and `RPRT -1` for a named port on Icoms with more than two antennas
  other than the IC-785x, matching rigctld. Bench 2026-12-25: IC-7100 and IC-9700 answer `RPRT -11`.
- **Health monitor: the heartbeat reads the radio's current VFO with no select.** It read VFO A
  explicitly, so on an Icom sitting on VFO B or Sub every probe was `07 00`, `03`, `07 01`.
  Bench 2026-12-25: IC-7100 and IC-7600 send plain `03` reads at 5 s, no `07` select.
- **rigctld: text after the last `set_channel` (`H`) value on its line now runs as the next
  command**, as in rigctld; it was dropped. Mock-tested only.
- **Ten-Tec Jupiter: setting the frequency reads it back with `?A` / `?B` and retries up to three
  times on a mismatch**, as Hamlib `tt538_set_freq` does (`jupiter.c:445-476`). Mock-tested only.
- **K3 family: the memory count (100 regular memories) is documented** against the `MC` recall range
  0-199, which also covers the per-band quick memories. No behaviour change.
- **IC-9700 banked memory records are 67 bytes with one channel block**, not the 114 bytes (two
  blocks) of the IC-7100, so `getMemoryChannel(_:band:)` / `setMemoryChannel(_:band:)` failed with
  `invalidResponse` on the first read on the real radio. Fixed and re-read on the bench IC-9700
  2026-12-25.
- **Icom CI-V: a failed exchange is now retried as Hamlib's `icom_transaction` does**
  (`frame.c:658-697` at `ba5c3640c`, `.retry = 3`): up to 3 more tries after a 100 ms pause and a
  flush, on `busy`, `invalidResponse` or timeout; never after a NAK, a missing echo on an echoing
  link, a port error, cancellation or a queued unkey; 0 retries on the ID-5100 and over Icom LAN.
  Found on the bench IC-7100 with CI-V transceive on (22 of 132 polls failed on collisions with the
  radio's own frames). A set command whose acknowledgement was lost can be applied twice, as in
  Hamlib. Mock-tested; idle polling re-checked on the IC-7100 and IC-9700 (2026-12-25); the dial-turn
  retest is still to do.
- **Icom LAN: auto-reconnect now recovers after the network cable is pulled and replugged.** Before,
  every later attempt timed out at the socket step until the process was restarted (IC-9700 bench,
  2026-12-25). Each attempt now opens a plain UDP socket and `connect()`s it, as Hamlib does
  (`network_session.c:305`), instead of an `NWConnection`, so it uses the kernel's current routes. A
  failed attempt's entry in `reconnectAttempts` now gives the system error behind a socket failure.
  A host name that does not resolve now fails at once with `invalidHost`. The cause is inferred (not
  reproducible on loopback); fake-radio tested, not yet re-benched.
- **IF shift (`setIFShift` / `ifShift()`, rigctld `IF_SHIFT`, `L IF` / `l IF`) throws
  `unsupportedOperation` before any I/O on Icom radios without a `14 04` IF shift command**; only
  the IC-703, IC-910H and IC-F8101 keep it. The IC-7100 and IC-7600 NAKed `14 04` on the bench. The
  IC-7100 overrides Hamlib's `RIG_LEVEL_IF` declaration (`ic7100.c:71`), which its CI-V manual and
  the bench radio contradict. `h` no longer reads IF on these radios; `dump_state` still prints
  Hamlib's masks. Mock-tested only.
- **Reading the scan-resume function on Icom no longer sends `0E D3`**, which turned scan resume on;
  rigctld `h currVFO` did this on the bench IC-7100. RESUME is now set-only, as in Hamlib
  (`icom.c:7807-7810`), and left out of the bridge's readable-function mask except on the
  IC-746/746PRO/R8600. Mock-tested only.
- **Icom LAN: opening a socket on an address not usable yet** retries until the timeout (it gave
  up to 200 ms early). Mock-tested only.
- **Serial-port discovery probes each candidate radio with its own serial settings** (stop bits,
  parity, flow control); before, every probe used 8-N-1 with no flow control. Mock-tested only.
- **Icom: a CI-V collision jam (`FC FC ...`) with nothing after it** is treated as a collision at
  once, as Hamlib (`frame.c:699-760`, `ba5c3640c`); before it cost a 1 s timeout, or failed with no
  resend at the echo stage. Icom LAN reads also end at the collision byte. Mock-tested only.
- **Icom: a command echo arriving after more than eight unsolicited frames** (one USB scope sweep
  is 11) was taken as the reply and the command failed. Mock-tested only.
- **IC-7600 / IC-7300MK2 memory write:** a channel with both a tone and a tone squelch and no cross
  tone was written as tone squelch only; now refused. Mock-tested only.
- **rigctld `\dump_caps` lists modes in Hamlib's mode-bit order** (was a different order each
  run). Mock-tested only.
- **Bridge `\dump_state` prints Hamlib's own frequency ranges and tuning steps** for the
  TH-D72/D72A, TH-D74, TH-D75, TH-F6A, TH-F7E, TM-D710(G), TM-V71(A) (new `HamlibRangeManifest`).
  Mock-tested only.
- **TM-D710(G), TM-V71(A), TH-F6A, TH-F7E read the control band at connect** as Hamlib's
  `rig_open` (`BC` then `VM n` / `VMC n`); `get_vfo` sends the same exchange. Mock-tested only.
- **TH-D72 `getSplit` threw `invalidResponse` on a healthy radio;** it now returns the state set
  through `setSplit` (how Hamlib keeps it), and while split is on PTT keys band B (`BC 1`,
  `thd72.c:193-216`, `ba5c3640c`). Turning split on or off fails if the radio refuses the band
  change. Split off stays `BC 0` (documented divergence). Mock-tested only.
- **TH-F6A / TH-F7E `selectVFO` was a silent no-op;** it now sends `BC 0` / `BC 1`
  (`th.c:411-447`, `ba5c3640c`). Mock-tested only.
- **Icom IC-7000, IC-703, IC-718, IC-7200, IC-7410, IC-R75, IC-R7100, ID-51, ID-52, ID-52 PLUS;
  Xiegu G90, X6100, X6200:** after selecting VFO B, tuning step, CTCSS tone, DCS code, repeater
  shift and offset were refused with "Setting cannot target receiver B"; they now go to the
  selected VFO as one frame, as Hamlib. (This cleared 51 of 52 undispositioned refused rows; the
  52nd is the FTX-1 METER item.) Mock-tested only.
- **Tools: `THD72Validator` keys only when `RIGCONTROL_PTT_CONFIRM=TH-D72A` is set,** and sends
  PTT off if keying fails part-way.
- **Icom DCD (`\get_dcd`, `dcd(vfo:)`) reads VFO B when it is the selected VFO** on the IC-7000,
  IC-703, IC-718, IC-7200, IC-7410, IC-R75, IC-R7100, ID-51, ID-52 / PLUS, G90 and X6100/X6200; it
  was refused before any I/O. Matches Hamlib `rig_get_dcd` (`rig.c:5034`, `ba5c3640c`).
  Mock-tested only.
- **Icom LAN: a socket receive error no longer ends the socket.** For example `ECONNREFUSED`,
  `ENETDOWN` or `EHOSTUNREACH` while a cable is out. It is noted and cleared by the next packet, and
  only silence for the liveness timeout loses the session, as Hamlib's
  `icom_network_session_recv_timeout` / `check_health` do (`network_session.c:517`, `:1057`). Before,
  a cable pulled and put back within the timeout still lost the session. Mock-tested only.
- **Yaesu FTDX-101D and FTX-1: `L NB` / `l NB` on VFO B / Sub use the Sub receiver (`NL1...`),** as
  Hamlib (`newcat.c:4919`, `ftx1.h:110`). `setNoiseBlankerLevel(_:vfo:)` / `noiseBlankerLevel(vfo:)`
  gain a defaulted `vfo:`. Other models keep `NL0`, as Hamlib does. Mock-tested only.
- **FTX-1 `h` reads a DCS channel's `CN01` code number into `DCS`,** as Hamlib `ftx1_mem.c:478`.
  Mock-tested only.
- **Ten-Tec Pegasus (TT-550) signal strength reads `?S` and scales it as Hamlib** (`tt550.c:1209`);
  it sent the RX-320's `X`. Mock-tested only.
- **Elecraft K4 accepts antenna 4 (`AN4`),** as Hamlib `K4_ANTS` (`k3.c:63`). Mock-tested only.
- **rigctld bridge: `X` on the TS-590S / TS-590SG (and other FR/FT Kenwoods) follows Hamlib's
  assisted path** (`rig.c:5949-6023`) and leaves split on (it used to leave it off). `X` on the
  FT-991 / FT-991A now works (was `RPRT -11`), sending Hamlib's `AB;`-copy sequence
  (`ft991.c:655-735`). Mock-tested only.
- **rigctld bridge: TH-D72 `S 1` with a TX VFO other than B answers `RPRT -1`** (was -11;
  `thd72.c:268-271`), and an IC-9100 mode set whose pre-read is refused answers `RPRT -9` (was -8;
  `icom.c:2756-2760`), as Hamlib. Mock-tested only.


### Changed

- **Renamed six confusable `RigController+*` source files** (internal file names only; no API,
  symbol or behaviour change): `+VFO` → `+VFOSelection`, `+LevelControls` → `+ReceiveLevels`,
  `+SecondaryLevels` → `+TransmitLevels`, `+Power` → `+RFPower`, `+Functions` →
  `+RigFunctions`, `+CacheInvalidation` → `+CacheOverlap`.

- **The DocC catalog is now the only API reference.** `Documentation/API_REFERENCE.md` is a short
  page pointing to the [hosted DocC site](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/)
  and its articles. What it had that DocC lacked moved into new articles (*Controlling a radio*:
  connection, read-backs, power units, level ranges, capabilities and band checks, the `RigError`
  table; *Radio catalog*; *Memory channels*: channel ranges and the cross-tone table; *Guides*:
  links to the how-to guides, which stay in `Documentation/`) and a `BCDEncoding` example. README
  and the guides now link to DocC. Owner decision 2026-12-28.

- **Archived tests cleaned up.** Of the 16 files in `Tests/RigControlTests/Archived/` (never
  built), 15 were deleted because the live suites or the `Tools/` validators cover them: the
  generic `IcomIntegrationTests`, the ten IC-7100 debug programs (PTT `1C 00`, power `14 0A`, mode,
  raw frequency read, VFO, port and baud diagnostics, interactive and live testers),
  `IcomInteractiveTester`, `IC7100VFODebug`, the pre-v1.2.19 `IC7600ModeDebug` (filter byte
  `0x00`), and `main.swift.backup`. `IC7600ComprehensiveTest.swift` stays as a checklist: no live
  hardware suite exercises IC-7600 noise, gain, meter, function, tuner, scan or memory commands.
  Owner decision 2026-12-28.

- **`exportMemoryChannels` skips a channel it cannot read and reports it, instead of ending the
  export.** A channel whose read throws `RigError.unsupportedOperation` (a Yaesu newcat channel in
  a DCS tone mode, P8 3 or above; an Icom tone type its CI-V manual does not list) is left out of
  the set and listed in `MemoryExportReport.skipped` with its error, like an empty channel. New
  `MemoryExportReport.unreadable` lists only those channels. A radio that cannot read channel
  contents at all is still refused before any I/O, and timeouts, port errors, garbled replies and
  a lost connection still end the export. Owner decision 2026-12-28. Mock-tested only.

- **`RigControlServer.start(port: 0)` lets the system choose a free port**, and `port` now
  reports the chosen port instead of `0`.

- **rigctld bridge, levels: every catalog radio refuses a level its Hamlib backend does not
  declare**, as rigctld does (`L` answers `RPRT -11`, `l` answers `RPRT -1`, nothing is sent), and
  `dump_state` reports Hamlib's level masks. The earlier Xiegu-only gate answered -11 to `l`;
  measured rigctld answers -1. The K2 bridge no longer serves AF, RF, NR, NB or RAWSTR; the ID-51
  bridge no longer serves ATT, COMP, MONITOR_GAIN, NB, NR, PREAMP or RF; definition-only examples:
  TS-2000 / TS-480 `RFPOWER_METER_WATTS`, FT-817/857 `RFPOWER_METER`, Flex 6000 STRENGTH. RFPOWER,
  STRENGTH, SWR and ALC are unaffected on the verified radios. The library API is unchanged.
  Mock-tested only.
- **The Hamlib level manifest now includes get-only levels** (14 radios); the Ten-Tec Eagle reports
  `rfGain` as readable. Mock-tested only.
- **rigctld `S 1 VFOA` is a reverse split on Icom radios**, as Hamlib (select VFO B or Sub, then
  `0F 01`); on the IC-9700, IC-9100 and IC-910H it turns split on. It was `RPRT -11`. Bench 2026-12-25: IC-9700 and IC-7100 pass.
- **rigctld `i` and `x` answer `0`** (and an empty mode with width 0) while the cached split is off
  (after `S 0` or an `s` that read off), with no CAT traffic, as rigctld; K3 / K3S still read the
  radio. Mock-tested only.
- **rigctld `s`: Icom, FT-847, FT-817/818 and Jupiter radios report the TX VFO their Hamlib backend
  reports** (e.g. `Sub` on an IC-7600 with Main selected and split on; `0 VFOB` on an IC-7100 on
  VFO B with split off). Bench 2026-12-25: IC-7600 answers `1` / `Sub`; IC-7100 answers `0` / `VFOB` on VFO B.
- **IC-9100 / IC-910H now follow Hamlib** (measured against `simic9100` / `simic910`): VFO A/B and
  Main/Sub select `07 00` / `07 01`; `V MainA` / `MainB` / `SubA` / `SubB` select the band then the
  VFO; split-TX writes with Sub selected go to VFO A; bridge `M` / `X` pass their passband (e.g.
  IC-9100 `M USB 3000`: `06 01 01`, `1A 03 34`, `1A 06 00 00`, `1A 03 34`); the IC-9100 in
  satellite mode selects `07 D0` / `07 D1` and reads satellite mode (`16 5A`) at connect. Kept
  divergence: split-mode `X` writes the transmit VFO. Mock-tested only.
- **Icom split TX frequency: `I` wraps the VFO exchange in a select of the TX VFO** (`07 01`,
  `07 B0`, `05`, `07 B0`, `07 00`) on the IC-703, IC-706 family, IC-718, IC-746, IC-746PRO,
  IC-7400, IC-7000, IC-7200 and IC-7410, and `07 D1` ... `07 D0` on the IC-756 family, as Hamlib.
  Mock-tested only.
- **IC-7400: rigctld `h` / `H` use the native IC-746PRO channel record**, as Hamlib (one Hamlib
  model). Mock-tested only.
- **TS-570D/S and TS-850S: `setMemoryChannel` writes split channels** (`MW0` then `MW1`), as
  Hamlib; channels without split, tones and scan skip are still refused before any I/O.
  Mock-tested only.
- **KX2 / KX3: antenna selection `AN1` / `AN2` is allowed** (`antennaCount` 2), as Hamlib registers
  for both (`k3.c:873-874`, `1031-1032`). Mock-tested only.
- **TH-D74 / TH-D75: PTT sends `TX` / `RX` without a preceding `BC 0`, and `setFrequency` rounds to
  the band's tuning step**, as Hamlib `thd74_set_ptt` / `thd74_set_freq`. TH-D72(A) bytes are
  unchanged. Mock-tested only.
- **Ten-Tec Jupiter (and the RX-320 signal read) discard unread input before each command**, as
  Hamlib's `tentec_transaction` (`tentec.c:65`). Mock-tested only.
- **Dummy radio: `.toggle` selects the other VFO** instead of swapping frequencies, as Hamlib's
  dummy. Mock-tested only.
- **While unsolicited reading is active, Icom commands skip any number of unsolicited frames** for
  up to one response timeout.
- **Internal: every source file is now at or under the 500-line cap** (Dummy, capability databases,
  model catalogs, `RadioDefinition`, `RigCapabilities`, Yaesu quirks, rigctld parser and handler,
  `StandardIcomCommandSet` split by pure moves; `RadioCapabilitiesDatabase+Icom.swift` and
  `+Yaesu.swift` emptied into family files); `linkEchoes` is `private(set)` again.
- **PTT hardware tests and validators can be confirmed without a prompt.**
  `RIGCONTROL_PTT_CONFIRM=<radio>[,<radio>]` confirms them (the variable must name the radio, e.g.
  `IC-7600`; there is no `all`), and `RIGCONTROL_PTT_OBSERVED=<radio>` answers the "did it transmit"
  questions. An unconfirmed PTT test is now reported as skipped (or fails on a toolchain older than
  Swift 6.3) instead of passing. Mock-tested only.
- **The IC-9700 hardware tests and `IcomReleaseValidator` check first** that Sub is not on 2 m and
  that Main is not in DV, and fail with what to change on the radio instead of failing part-way with
  "Radio rejected frequency/mode". Mock-tested only.
- **Kenwood TH-D72/TH-D72A, TH-D74 and TH-D75 set up the control band when they connect**, as
  Hamlib's open does: the TH-D72 is set to band A with `BC 0` (`thd72.c:149-160`); the TH-D74/D75
  read `BC` (`rig.c:2182`, `thd74.c:240-281`). `currentVFO()` and the bridge's `v` now read `BC`,
  and untargeted bridge requests go to that band. Connecting to a TH-D72 now moves its control band
  to A. If the radio does not answer `BC`, the connect still succeeds with band A assumed.
  Mock-tested only.
- **Every memory write that cannot store a cross tone refuses a channel with `crossToneMode`**
  (`unsupportedOperation`, before I/O); the Dummy stores it. CSV import: `Cross` `Tone->Tone` sets
  `.toneToTone`; `->Tone` imports as TSQL with a warning; a cross row missing a value imports with
  no tone. Mock-tested only.
- **Icom spectrum scope over USB:** a lost or out-of-order division no longer drops the sweep;
  divisions are placed by offset and lost ones zero-filled, as Hamlib (`icom.c:9622-9684`,
  `ba5c3640c`). Mock-tested only.
- **Icom: while unsolicited updates or the scope run, an unkey cancels the background read in
  progress** instead of waiting up to 20 ms (serial, TCP and Icom LAN). Mock-tested only.
- **rigctld bridge split cache:** for 1 s after `S`, `s`, `I` or `X`, `s` repeats the cached split
  state and TX VFO without reading the radio (`rig.c:6795-6815`, `ba5c3640c`); on radios Hamlib can
  only answer from its cache (IC-7000, IC-7200, IC-746PRO, IC-756 family, IC-706 / IC-706MKII,
  IC-910H, X6100 / X6200) and the dummy it always does, printing `0 None` before any `S`. `X` with
  split off now turns split on before writing the TX mode (`rig.c:5844-5859`; K3 / K3S after the
  write, never on the K4). This changes what the bench-verified IC-7100 / IC-7600 / IC-9700 send
  for `X` (adds `0F 01`); mode-set bytes unchanged. Mock-tested only. `s` from the cache names the TX VFO Main / Sub on the FTDX-101D / FTDX-101MP, FTX-1 and FT-847, as Hamlib (`misc.c:2252-2293`). `HamlibDiffClient` runs each command on a fresh handler, so the cache is cold as in the per-process `rigctl` the harnesses compare against.
- **IC-9100:** a mode set first reads `04`, `1A 03`, `1A 06` as Hamlib; sends nothing when mode and
  passband are already set; sends the width only when it changes. (Hamlib stores the mode byte as
  the filter for DATA modes, `icom.c:2742-2744`; we send the filter read from `04`.) Mock-tested
  only.
- **IC-9700 reads satellite mode (`16 5A`) at connect,** as Hamlib. In satellite mode VFO A / B
  select Main / Sub (`07 D0` / `07 D1`) and frequency goes through the selected band. `S 1 Main` /
  `S 1 Sub` turn satellite mode on (also IC-9100, IC-910H); `S 1 VFOB` turns it off. Outside
  satellite mode `V MainA` ... `V SubB` select band and VFO. A mode set on the Sub band through VFO
  B in satellite mode is refused (RPRT -11) until bench-checked (superseded 2026-12-28: it now
  follows Hamlib, see Added). Mock-tested only.
- **IC-9100 / IC-9700 in satellite mode:** `I` and `X` answer RPRT -1 and `s` reports `Sub`, as
  Hamlib (on the IC-9700 with the cached split on, `I` / `X` write Sub since 2026-12-28, see Added). `v` on the IC-9100 / IC-910H answers RPRT -11. The IC-9700 `v` is unchanged.
  Mock-tested only.
- **TH-D74, TH-D75, TM-V71(A), TH-F6A, TH-F7E: connect sends `ID` first,** as Hamlib
  `kenwood_open`; a different radio answering still connects. TH-D72 and TM-D710 unchanged.
  Mock-tested only.
- **Bridge `\dump_state` for the TH-D72, TH-D72A and TH-D74 prints range lists in rigctld's
  order:** Hamlib's `rig_init` swaps RX and TX for radios that only declare range list 2
  (`rig.c:1279-1282`, `ba5c3640c`). Mock-tested only.
- **FTX-1 `L METER` with a value that is not a meter is still rejected before I/O** (Hamlib maps it
  to PO; intentional).
- **rigctld bridge: `s` on the IC-705, IC-905, IC-7300 / MK2, IC-9700 and IC-910H prints Hamlib's
  `currVFO` / `otherVFO` until a `V`, `S` or `I` names the current VFO.** `I` and `X` publish
  `otherVFO`. With split on, `s` keeps the cached TX VFO, as Hamlib (`rig.c:2182-2195`,
  `misc.c:2224-2244`, `icom.c:5888-5913`). On the IC-7100 and IC-7600 this means `s` no longer
  follows the radio when split is toggled at the front panel. Mock-tested only.
- **rigctld bridge: repeating `S` with the split state and TX VFO unchanged sends nothing to the
  radio,** as Hamlib (`rig.c:6628-6636`; not on the K3 / K3S / K4). Mock-tested only.
- **rigctld bridge: `s` on the FT-857(D), FT-897(D), FT-100 and TT-550 prints the TX VFO last set**
  (`None` before any), as Hamlib (`ft857.c:873-904`, `tt550.c:1431-1438`). Mock-tested only.
- **Yaesu newcat `getMemoryChannel` refuses a channel whose `MR`/`MT` tone mode (P8) is not 0-2**
  (`unsupportedOperation`) instead of reading it as no tone, so a backup cannot write it back
  without its squelch. `h` still matches Hamlib. Mock-tested only.
- **Kenwood: connect now follows Hamlib's open for `AI` (auto-information;
  `kenwood.c:1519-1783`).** It sends `ID`; on the radio's own reply it reads `AI` and turns it off
  unless it was off (verified with `ID`). Disconnect writes the state back on the TS-590S/SG,
  TS-870S, TS-940S (`AI1`) and TS-990S (`AI2`). Models with no `AI` read (TS-450S/690S/850S/950S/SDX),
  PiHPSDR and the Flex 6000 send `AI0`; PowerSDR and Thetis no longer get an `AI0` they do not have.
  TH-D74/D75 send `AI 0`; TM-V71 and TH-F6A/F7E send Hamlib's `AI` / `AI0`. TX-500, SDR Console and
  QCX/QDX keep their `AI0` (Hamlib's ID table never matches them; upstream does the same for the
  QMX). TH-D72 and TM-D710 connect unchanged. Mock-tested only.
- **TM-D710(G)/TM-V71(A): a memory channel without a name is exported with no name instead of being
  skipped** (Hamlib fails the read). The rigctld `h` read still answers as Hamlib does; an `N` to
  `MN` now answers RPRT -11. Mock-tested only.
- **rigctld bridge: `HamlibModeListManifest` and `HamlibFilterManifest` regenerated** from
  `HAMLIB_CATALOG_2026-12-27.json` (Hamlib `ba5c3640c`). The QRP Labs QMX `get_modes` and
  `dump_state` masks now include USB, LSB and AM (Hamlib `qmx.c:33`). The QCX/QDX now reports
  Hamlib's mode and filter lists, and the (tr)uSDX Hamlib's mode list. No other radio changed.
- **rigctld bridge: memory and channel manifests regenerated** from Hamlib `ba5c3640c`. The
  IC-7760's channel list has eight voice and eight keyer memories, as Hamlib now declares
  (`ic7760.c:340-345`); channel reads and writes are unchanged. The level manifest was not
  regenerated (see ROADMAP 5.10.7, QCX/QDX levels).
- **TS-570D/S, TS-850S: memory channels now store their CTCSS tone,** numbered from 1 as Hamlib's
  `ts570_set_channel` writes it and the radios' `tone_table_base` says (`ts570.c:708-723`,
  `ts850.c:529-544`). `getMemoryChannel` reads it from 1 so a backup round-trips; the rigctld `h`
  read keeps Hamlib's 0-based reading. Mock-tested only.

## [1.6.0] - 2026-12-24

> Released as v1.6.0: the new public `RigctldCommand` cases and new rigctld commands break
> exhaustive switches and add features, which makes this a minor release. Includes the Hamlib upstream digests `75706af`..`c615128f2` (64 commits,
> triaged in [PARITY_STATUS_2026-12-14](Documentation/PARITY_STATUS_2026-12-14.md)) and
> `c615128f2`..`814b01163` (55 commits, triaged in
> [PARITY_STATUS_2026-12-22](Documentation/PARITY_STATUS_2026-12-22.md)).
>
> **Bench, 2026-12-24.** The changes that reach hardware-verified radios were run on real radios on
> the IC-7100, IC-7600, IC-9700 (USB and LAN), Elecraft K2 and ID-51A Plus, following
> [BENCH_RUN_SHEET_v1.6.0](Documentation/BENCH_RUN_SHEET_v1.6.0.md) (results in
> [RADIO_VERIFICATION_STATUS](Documentation/RADIO_VERIFICATION_STATUS.md)). The bench found one
> real bug, the Icom select-without-restore fix below. Skipped: the IC-9700 LAN cable-pull steps
> (4.3, 4.4, owner's decision); deferred: the IC-7600 front-panel channel read, the optional
> minimum-power check on the IC-7100 and IC-9700, and the TH-D72A. **Every port that says
> "Mock-tested only" below has not been on real hardware** (the K3 family, K4, QMX, QCX/QDX,
> Yaesu and the other radios nobody here owns).
- **`getMemoryChannel` / `setMemoryChannel` on Kenwood and Yaesu (newcat) now read and write the
  channel's stored contents, not the current VFO.** This is a public-semantics change: they used to
  recall the channel (`MCnnn;`) and read the VFO; they now use Hamlib's `get_channel` /
  `set_channel` records. Supported: TS-2000, TX-500 and PiHPSDR (0-299; frequency, mode, name,
  split, one of tone / tone squelch / DCS, duplex offset, scan skip), TS-450S, TS-690S and TS-940S
  (frequency, mode, split, scan skip), read-only on the TS-570D/S and TS-850S (`ts570_set_channel`
  truncates the frame at a NUL, `ts570.c:705`), and the Yaesu newcat models (frequency, mode, one
  CTCSS tone or tone squelch; FTX-1 refused). These radios now support memory-set export and
  import. Other Kenwood models (TS-480, TS-590S/SG, TS-870S, TS-890S, TS-950S/SDX, TS-990S and the
  Kenwood-protocol Flex, QRP Labs, Hamgeek and DL2MAN radios) and all Elecraft radios throw
  `unsupportedOperation` for content read and write; recall stays available through
  `selectMemoryChannel` (and `ElecraftProtocol.recallMemoryChannel(_:)`). rigctld `E` / `e` bytes
  are unchanged. Mock-tested only.
- **Channel counts follow Hamlib's channel lists where content is supported:** TS-2000 300,
  TS-940S 10, FT-450 500, other newcat models 99. Mock-tested only.
- **rigctld: `dump_state` range and tuning-step lines and `get_modes` carry each radio's Hamlib
  mode list instead of a fixed `0x1ff`**, so netrigctl clients list the modes rigctld would (for
  example `0x1401dbf` for the IC-7100, `0xc8e` for the K2). As in Hamlib, the list omits some modes
  the radio accepts (IC-7100 WFM, IC-9700 PKT modes); `M` still accepts them. The IC-9700's DD mode
  bit is not carried (rigctl has no name for it). Mock-tested only.
- **rigctld: `h` on an empty TH-F6A or TM-D710 channel answers `RPRT -11`**, as Hamlib does
  (`kenwood.c:578-586`); it was -8 / -9. Mock-tested only.
- **Internal:** `IcomCIVProtocol.swift` is split (the receive loop moved to
  `IcomCIVProtocol+Receive.swift`); the current-VFO task-local is now `CurrentVFORequest.isActive`.
  Parity was re-measured against Hamlib `ba5c3640c`: Hamlib's wire output and declared capabilities
  are unchanged for all 137 catalog radios versus `814b01163`, and six receiver rows (IC-7300 `N`,
  `C`, `\set_ctcss_sql`; IC-9700 `N`, `R`, `O`) now match Hamlib byte for byte (measured against
  the Hamlib simulators).

### Upgrade notes
- **Public API additions that break exhaustive switches:** `RigctldCommand` has three new cases
  (`.getModes`, `.getModeBandwidths(mode:)`, `.sendCommand(command:reply:)`). A `switch` over it
  outside the library needs a `default`. This is why the release is a minor version.
- **rigctld `w` / `W` raw passthrough is off by default.** `w`/`W` answer `RPRT -11` until the app
  opts in with `RigControlServer(allowsRawCommands: true)` (see the security note in
  `NETWORK_CONTROL.md`).
- **rigctld refuses an out-of-range level instead of clamping it.** `L RFPOWER 50` is now `RPRT -1`
  (it used to ask for full power), on every vendor. `RigController.setLevel(_:value:)` on Icom throws
  `invalidParameter` for the same values.
- **Icom 0..1 levels and `setPower(_:)` send the nearest code:** 0.5 is code 128 (was 127), and
  `L RFPOWER` below 0.05 is no longer raised to 0.05.
- **Elecraft connect and disconnect send more:** `AI;` is read and restored, and on K3, K3S, KX2 and
  KX3 the `K2` extension level is saved, set to `K22` and restored.
- **`HamlibLevel` has a new case, `.monitorGain`** (`MONITOR_GAIN`). A `switch` over it outside the
  library needs a `default`.
- **Icom and Xiegu `setMicGain(_:)`, `setCompressorLevel(_:)`, `setMonitorGain(_:)` and
  `setVOXGain(_:)` throw `invalidParameter` for a value outside 0...100** instead of clamping it, and
  send the nearest code: 50% is code 128 (was 127).
- **K3, K3S, KX2 and KX3: connect fails when the radio does not answer `K2;`** with `K20`...`K23`,
  as Hamlib's `elecraft_open` does. It used to continue.
- **The IC-7400 is driven as the IC-746PRO.** FM-N is no longer in its mode list.
- The license files are now `COPYING.LESSER`, `COPYING` and `NOTICE` (was `LICENSE`).

### Added
- **`RigControlDynamic` library product**: the `RigControl` target as a dynamic
  framework (`type: .dynamic`), so a closed-source app (Mac App Store included)
  can embed it as a separate, replaceable framework and meet the LGPL's
  relinking terms. Source-compatible: `import RigControl` is unchanged.
- `RigController.hamlibLevelUnit(_:)` and `SupportsHamlibLevels.hamlibLevelUnit(_:model:)`
  (default `level.unit`) give the unit a level takes on the connected radio, for levels a
  Hamlib backend reads in another unit (the IC-R75's `PBT_IN`/`PBT_OUT` in Hz). Additive.
- `QRPLabsQMXProtocol.getSplitRouting()` reads the QMX's split state and TX VFO from `SP`, `FR`
  and `FT` together, retrying up to three times when they disagree (Hamlib `fa018a65c`,
  `qmx.c:404-451`). Additive.
- **New radio: QRP Labs QCX/QDX** (`RadioDefinition.QRPLabs.qcxQDX`), the 139th catalog
  entry. **Definition-only, not verified on hardware.** Follows Hamlib model 2052
  ("QCX/QDX", `rigs/kenwood/ts480.c:1482-1681`) at upstream master `c615128f2`: a TS-480
  command subset on `KenwoodProtocol`, 115200 baud 8-N-1 with no handshake, PTT over CAT.
  The QRP Labs quirks Hamlib carries are reproduced: the QDX's 36-character `IF` reply is
  accepted, `MD6` / `MD9` read back as DATA-LSB / DATA-USB (and DATA modes are sent that
  way), busy status is a one-digit `BY`, `KY` text is unpadded, and remote power on/off
  throws `unsupportedOperation`. The radio's `TM` clock is not implemented yet.
- `KenwoodLevelProfile.qrpLabsQCXQDX` and the `KenwoodLevelProfile` properties
  `usesQRPLabsModeTable`, `padsCWText`, `acceptsAnyIFReplyLength` and `hasPowerState`, which
  carry those quirks. They are properties rather than new enum cases, so no public `switch`
  breaks. Existing radios are unchanged.
- **rigctld bridge: `w` / `W` raw passthrough** (`\send_cmd`, `\send_cmd_rx`; Hamlib
  `765904d4a`, `rigctl_parse.c:5882-6483` at `814b01163`), **off by default**. Apps opt in with
  `RigControlServer(allowsRawCommands: true)` (or the matching `RigctldCommandHandler`
  parameter); otherwise `w`/`W` answer `RPRT -11` and nothing reaches the radio. This is a
  deliberate divergence: Hamlib rigctld serves them to every client (`rigctl_parse.c:434-435`),
  but raw bytes can key the transmitter without the library's PTT tracking seeing it, and the
  server listens on every interface by default. When enabled: Icom hex frames
  (`w xFE xFE x94 xE0 x03`), Kenwood/Elecraft/Yaesu text as typed, replies framed byte for byte
  as rigctld prints them. The bytes are sent inside the protocol's transaction lock and the state
  cache is cleared afterwards. See the security note in `NETWORK_CONTROL.md`.
- **rigctld bridge: `\get_modes` and `\get_mode_bandwidths`** (Hamlib `11a3d065b`,
  `rigctl_parse.c:3509-3633`). Normal is the radio's default passband; Narrow and Wide print 0
  because radio definitions carry no filter table.
- `RigControlServer.clientSendTimeout` (2 s). New cases `RigctldCommand.getModes`,
  `.getModeBandwidths(mode:)` and `.sendCommand(command:reply:)`; an exhaustive `switch` over
  `RigctldCommand` outside the library needs a `default`.
- `IC746CommandSet.init(civAddress:echoesCommands:)`: the new `echoesCommands` parameter defaults
  to `false`, so existing callers are unchanged. The IC-7400 passes `true`.

### Changed
- **Bench tools.** `RigctldEmulator` accepts `-r ID-51`, refuses an unknown model name (it ran one
  as an IC-7600 without saying so), and closes the radio properly when its TCP port is already in
  use (a K2 was left in `AI0`). New `Scripts/cat-command.py` sends text CAT commands to a serial
  port with no library involved, for bench sheet step 5.1. The Icom hardware `powerControl` tests
  assert the exact percentage read back; they allowed ±5.
- **Parity re-measured against Hamlib `ba5c3640c`:** no row changed verdict
  ([PARITY_STATUS_2026-12-24](Documentation/PARITY_STATUS_2026-12-24.md)).
- The weekly Hamlib upstream watch (`Scripts/hamlib-diff.sh`, `hamlib-watch.yml`) now also
  tracks the newest `Hamlib-X.Y` release branch: a "Release-branch only" section lists
  branch commits with no master counterpart (same-subject backports and NEWS or version
  bumps dropped, watched paths only), release tags such as 4.7.1 now reach the tags
  section, and a newer `Hamlib-X.Y` branch name is flagged. The branch has its own
  `<!-- hamlib-watermark-Hamlib-X.Y: <sha> -->` marker in the digest issue. CI tooling only.
- The license files are now `COPYING.LESSER` (LGPL v3.0), `COPYING` (GPL v3.0, which the
  LGPL builds on) and `NOTICE` (copyright and Hamlib attribution), replacing `LICENSE`. The
  license itself is unchanged.
- Pushing a `v*` tag now runs CI and then publishes the GitHub release from the matching
  CHANGELOG section. Dependabot watches actions and Swift packages; CI pins Xcode 26.
- **Elecraft K4 power uses Hamlib's nominal scale** (`d5b95d29e`, `k3.c:2412-2511`): 10 W, or
  110 W when the `OM` reply shows the PA (`P`). Power is read with `PCX` and its `L`/`H`/`X`
  unit, and written as `PCnnnL` up to 10 W and `PCnnnH` above. A transverter band refuses it.
  `setPower(0)` and levels above the scale now throw `invalidParameter`. rigctld `RFPOWER`,
  `power2mW` and `mW2power` use the same scale, and the relative PO meter now saturates at 1.0
  (the watts reading is unchanged). K4 only; the K2, K3/K3S and KX radios send the same bytes as
  before. Mock-tested only.
- **QRP Labs QMX follows Hamlib's dedicated `qmx.c` backend** (`cd545fb9f`, `0c7609ec3`,
  `fa018a65c`):
  - The mode table is `MD1` LSB, `MD2` USB, `MD3` CW, `MD5` AM, `MD6` DATA-USB (PKTUSB), `MD7`
    CW-R and `MD9` DATA-LSB.
  - FM, RTTY, RTTY-R and DATA-FM are refused before anything is written. `MD8` (SWR tune) reads
    as unsupported.
  - A mode change is read back with `MD;` and fails on a mismatch.
  - Split on is `FR2`. Split off reads `FR;` and sends `FR0` or `FR1`, so simplex B stays on B.
  - `currentVFO()` reads `FR`.
  - Through the rigctld bridge, `X`/`x` (split mode) now work, `s` reports `VFOB` on simplex B,
    and level reads are no longer refused for VFO B (QMX meters are global).

  Mock-tested only.
- **Yaesu FTX-1 settings are checked against the radio's read-back** (`d737b6f90`, `a8b4d4fd3`,
  `5ee2c622a`, `4ddd3c7d1`, `65085e27f`, `f3ee70597`, `7794ae412`, `fa61aaf89`, `a52850917`,
  `a0dc55d87`, `72d2200d2`, `76082c81c`):
  - RF power (`PC`), dial step (`EX0306xx`) and repeater offset (`EX01031x`) use an exchange
    that opens with `AI;`, reads the value back and ignores late replies.
  - After an exchange that stops early, the next one resyncs before reading the mode, the
    frequency or the tuner type.
  - SPA-1 power is rounded to the radio's step instead of truncated.
  - Repeater offsets are rounded to the menu step.
  - rigctld `power2mW`/`mW2power` return `RPRT -11` when the head can't be read, instead of
    assuming 100 W.

  FTX-1 only; other Yaesu radios are unchanged. Mock-tested only.
- **Differential harness: the Yaesu simulator relay can stand in for the model under test.**
  A `simulator@quirks` entry in `hamlib-level-diff.py` lets the relay rewrite the simulator's
  `ID` reply to the model's own (simyaesu always answers `ID0570;`, the FT-991,
  `simulators/simyaesu.c:140`, so Hamlib chose the FT-991 `ANTIVOX` menu for every model,
  `newcat.c:243-271`), zero-pad simftdx101's `PC50;` to `PC050;` (`simftdx101.c:202`; newcat
  compares the read-back exactly and gave "Protocol error"), and answer `PC;` for simulators
  without a `PC` handler. With them, the Yaesu `ANTIVOX` rows and the FTDX-101D/FTDX-10
  `RFPOWER` rows match: our bytes were already Hamlib's. No library change. The remaining level
  DIFFs (FT-991 `BKIN_DLYMS`, TS-590S/SG `SLOPE_*` with a cold mode cache) are explained in
  [PARITY_STATUS_2026-12-22](Documentation/PARITY_STATUS_2026-12-22.md).
- **Icom memory channels: the IC-7300MK2 now reads and writes the whole channel with `1A 00`**,
  in the layout of its CI-V Reference Guide, "Memory channel content" (p. 17, 47 bytes):
  channel, split and select-memory digit, receive block, transmit block, 16-character name.
  `getMemoryChannel` returns frequency, mode with DATA, filter, TONE or TSQL frequency, name,
  and split with the transmit frequency, without disturbing the radio; `setMemoryChannel` writes
  them (the transmit block repeats the receive block with the transmit frequency, as the manual
  recommends). Channels are 1...99 plus 100/101 (scan edges P1/P2, never split); a blank
  channel (`1A 00 <ch> FF`) throws `commandFailed`. DCS, duplex offset, scan skip, lockout and
  power are not in the record and are refused with `unsupportedOperation`. Before, the
  IC-7300MK2 went through Hamlib's emulation (`08`/`09` through the VFO), which stores frequency
  and mode only. The IC-7600's `1A 00` layout (p. 159) moved to the same per-model
  `IcomMemoryContentLayout`, and both now refuse a channel number outside the manual's range
  (IC-7600 0...101) with `invalidParameter` before sending. Hamlib (upstream master `814b011`)
  has no `get_channel`/`set_channel` for either radio, so the layouts follow the manuals alone.
  The IC-7100 and IC-9700 keep the emulated path: their `1A 00` records lead with a memory bank
  or frequency band that `MemoryChannel.number` cannot carry. Clear is unchanged. Not read or
  kept on a rewrite: the select-memory group, IC-7600 D2/D3 (read as DATA, written as D1), and
  an IC-7300MK2 transmit block whose mode or tones differ from the receive block. The IC-7600
  layout passed `memoryWriteReadClear` on the real radio on 2026-12-24 (14.074 USB); the
  IC-7300MK2 layout is mock-tested only, not hardware-verified.
- **IC-R75 `PBT_IN`/`PBT_OUT` are in Hz**, as in Hamlib. `setLevel` and rigctld `L PBT_IN -150`
  send `(int)(Hz / 10 + 128)`, capped at code 255 (`14 07 01 13` for -150 Hz;
  `icom.c:3767-3777` at `814b01163`), and reads give 255 as +1280 Hz and otherwise
  `(code - 128) * 10` (`icom.c:4951-4968`). They were treated as 0..1, so the bridge refused Hz
  values. -1290 Hz and below, where Hamlib would send a negative code as malformed BCD, throw
  `invalidParameter` before anything is written. Other radios keep 0..1. Mock-tested only.

### Fixed
- **Icom: reaching another VFO or band no longer leaves the radio on it.** Reading or writing the
  Sub band (or VFO B) selected it and never selected the previous one again, so after
  `frequency(vfo: .sub)`, a rigctld `get_vfo_info Sub`, or one tick of the poller, commands that
  name no VFO (S-meter, AF and RF gain, squelch, AGC, memory writes) acted on Sub. Measured on the
  IC-9700 on 2026-12-24: `07 D2` answered Sub, `l AF` read the Sub knob, and a memory write stored
  the wrong frequency. Frequency, mode, DCD and receiver-setting operations now select the VFO the
  library last knew was current once they finish, also when the operation fails, as Hamlib does
  (`icom.c:1573-1579`, `1786-1792`, `2469-2470`, `2899-2900`; `rig.c:3366-3381` at `ba5c3640c`). An
  operation on the current VFO sends the same bytes as before. An explicit `selectVFO(_:)`,
  `selectBand(_:)` or a `07 D2` reading sets what "current" means. Known limit: the library does not
  read the selection at connect, so it assumes Main / VFO A until told otherwise. Re-measured on the
  IC-9700 the same day (`07 D2` answers Main; `memoryWriteReadClear` passes), and on the IC-7600
  (`07 D2` answers Main after `get_vfo_info Sub`); the IC-7100 passed the section 1 and 3 suites
  with the fix.
- **`IcomReleaseValidator` runs its AGC round trip in USB.** It ran in FM, where the IC-9700 holds
  AGC at FAST and refuses MEDIUM and SLOW.
- **Cached frequency and mode no longer go stale across overlapping VFO names.** A write through
  one name (`setFrequency(_, vfo: .main)` on the IC-9700, where `.a` is the selected band's VFO;
  or `.main` on Kenwood, where both are `FA`) left another name's cached value in place for up to
  0.5 s, and `selectVFO(_:)` left `.a` answering for the previously selected receiver. Frequency
  and mode writes now drop every cached frequency or mode; `selectVFO(_:)`, VFO operations and
  memory select/write/clear also drop the receiver-scoped settings (AF/RF gain, squelch, preamp,
  attenuator, AGC, NB, NR, IF filter, RIT/XIT, S-meter). This mirrors Hamlib's overlap
  invalidation (`src/cache.c:171-245`, `1076-1081` at `ba5c3640c`). Mock-tested; the section 1
  hardware suites (connection, modeControl, command-after-cancel) pass on the IC-7100, IC-7600 and
  IC-9700 with it.
- **The poller compares against the last value it published**, not the read cache, so a write no
  longer produces a second `frequencyChanged` / `modeChanged` for the same value, and a write to
  one VFO does not make the poller report an unchanged one.
- **Icom CI-V transceive frequency and mode frames are no longer cached as VFO A.** With VFO B
  selected, a dial turn on B was returned by `frequency(vfo: .a)`. The frames carry no VFO
  (Hamlib fires them for `RIG_VFO_CURR`, `icom.c:9732-9764`), so they now invalidate the cache,
  and their events name the last selected VFO instead of always `.a`.
- **Icom/Xiegu mic gain, compressor level, monitor gain and VOX gain send the nearest code**, as
  Hamlib does (`icom_level_code`, `icom.c:3405-3418`, `3781` at `ba5c3640c`): 50% is `01 28` (was
  `01 27`), and reads return the nearest percentage, so 50% reads back as 50 (was 49). This
  changes the bytes sent to the hardware-verified IC-7100, IC-7600 and IC-9700 for about 60 of
  the 101 whole percentages. Bench, 2026-12-24: on the IC-7100, IC-7600 and IC-9700 each of the four
  reads `0.501961` after `0.5`, and `L MONITOR_GAIN 1.5` is refused. The IC-9700's COMP stores
  coarse steps: 0.25 reads back `0.227451` on the IC-7100 and IC-9700.
- **rigctld `L`/`l` MICGAIN, COMP, VOXGAIN and MONITOR_GAIN on Icom use the fraction's own code:**
  `L MICGAIN 0.333` sends 85 (was 84, via a whole percent) and `l MICGAIN` prints `code / 255`
  (`0.501961`, was `0.500000`). `MONITOR_GAIN` is now a Hamlib-unit level
  (`HamlibLevel.monitorGain`) with the same `RPRT -1` refusal as the others. Bench-verified on the
  IC-7100, IC-7600 and IC-9700 on 2026-12-24.
- IC-910H VOX gain goes on `1A 02` (`S_MEM_VOXGAIN`, `icom.c:4074-4085`), not `14 16`.
- TS-990S compressor level rounds as `kenwood_set_level` does (`kenwood.c:4271-4274`, step 1/255
  per `ts990s.c:175`): 1% is `PL003003` (was `PL002002`). Other Kenwoods are unchanged.
- **Elecraft K3, K3S, KX2, KX3: connect fails with a clear error when the radio does not answer
  `K2;` with `K20`...`K23`**, instead of selecting K22 extended mode with nothing to restore.
  Before, the radio was left in K22 after close and other programs saw `PCnnnr` power replies.
  Matches Hamlib `elecraft_open` (`elecraft.c:174-181`). The port is closed on failure so a late
  reply cannot be misread. Mock-tested only; no K3-family radio has been on the bench.
- **Elecraft K3 family and K4: the operator's `AI` and `K2` settings survive a reconnect.** If
  the restore at disconnect fails (link down), the next connect no longer saves our own
  `AI0`/`K22` as the originals; each value is cleared only after a restore the radio confirmed.
  Hamlib re-reads at every open, so this goes beyond it. `AI0;` and both restores are confirmed
  with `ID;`, as Hamlib's `kenwood_transaction` does. The K2's wire bytes are unchanged.
- **Icom IC-7400: driven as the IC-746PRO, as Hamlib does** (`ic746pro_caps`, `ic746.c:418`). VFO
  selection sends `07 00`/`07 01` instead of the Main/Sub `07 D0`/`07 D1`, which went to a
  single-receiver radio before every frequency and mode command. Mode set sends no filter byte
  (`icom.c:2216-2229`), and FM-N is no longer offered. Still definition-only.
- **Icom D-STAR handhelds report 5 W, not 100 W.** `maxPower` on the ID-31, ID-51 (A Plus /
  Plus2), ID-52, ID-52 PLUS and IC-92D said 100, so the rigctld bridge advertised a 100 W TX
  range in `\dump_state` and `Max power: 100 W` in `\dump_caps`. `maxPower` is rated watts on
  every radio; on these `.percentage` radios `setPower` / `power()` still take 0–100 percent and
  are unchanged, and `power2mW` / `mW2power` still follow Hamlib's per-model table. Hamlib's
  `id51.c:145-157` (at `814b01163`) gives the ID-51 the ID-5100's 25/50 W; we use Icom's 5 W. Bench, 2026-12-24, ID-51A Plus: `dump_state` shows
  `1000 5000` for both bands and `dump_caps` shows `Max power: 5 W`.
- **rigctld bridge: a client that stops reading is disconnected after 2 s**, as rigctld does
  (`RIGCTLD_SEND_TIMEOUT_SECONDS`, `tests/rigctld_client.h:18`; `rigctld.c:1650-1656` at
  `814b01163`). Before, its session waited forever for the send to finish.
- **rigctld bridge: a prefixed line that fails to parse keeps its extended header**
  (`+F abc` → `set_freq: abc` then `RPRT -1`, `rigctl_parse.c:2680-2723`).
- **rigctld bridge: `H` / `\set_channel` prompts for each field in extended mode**
  (`Bank Num: `, `Freq: `, ...; `rigctl_prepare_channel`, `rigctl_parse.c:1237-1505`), with the
  header first, and stops at the first value that does not parse with `RPRT -1`.
- `Scripts/hamlib-bridge-diff.py` counts blank lines and sorts `dump_caps` mode lists. Rerun
  against `814b01163`: 82 of 128 framings match, 42 differ only by a feature the Swift dummy
  lacks, and 4 differ (`dump_caps`, and `get_modes` listing more modes than Hamlib's dummy);
  see [BRIDGE_PARITY_2026-12-22](Documentation/BRIDGE_PARITY_2026-12-22.md).

  These bridge changes are mock- and harness-tested only.
- **Icom LAN: a late answer to the reconnect unkey is no longer read as the next reply.** After
  a reconnect that unkeys the radio, the session waited one handshake timeout for the radio's
  ACK or NAK; an answer later than that (or a host stalled past it) was delivered as the reply
  to the application's next command, an `FB` where a frequency was expected, and every reply
  after it could be one behind. For one second after the unkey, the first ACK or NAK is now taken
  as its answer and dropped, since CI-V radios answer in order. After that second, every ACK and
  NAK goes to the application, so a radio that never answers the unkey cannot swallow a later
  ACK, such as the one for the application's PTT ON. The second is twice the 500 ms handshake
  timeout and covers the stream's own loss recovery. Seen as a CI flake (run 51191406566).
  Mock-tested only.
- **Safety: rigctld no longer clamps an out-of-range level to full scale.** A 0..1 level
  (`RFPOWER`, `AF`, `RF`, `SQL`, `NR`, `NB`, `MICGAIN`, `COMP`, ...) whose nearest code on the
  0..255 scale is off 0...255 now gets `RPRT -1`, and nothing is sent. This applies on every
  vendor. Before, the bridge clamped it, so a client that sent a percentage for a fraction
  (`L RFPOWER 50`) asked for full power. The window is Hamlib's (`icom_level_code`,
  `icom.c:3405-3418` at `814b01163`, upstream `fc2ef3320`). Mock-tested only.
- **Icom 0..1 levels go out as the nearest code** (Hamlib `fc2ef3320`). This covers the
  Hamlib-unit levels (`setLevel`), `1A 05` parameters such as BACKLIGHT (IC-746PRO included,
  `a2b6bd90b`), the NR level (scale 240 on the IC-R75), and the bridge's AF/RF/SQL/NR on Icom.
  0.5 is now code 128, not 127, and a level read back and printed as rigctl prints it sets the
  same code again. Values off 0...255 throw `invalidParameter` before anything is written.
  Other vendors keep their Hamlib backends' truncation. Bench, 2026-12-24: `L AF 0.5` reads
  `0.501961` and a value read back and sent again reads the same, on the IC-7100, IC-7600 and
  IC-9700; the rest is mock-tested only.
- **rigctld `L RFPOWER` on Icom and Xiegu sends Hamlib's code.** It went through the
  whole-percent `setPower`, so 0.5 became 50% and then code 127; it now goes out as the nearest
  code, `14 0A 01 28`, as Hamlib does (`icom.c:3781`, `3946-3948` at `814b01163`). `l RFPOWER`
  prints `(float) code / 255` as rigctl does (`icom.c:4942`): code 127 is now `0.498039`, not
  `0.490000`. On the G90 a reply above 255 reads as 1.0 (`xiegu.c:1548-1556`).
  `RigController.setLevel(.rfPower, value:)` and `level(.rfPower)` now work on those radios.
  Every Icom 0..1 level read back is computed in `Float`, so codes 80, 131 and 182 print the
  same sixth decimal as rigctl. Bench, 2026-12-24: `L RFPOWER 0.5` reads `0.501961` on the
  IC-7100, IC-7600 and IC-9700; the G90 and other Xiegu paths are mock-tested only.
- **rigctld `RFPOWER` no longer has a 0.05 floor.** `L RFPOWER` below 0.05 was raised to
  0.05, and `l RFPOWER` reported anything below 0.05 as 0.05. No Hamlib backend raises it: Icom
  and Xiegu send the code as is (`icom.c:3781` at `814b01163`), as do the K3/KX
  (`k3.c:2673-2674`) and the Orion (`orion.c:1202`). `L RFPOWER 0` now sends `14 0A 00 00` on
  Icom and `PC000` on a 100 W Kenwood, and `l RFPOWER` reports what the radio says. Bench, 2026-12-24: on the IC-7600 `L RFPOWER 0`
  gives `RPRT 0`, reads `0.000000`, keys at minimum power and restores to 1.0; the other radios
  are mock-tested only. Hamlib's
  Kenwood and Yaesu newcat backends instead *refuse* a value under the model's minimum (0.05 on
  most, `check_level_param`, `misc.c:1131`, from `kenwood.c:4020` and `newcat.c:4168`); that
  refusal is not reproduced yet. The FTX-1's own head minimum is unchanged. Mock-tested only.
- **rigctld `L RFPOWER` refuses what Hamlib refuses on Kenwood, K2 and Yaesu newcat radios.**
  Hamlib's `kenwood_set_level` (`kenwood.c:4020`) and `newcat_set_level` (`newcat.c:4168`)
  check the value against the model's `level_gran` range (`check_level_param`, `misc.c:1131`,
  compared as `float`) and return `RPRT -1` below the minimum or above 1.0. The minimum is 0.05
  on the TS-2000, TS-480, TS-590S/SG, TS-890S, TS-990S, TX-500, QCX/QDX, PowerSDR, Thetis,
  SDR-Console, K2 and most newcat radios, 0.025 on the FTDX-101MP and 5/255 on the FT-450,
  FT-2000, FTDX-5000 and FTDX-9000; the FlexRadio 6000 refuses only above 1.0. The TS-450S,
  TS-690S, TS-850S, TS-940S and TS-950S/SDX have no RFPOWER in Hamlib and now get `RPRT -11`.
  The TS-570D/S, TS-870S and PiHPSDR don't check in Hamlib and still send any value. Nothing is
  written when refused. `RigController.setLevel(.rfPower, value:)` applies the same check;
  `setPower(_:)` in watts or percent does not. Bench, 2026-12-24: on the real K2, `L RFPOWER 0.04`
  and `50` give `RPRT -1` and change nothing, and 0.5 reads `0.466667`; on the IC-7100, IC-7600
  and IC-9700 `L RFPOWER 50` gives `RPRT -1` and the power is unchanged. Other radios are
  mock-tested only.
- **Elecraft K3, K3S, KX2 and KX3 RFPOWER follows Hamlib's `k3_set_level`/`k3_get_level`.**
  rigctld `L RFPOWER` is a fraction of `k3_get_maxpower` (`k3.c:2387-2439` at `814b01163`):
  110 W when `OM` lists a KPA3/KPA100 (`P`), the KX2/KX3 band limit from `BN` (15, 12, 10 or
  3 W), else 15 W. It is written in the K22 form `PCnnnr` (`k3.c:2673-2676`): above 15 W whole
  watts with `r = 1`, otherwise tenths with `r = 0` (`L RFPOWER 0.5` with a KPA3 is `PC0551`,
  was `PC050`). `l RFPOWER` reads `PCnnn`/`PCnnnr` against the same maximum
  (`k3.c:3048-3075`). Connect now saves the `K2` extension level and sends `K22;`, and
  disconnect restores it before `AI`, as `elecraft_open`/`elecraft_close` do
  (`elecraft.c:170-190`, `411-415`); `setPower(_:)` in watts uses the `PCnnnr` form too
  (`PC0501` for 50 W). The K2 and K4 are unchanged. Mock-tested only.
- **rigctld `L RFPOWER` on Yaesu newcat radios rounds to the nearest step**, as
  `newcat_set_level` does (`(int)((val.f / step.f) + 0.5f)`, `newcat.c:4180` at `814b01163`).
  It truncated watts, so `L RFPOWER 0.507` sent `PC050;` where Hamlib sends `PC051;`. The step
  is one watt (1/200 on the FTDX-101MP). Reads are unchanged. The FT-450, FT-2000, FTDX-5000 and
  FTDX-9000 still use watts where Hamlib's caps use a 1/255 step (`level_gran_yaesu.h:47`);
  their CAT manuals take `PC` in watts. Mock-tested and checked against Hamlib with
  `hamlib-level-diff.py`.
- **rigctld `power2mW` and `mW2power` follow Hamlib per model.** They used the catalog wattage,
  ignored the frequency and mode, and truncated to whole watts. 50% AM on an IC-7300 at
  7.074 MHz gave 50000 mW; Hamlib gives 12500 (the 25 W AM range). Now:
  - Generic `rig_power2mW`/`rig_mW2power` (`rig.c:7462-7587`): the TX range for the frequency
    and mode, `%.0f` rounding, `RPRT -1` off every range. `mW2power` above the range answers
    `RPRT 10` (Hamlib returns `RIG_ETRUNC` positive).
  - `icom_power2mW`/`icom_mW2power` on the IC-705, IC-905, IC-9700, IC-7300 and IC-7300MK2
    (`icom.c:9369-9421`), `newcat_*` by the radio's `ID` (`newcat.c:3546-3716`), `k3_power2mW`
    over `k3_get_maxpower`, `k4_mW2power`'s `RPRT 10`, and `ft817_*` (6 W).
  - `mW2power 0` is `RPRT -1` on every radio, as in `rig_mW2power`.

  The per-radio TX ranges are generated from Hamlib by `Scripts/generate-hamlib-power-table.py`
  and checked with the new `Scripts/hamlib-power-diff.py`, which compares values and return
  codes. Divergence: Hamlib's rigctld drops the client after that `RPRT 10`; we keep the
  connection. Mock- and harness-tested only.
- **Icom `setPower(_:)` sends the nearest code and `power()` reads the nearest percentage.**
  50% went out as `14 0A 01 27` and read back as 49%. It now sends `01 28`, as Hamlib sends
  `L RFPOWER 0.5` (`icom_level_code`, `icom.c:3405-3418`), and every whole percentage reads
  back unchanged. Bench, 2026-12-24: the `powerControl` hardware test reads 5, 10, 25 and 50%
  back exactly on the IC-7100, IC-7600 and IC-9700.
- **Icom LAN: packets addressed to another client are dropped** (Hamlib `5e30a4cdb`,
  `network_session.c:640-650`). A radio still holding the previous client's CI-V stream could
  replay it into a new session. The new session's first reply was then dropped as a copy, and
  the open timed out. Mock-tested with `FakeIcomRadio`. Bench, 2026-12-24, real IC-9700 over LAN:
  8 of 8 and then 20 of 20 back-to-back sessions connected, each ready in under 1 s, each ending
  `✓ Disconnected`. The cable-pull reconnect steps were not run.
- **IC-7760 attenuator steps 24, 36 and 45 dB** were refused. They are now sent and read as
  BCD dB, as in Hamlib (`ic7760.c:326`, `icom.c:3878-3883`). Mock-tested only.
- **Elecraft K3S attenuation is in dB** (Hamlib `5a880dd70`, `k3.c:2603-2614`, `2921-2937`).
  A K3S is recognised by the `R` in its `OM` reply, whichever model it was connected as.
  0, 5, 10 and 15 dB go out as `RA00`/`RA05`/`RA10`/`RA15`, with `RA01` for 10 dB from MCU
  5.35, and read back in dB. Other values throw `invalidParameter`. The first attenuator call
  per connection reads `OM` (and `RVM` for 10 dB). Mock-tested only.
- **Elecraft restores the auto-info mode on disconnect** (Hamlib `e910b7f5e`,
  `elecraft.c:380-392`, `426-431`). Connect reads `AI;` before sending `AI0;`, and disconnect
  sends the saved `AI<n>;` back. Mock-tested, and benched on the real K2 on 2026-12-24 (through an
  adapter that works at one stop bit only): the K2 was in `AI0`, was left in `AI2` while the bridge
  ran and after it disconnected, and was set back to `AI0`; `connection` and `frequencyControl`
  pass.
- **Elecraft K3/K3S `getDCD` reads the `IC` status** (Hamlib `28189d1ab`, `k3.c:1790-1830`).
  `BY` times out on a K3. From MCU 3.76 the squelch flag for the main or sub receiver is read
  from the binary `IC` reply. BSET or an off sub receiver is `unsupportedOperation`. The K2, KX
  and K4 keep `BY`. Mock-tested only. (Measured on a real K2 on 2026-12-24: the K2 does not
  answer `BY;` at all, so `get_dcd` times out with `RPRT -5`. Hamlib 4.7.2 `rigctl -m 2021 …
  get_dcd` does the same, so it is parity.)
- **Elecraft K4 noise blanker acts on the selected receiver** (Hamlib `d9940a8a7`,
  `k3.c:3483-3535`). `NB$` is used after `selectVFO(.b)`, and the `NBn0` and `NBnnmf` replies
  are accepted. Public signatures are unchanged. Mock-tested only.
- `CONTRIBUTING.md` and `Documentation/NETWORK_CONTROL.md` said MIT; the project is
  LGPL v3.0 or later.
- **Icom CI-V frames with one `FE` preamble byte are accepted on serial/USB** (Hamlib
  `1d925e133`, `frame.c:187-197` and `338-342` at `c615128f2`).
  - A reply or broadcast addressed to the controller (`E0`) or to all stations (`00`) that
    arrives as `FE <to> <from> … FD` threw `invalidResponse`. Its missing byte is now
    restored.
  - A shortened echo is skipped only when it matches the command sent, byte for byte.
  - Well-formed frames take exactly the same path as before. Icom LAN already did this.
  - Mock-tested; regression-benched on the real IC-7100, IC-7600, IC-9700 and ID-51A Plus on
    2026-12-24 (connection, mode, command-after-cancel, validators, PTT): no `invalidResponse` and
    no timeout.
- **Elecraft K4 transverter frequencies** (`c7f2f3f0a`, `k3.c:1434-1437`): a K4 frequency read
  back above 54 MHz was refused. 100 kHz to 99,999,999,999 Hz now reads back and is confirmed,
  and a frequency outside that range is refused before anything is sent. Mock-tested only.
- **Elecraft K4 receiver-scope controls** (`5ea476381`):
  - rigctld `X` writes VFO B's mode, reads it back and restores the split state it found.
    Before, it went through the generic VFO B path.
  - Mute is confirmed with one `AG` read instead of being assumed.
  - A VOX read is rejected when the reply is for a different mode group than the current mode.

  Mock-tested only.
- **rigctld bridge** (Hamlib `11a3d065b`, `c615128f2`):
  - `get_vfo_list` no longer adds an extra newline after its separator. Plain mode is now
    `VFOA VFOB \n`, as in `rigctl_parse.c:3490`.
  - `set_ant` refuses antenna numbers outside 1...32, and `get_ant` outside 0...32, with
    `RPRT -1` before the radio is asked (`rigctl_parse.c:218,5665,5687`).

## [1.5.0] - 2026-12-10

> The IC-7100, IC-7600, IC-9700, Elecraft K2, TH-D72A and ID-51A Plus were checked on hardware on
> 2026-12-09/10 against [BENCH_RUN_SHEET_v1.5.0](Documentation/BENCH_RUN_SHEET_v1.5.0.md); results are in
> [RADIO_VERIFICATION_STATUS](Documentation/RADIO_VERIFICATION_STATUS.md). Everything else, including
> Icom LAN on radios other than the IC-9700, is mock-, fixture- or simulator-tested only. The bench
> also found and fixed two CAT faults behind MacWinlink's failed IC-7600 gateway tunes: commands
> interleaving with a status poll, and a cancelled command leaving its reply for the next one (see Fixed). Status:
> [PARITY_STATUS_2026-12-08](Documentation/PARITY_STATUS_2026-12-08.md).
>
> **v1.5.0 is a minor release, not a patch.**
> These public enums that shipped in v1.4.1 gain cases, which break exhaustive `switch` statements in
> client code (checked by diffing every public enum against the `v1.4.1` tag):
> `AGCSpeed.superfast`; `RigFunction.advancedInterceptionPoint`, `.automaticRepeaterOffset`,
> `.beatCancel2`, `.civTransceive`, `.dcsSquelch`, `.rttyFilter` and `.vfoSync`;
> `RadioDefinition.Manufacturer.dl2man`; `RigctldProtocol.ReturnCode.deprecated`; 12 `Mode` cases:
> `psk`, `pskR`, `amSync`, `p25`, `dpmr`, `nxdnVN`, `nxdnN`, `dcr`, `dataUSB2`, `dataUSB3`,
> `dataLSB2` and `dataLSB3`; and 25
> `RigctldCommand` cases: `clientVersion`, `getAntennaForVFO`, `setAntennaForVFO`, `getChannel`,
> `setChannel`, `getClock`, `setClock`, `getDCD`, `getInfo`, `getLockMode`, `setLockMode`, `getMem`,
> `setMem`, `getParm`, `setParm`, `getReceiverSetting`, `setReceiverSetting`, `getSplitFreqMode`,
> `setSplitFreqMode`, `getVFOInfo`, `getVFOList`, `setFuncValue`, `setVFOOpt`, `transceive` and
> `unsupported`. The other new enums (`HamlibLevel`, `HamlibParameter`, `IcomLANError`,
> `KenwoodClarifierStyle` and more) did not exist in v1.4.1, so they break nothing. Those additions
> are not source-compatible, so this cannot ship as v1.4.2. Upgrading from before v1.3.0 also meets
> `IcomRadioModel.id52Plus`, `Manufacturer.hamgeek`/`.qrpLabs` and `Mode.amN`/`.c4fm`/`.dataFMN`/`.dstar`
> (listed under 1.3.0).

### Changed

- Five more Hamlib operations (upstream `8fbfedd`), each with wire fixtures: FT-100 split (`00 00 00 01 01`/`00 00 00 00 01`, read from flags bit 0, `ft100.c:1090-1133`); FT-891 split mode, which as in `ft891_set_split_mode` reads VFO B, sets the mode on VFO A, copies A to B (`AB;`) and restores B's frequency, so the receive mode changes too; FT-920 tuner inline/bypass (`00 00 00 01 81`/`00 00 00 00 81`, read from the status flags, `ft920.c:2397-2560`); FTX-1 dual watch (`FR00;` on, `FR01;` off, `ftx1_vfo.c:386-440`); and the Eagle `l RF` read (`?RMG`), which `rigctl` serves through the shared Orion code although the Eagle caps omit RF (the set stays refused). The FT-100 and FT-891 frames are the backend's; `rigctl`'s frontend also selected VFO B or read status first. Mock-tested only.
- PowerSDR and Thetis `MUTE` (`ZZMA`) and `SQL` (`ZZSO`) functions, ported from Hamlib `powersdr_set_func`/`powersdr_get_func` (`flex6xxx.c:1149-1235`); `SQL` is a rigctld bridge function (no new `RigFunction` case) and now appears in `has_set_func`/`has_get_func`. SDR-Console `RFPOWER` (`PC`, percent) and `BKIN_DLYMS` (`SD`), which it shares with the TS-2000 in Hamlib (`ts2000.c:45`); SDR-Console now advertises power control. Set frames equal `rigctl` except `L RFPOWER 0.5` on SDR-Console: we send `PC050;`, while `rigctl` sends `PC000;` because its first write scales by a power maximum it has not read yet (`kenwood.c:4041-4057`). Mock-tested only.
- Ten-Tec Orion and Orion II RIT/XIT (`*RMR`/`*RMX`, read with `?RMR`/`?RMX`; a non-zero offset is on, ±8000 Hz), ported from Hamlib `orion.c:955-1060`; not on the Eagle. Ten-Tec Jupiter PTT (`Q1`/`Q0`) and split (`*O1`/`*O0`, read with `?O`), ported from `jupiter.c:484-515, 746`; the Jupiter now advertises split. rigctld `L` now reads integer levels with `%d` as `rigctl` does (`rigctl_parse.c:4324`), so `L IF 0.5` sets 0 instead of being refused. Set frames equal `rigctl` for 12 refused rows. Mock-tested only.
- FT-817, FT-818, FT-857, FT-857D, FT-897 and FT-897D split and clarifier, ported from Hamlib `ft817.c`/`ft857.c`/`ft897.c` (upstream `8fbfedd`): split on/off (`02`/`82`); split read from TX status (`F7`) while transmitting and from EEPROM in receive (0x7A on the FT-817/818, 0x8D on the FT-857/897); clarifier offset (`F5`, ±9990 Hz) and switch (`05`/`85`, not on the FT-897D, whose Hamlib caps omit `RIG_FUNC_RIT`). rigctld `J` writes the offset alone and `U RIT` the switch alone, as Hamlib does; `I` turns split on, toggles to the other VFO, sets it and toggles back, as Hamlib's frontend does. The clarifier cannot be read (`j` and `u RIT` stay refused). Frames equal `rigctl` for the 16 refused rows, except that `S` on the FT-857/857D/897D sends only the backend's `02` (`rigctl`'s frontend also toggled and read the VFO first). The FT-817 now advertises split, as its Hamlib backend does. Mock-tested only.
- New `Mode` cases for the modes Hamlib drives and we refused (owner decision 2026-12-07): PSK and PSK-R on the IC-7600, IC-7610, IC-7760, IC-7800, IC-7850 and IC-7851 (`06 12`/`06 13`); synchronous AM (`AMS`, `06 11`) on the IC-R75 and IC-R9500; P25, dPMR, NXDN-VN, NXDN-N and DCR (`06 16`/`18`/`19`/`20`/`21`) on the IC-R30 and IC-R8600; and the IC-F8101's second and third DATA profiles (`USBD2`/`USBD3`/`LSBD2`/`LSBD3`, `1A 36 00 20..23`, read with `1A 34`). rigctld `M`/`m` use Hamlib's names (`PSK`, `PSKR`, `AMS`, `P25`, `DPMR`, `NXDN-VN`, `NXDN-N`, `DCR`, `USBD1..3`, `LSBD1..3`). F8101 frames equal `rigctl` byte for byte. Differences: the receivers send FIL1 after the mode code, as for every other mode there (`rigctl` omits the optional filter byte for `M <mode> 0`); PSK on the HF flagships goes through `06` and `1A 06` rather than `26`, as for every Icom mode; the IC-7800 reads `12`/`13` back as PKTUSB/PKTLSB, as Hamlib does (`frame.c:999-1012`); and `m` on the F8101 prints the first DATA profile as `PKTUSB`/`PKTLSB` where Hamlib prints `USBD1`/`LSBD1` (both parse). The 12 cases break exhaustive `switch` statements over `Mode`. Mock-tested only.
- rigctld `U NR 1` now only switches noise reduction on and keeps the radio's stored level, as Hamlib `RIG_FUNC_NR` does. Through v1.4.1 the bridge read the state first and, if NR was off, also wrote a mid level (`RL008;` on newcat, `14 06` on Icom). Frames now equal `rigctl`: `NR01;` (newcat), `NR1;` (Kenwood, K3/KX), `16 40 01` (Icom). Two exceptions: on the Ten-Tec Eagle NR is a level only, so switching on from 0 still writes a mid level; on the K4, `NRmmn` carries the level, so the bridge writes back the stored level. `RigController.setNoiseReduction(_:)` is unchanged. Mock- and simulator-tested only.
- `USB_AF_INPUT` (USB transmit audio level, `HamlibLevel.usbAFInput`) on the TS-590S (`EX064`), TS-590SG (`EX071`) and TS-890S (`EX00706`); set frames match `rigctl`. Mock-tested only.
- VFO tracking, `U SYNC` (`RigFunction.vfoSync`): IC-7610 and IC-7760 (`16 5E`), FTDX-101D/MP (`SY`); set frames match `rigctl`. Mock-tested only.
- IC-7760 scope on/off (`27 10`) is now offered, as Hamlib declares it; frames match `rigctl`. Mock-tested only.
- Re-measured the older differential evidence against reference `49e08d4` with no changed results ([summary](Documentation/REMEASUREMENT_2026-12-07.md), [coverage](Documentation/HAMLIB_COVERAGE_2026-12-07.md)).
- `Scripts/hamlib-coverage.py --directions` now probes `P`/`p` for every declared parameter instead of listing them all as unbridged.
- IC-7760 functions follow current Hamlib: dual watch (`07 C1`/`C0`/`C2`, Hamlib `48c24e2`) is now offered, and voice squelch is no longer claimed (the radio refuses `16 4C`, Hamlib `43107cd`). Mock-tested only.
- New radio: DL2MAN (tr)uSDX (`RadioDefinition.DL2MAN.truSDX`, `TRUSDXProtocol`), after Hamlib model 2055 (`trusdx.c`, upstream `14c618f`): one VFO, LSB/USB/CW/AM/FM, `ID020` identity, verified set commands, PTT and power-on. Definition-only; no hardware. Frames match `rigctl -m 2055` against a fake radio (13 identical, 3 refused by both, [evidence](Documentation/HAMLIB_TRUSDX_DIFF_2026-12-07.md)). `RadioDefinition.Manufacturer.dl2man` is a new public enum case, which breaks exhaustive `switch` statements. The catalog is now 138 radios.
- SmartSDR slices no longer send `sub slice N` before every frequency, mode and PTT read. They subscribe once at connect and then drain the status lines the radio pushes, as Hamlib does (`smartsdr_get_freq`; the source says a repeated subscribe "causes audio problems", `smartsdr.c:526`). Connect also waits up to 2 s for the first frequency, like `smartsdr_open`. Differential against reference `49e08d4`: 26 of 29 commands now identical on the wire (13 before), none differing only by the re-subscribe. Mock-tested; no Flex radio.
- K4 confirmation readbacks now share one monotonic deadline, after Hamlib `db99ad4`/`04dc309`: each readback waits only for the time left, and a matching reply that arrives after the deadline is discarded instead of turning an expired confirmation into success. `RigError.timeout` or `commandFailed` (old value retained twice) follow as before. Mock-tested only (`ScriptedDelayTransport`); no K4 hardware.
- Documented why the IC-7760 defaults to 115200 baud although Hamlib declares 4800...19200: the radio's CI-V Baud Rate menu governs the REMOTE jack only and the USB CI-V port takes whatever rate the host opens (Hamlib `8b35f35`). No behaviour change.
- Added `Scripts/hamlib-parameter-diff.py`, which compares the frames Hamlib's `rigctl` and `HamlibDiffClient` send for `P` (set_parm) on the 14 Icom models with parameters: 280 comparisons, 130 identical, 150 refused by both sides, 0 differences against reference `49e08d4` ([evidence](Documentation/HAMLIB_PARAMETERS_2026-12-07.md)). Set frames only; `p` and the non-Icom parameters stay wire-fixture tested. The ACK radio in `hamlib-set-matrix.py` now answers the Icom power-status query.
- Added `Scripts/hamlib-bridge-connection-diff.py`, which sends 30 awkward byte streams (split lines, coalesced commands, CRLF, quit, unknown commands, oversized lines, a missing final newline, junk bytes) to Hamlib's `rigctld -m 1` and to `RigctldEmulator`. It found four gaps in `RigControlServer`, now fixed: `Q` quits like `q` (`rigctl_parse.c:317,1671`), a tab separates arguments, a final command with no newline is answered when the client closes, and a line with invalid UTF-8 gets an `RPRT -1` reply instead of being silently dropped. 20 of 30 scenarios now match and the other 10 differ on purpose (rigctld reads one command character at a time; this server answers once per line). Against Hamlib build `91e7b97`, dummy rigs; see `Documentation/HAMLIB_BRIDGE_CONNECTION_2026-12-06.md`.
- Added `Scripts/hamlib-serial-audit.py` (and `HamlibDiffClient --list --serial`), which compares every catalog radio's default baud rate, stop bits, parity and RTS/CTS or XON/XOFF with the serial line Hamlib's backend declares. It found three mistakes, now fixed: the TS-850S default baud is 4800 (was 1200; Hamlib allows only 4800, `ts850.c:111-112`), the IC-92D default baud is 38400 (was 9600; `ic92d.c:108-109`) and the RX-320 no longer enables RTS/CTS (Hamlib `rx320.c:84-86` uses no handshake). The IC-7760's 115200 default is outside Hamlib's 4800..19200 range and is left, flagged as unverified. 127 of 128 serial radios now match. Declared-capability evidence only; see `Documentation/HAMLIB_SERIAL_AUDIT_2026-12-06.md`.
- Added `Scripts/hamlib-smartsdr-diff.py`, a TCP differential harness for the eight native SmartSDR slices (Hamlib models 23005-23012). A fake SmartSDR server records the commands Hamlib's `rigctl` and `HamlibDiffClient --tcp` send for 29 frequency, mode, PTT and CW steps. Measured against Hamlib build `91e7b97` (source `smartsdr.c` identical at `bdd8272`): 13 steps send identical commands, 13 differ only by Swift's per-read `sub slice`, 3 differ for known reasons (narrow FM, RTTY/PKT-FM). Simulator evidence only; see `Documentation/HAMLIB_SMARTSDR_DIFF_2026-12-06.md`. `hamlib-coverage.py` now reports these slices as `tcp-diff-harness` instead of `not-probed-tcp`.
- Added TH-D75 `RAWSTR` (`SM <band>` answering `SM <band>,<0-5>`, `thd74.c:1467`; the raw 0-5 bars, with an approximate S-unit count for display) and FTDX-101D/101MP `TEMP_METER` (`RM9;`, first three digits over 255 times 100 degrees Celsius, `newcat.c:5489`, `6038`). The TS-890S `TEMP_METER` stays unsupported because Hamlib returns ENIMPL for it (`ts890s.c:279-288`). Mock-tested only.
- Added the FT-100 meter block (`ft100_get_level`, `ft100.c:976-1062`): SWR, ALC, S-meter (raw and through `FT100_STR_CAL`), and the get-only `RFPOWER`, `MICGAIN` and `SQL` levels, all from the nine-byte `F7` reply. Added the FT-1000MP get-only `RFPOWER`, `COMP`, `MICGAIN` and `CWPITCH` levels (`ft1000mp.c:1566-1660`; the first byte over 255, `CWPITCH` as the raw byte). A new internal `SupportsMeterSourcedLevels` hook lets the rigctld bridge and `dump_state` serve these (and the FT-817/857/897 `RFPOWER`) from the meters. The FT-847UNI and FT-650 stay unsupported: Hamlib returns ENIMPL for every level on them. FT-100 SWR keeps Hamlib's `(1 + f) / (1 - f)` form, so full reflection is infinite. Mock-tested only.
- Added SWR meters for the Ten-Tec Orion, Orion II, Eagle and Jupiter. Orion and Orion II read `?S` and divide the SWR field by 256 (`tt565_get_level`, `orion.c:1409-1476`); the Eagle computes it from forward and reflected power; the Jupiter reads `?F` and `?R` (`jupiter.c:771-818`). A reply below 1:1 reports 9.99 on the Orion family, as in Hamlib. On the Jupiter, no forward power with no reflected power reports 1 where Hamlib divides by zero. The Pegasus has no SWR path in Hamlib (`tt550_get_level`) and stays unsupported. Mock-tested only.
- Added TX meters for the Yaesu FT-817, FT-818, FT-857/857D and FT-897/897D (`YaesuPortableCAT+TXMeters.swift`; `ft817.c:1065-1112`, `ft857.c:927-956`, `ft897.c:853-985`). FT-817/818 read `F7` then `BD` and map bars through Hamlib's power (0-5 W), ALC (0-100) and SWR tables; unkeyed, every level returns the last value any of them produced, as Hamlib's shared `p->swr` does. FT-857 power is the watts table divided by 2 (144-148 MHz) or 5 (420-450 MHz). FT-897 power is bars/15, SWR is 30 or 1 from the `F7` high-SWR bit, and ALC is `BD` byte 0's high nibble. rigctld `l RFPOWER` on these radios now returns the TX meter, as Hamlib does (it has no power readback there), and the level mask no longer lists `RFPOWER_METER` for them (only the FT-817 and FT-857 declare `RFPOWER_METER_WATTS`). Hamlib's `tx_level_tv` time cache is not reproduced, and the FT-897 ALC and FT-857 band divider read the radio instead of Hamlib's cached TX status and frequency. Mock-tested only.
- Added SWR and ALC meters for the Kenwood TS-850S and TS-870S, which have their own Hamlib `get_level` (`ts850.c:436-499`, `ts870s.c:319-427`). Both select the meter with `RM1`/`RM3` and read it with `RM`; the TS-870S reads first and selects only when another meter is shown. SWR is `60 / (30 - counts) - 1` (150 at 30 counts) and ALC is `counts / 30`. Hamlib's TS-870S SWR path parses the counts but never assigns the result, so the TS-850S formula is used there; this is a documented divergence and the TS-870S scale is unverified. TS-450S and TS-690S stay unsupported, as in Hamlib (`kenwood_get_level` has no SWR or ALC case). Mock-tested only.
- Icom CI-V bus collisions are now handled as Hamlib does (`frame.c:343-367`, `523`). A frame containing the `FC` collision byte, read while the echo of our command is still expected, resends the command after 500 ms, up to 20 times, then throws `RigError.busy`. An `FC` after the echo, or on a radio that does not echo, throws `.busy` without resending. Before, the `FC` was joined to the next frame and the read failed with `invalidResponse`. Mock-tested only.
- Added the VFO A/B toggle (`VFOOperation.toggle`, rigctld `G TOGGLE`) for the FT-817/818, FT-857/857D and FT-897/897D, the only VFO operation Hamlib declares for them.
- Kenwood and Elecraft VFO operations now match Hamlib's `vfo_ops` masks. Kenwood sends `VV` for `copyVFO` (`kenwood_vfo_op`, `kenwood.c:6405`) and no longer sends a bare `MC`/`MR` for `memoryClear`/`memoryToVFO`, which Hamlib rejects and which real radios read as query forms; those two now throw `unsupportedOperation`. TS-2000, TS-480 (SAT and HX) and TS-890S advertise step up/down, band up/down, copy and tune; TS-590S/SG drop band up/down; TS-990S advertises band up/down and tune only (`kenwoodStandard` changed, `kenwoodTS590` and `kenwoodTS990` added). Elecraft K2/K3/K3S/K4/KX2/KX3 advertise step up/down and tune only, and `tune` now sends the model's switch code (`SWH20`, `SWT19`, `SWT20`, `SWT44`, `SW40`; `k2.c:812`, `k3.c:3169`). Mock-tested only.
- Added `stepUp`/`stepDown` (rigctld `G UP`/`G DOWN`) for the TH-F6A, TH-F7E, TM-D710 and TM-V71, sending `UP` and `DW` as Hamlib does (`thf6a_vfo_op`, `thf7e_vfo_op`, `tmd710_vfo_op`); Hamlib implements nothing else for these radios. Mock-tested only.
- Added `stepUp`, `stepDown` and `tune` (rigctld `G UP`/`G DOWN`/`G TUNE`) for the Ten-Tec Orion and Orion II (`tt565_vfo_op`, `orion.c:1953`): `*AS+1`, `*AS-1` (VFO A or B as last selected, as Hamlib tracks `vfo_curr`) and `*TTT`. Hamlib comments that tune "MAY BE BROKEN". TO_VFO/FROM_VFO were added once `set_mem` existed (see the Orion/Eagle memory entry). Mock-tested only.
- rigctld `\dump_state` now prints the radio's real `vfo_ops=` mask (Hamlib `RIG_OP_*` bits, `rig.h:802-815`) instead of a fixed `0x0`, so clients that call `rig_has_vfo_op` over netrigctl see the operations the radio performs.
- Added radio parameters (`P`/`p`: BEEP, BACKLIGHT, APO) for the TM-D710 and TM-V71, read-modify-write on the 42-field `MU` record as `tmd710_set_parm`/`tmd710_get_parm` do (`tmd710.c:2819-2926`): BEEP field 1, BACKLIGHT field 26 (0-8, read as level/8), APO field 37 (0/30/60/90/120/180 min; 180 for index 5). The other 39 fields are written back untouched. Mock-tested only.
- Added VFO scan (`startScan(.vfo)`/`stopScan()`, rigctld `g VFO`/`g STOP`) for the Kenwood-text radios and Yaesu newcat models whose Hamlib backend declares `RIG_SCAN_VFO`: TS-2000, TS-590S/SG, TS-570S/D, TS-450S, TS-690S, TS-940S, TS-990S and Lab599 TX-500 send `SC1`/`SC0` (`SC01`/`SC00` on the TS-990S; `kenwood_scan`), and FT-450/450D, FT-891, FT-991/991A, FT-710, FT-950, FT-2000, FTDX-1200/3000/5000/9000/10/101D/101MP send `SC1`/`SC0` (`newcat_scan`, `newcat.c:7654`). Other scan kinds throw `unsupportedOperation`. Divergence: Hamlib's `newcat_scan` rejects `RIG_SCAN_STOP` before it builds `SC0`, so a scan cannot be stopped through Hamlib on those radios; `stopScan` sends `SC0;` here. rigctld `g VFO <ch>` passes the channel to Yaesu newcat radios as `SC<ch>;` (1 up, 2 down, 0 stops; `YaesuCATProtocol.startVFOScan(channel:)`), and `g ?` lists the radio's scan ops as Hamlib does (`rigctl_parse.c:4942`). Mock-tested only.
- Added the remaining Hamlib `scan_ops` flags found in the measured "no" audit: PiHPSDR VFO scan (`PIHPSDR_SCAN_OP = RIG_SCAN_VFO`, `.scan = kenwood_scan`, so `SC1`/`SC0`) and IC-7760 selected-memory scan (`RIG_SCAN_SLCT`). Other measured "no" scan rows (SDR-Console, FT-1000MP) are advertised in Hamlib but not implemented there and stay off. Mock-tested only.
- Added FTX-1 `performVFOOperation(.tune)` as Hamlib `ftx1_vfo_op` does (`ftx1_vfo.c`, upstream `bdd8272`): `AC123;` when the active antenna's tuner type is ATAS, `AC103;` otherwise and on any failed read. The type comes from `PC;` (head digit) and `VE4;` (SPA-1): a field head without SPA-1 reads the general tuner select `EX030104`; otherwise the active HF antenna `EX030704` then `EX030701`/`EX030702` (`ftx1_ext.c:299-340`). Read at tune time, not cached at open. Mock-tested only (`FTX1TuneTests`).
- Added memory channel selection: `RigController.selectMemoryChannel(_:vfo:)` / `selectedMemoryChannel(vfo:)` (trait `SupportsMemorySelection`) and rigctld `E` / `e` (`set_mem` / `get_mem`, extended label `Memory#`). Gated per model by the new generated `HamlibMemoryManifest` (Hamlib `Can set/get Mem/Channel` for 86 catalog radios, `Scripts/generate-hamlib-memory-manifest.py`). Wire: Icom `08` + big-endian BCD (1 byte below 100, else 2; `icom_set_mem`, no Icom `get_mem` exists), Kenwood `MC %02d` / `MC;`, TS-990S `MN<0|1>%03d` / `MN<0|1>;` (receiver from `CB;` when not given), TS-450S/690S/850S/940S read the channel from `IF` characters 26-27 (`kenwood_get_mem_if`), newcat reads `MC;`, FTX-1 `MC%06d` / `MC<0|1>;`. Not yet: selecting a channel on newcat radios other than the FTX-1 (Hamlib validates the target with a channel read first), and the TH/TM/TH-D7x, Orion/Eagle and Paragon backends. Divergence: replies that are not numeric throw `invalidResponse` where Hamlib's `atoi` returns 0. Mock-tested only.
- Added rigctld `h` / `\get_channel <channel|VFO> <read_only>`: Hamlib's emulated `rig_get_channel` (mem.c:828 and `generic_save_channel`, mem.c:355) built from this bridge's own getters and printed in `dump_chan` form (rigctl_parse.c:5053, checked against the reference `rigctl`). The fields read follow each radio's Hamlib chan_list caps (new generated `HamlibChannelManifest`, `Scripts/generate-hamlib-memory-manifest.py`) and Hamlib's level and function names come from the generated `HamlibChannelNames` (`Scripts/generate-hamlib-channel-names.py`). Divergences: no memory-VFO exists here, so a memory channel is read through `08 <ch>` on Icom or `TO_VFO` where declared, else RPRT -12; repeater offset, step, CTCSS and DCS print 0; radios whose Hamlib backend has its own `get_channel` answer RPRT -11. `H` (`set_channel`) is still unsupported. Composite rigctld commands now read their parts through `handleNested`, since `handle` holds a non-reentrant gate. Mock-tested only.
- Added `set_mem`/`get_mem` for the Ten-Tec Orion, Orion II and Eagle (`tt565_set_mem`/`tt565_get_mem`, orion.c:1916/1931): Hamlib only stores the number (initially 0, no I/O); negative numbers are rejected here. With it, `TO_VFO`/`FROM_VFO` (`*KR<vfo><ch>` / `*KW<vfo><ch>`, orion.c:1963) are exposed: Orion and Orion II now advertise TT565_VFO_OPS (dump_state `vfo_ops=0x86c`), the Eagle TT599_VFO_OPS (`0xc`), both checked against the reference `rigctl`. Mock-tested only.
- Added rigctld `H` / `\set_channel <channel>` (rigctl_parse.c:4964, `rigctl_prepare_channel` at :1159, `generic_restore_channel` at mem.c:525). The server reads one value line per field the channel's chan_list row declares (generated `HamlibChannelManifest` caps, Hamlib's fixed order), then selects the channel, writes frequency, mode and width, split and transmit side, antenna, RIT/XIT and functions, and restores the previous channel and VFO. A VFO name or a channel outside the list answers RPRT -2 (`RIG_ECONF`), as in Hamlib. Divergences: a row with no declared fields (e.g. every IC-7600 channel) is refused with RPRT -11 because Hamlib would write zeros to every level and split; levels are never written; repeater offset, step, CTCSS and DCS have no setter; `set_split_vfo` is sent only when the row declares SPLIT; backends with their own `set_channel` answer RPRT -11. Mock-tested only; the body-line reading in `RigControlServer` is covered by socket tests (`RigctldSetChannelSocketTests`).
- Added `newcat_set_mem` (newcat.c:7401) for the newcat Yaesu radios other than the FTX-1: the channel must lie in the model's chan_list (else RPRT -11), is read with `MT%03d;` (FT-991/FT-991A, FT-710, FTDX-101D/MP) or `MR%03d;` (newcat.c:7963; a `?;` reply or a frequency of 1 Hz or less is an empty channel, rejected as invalid), selected with `MC%03d;`, and followed by `VM;` to jump back to the VFO (newcat.c:7498). VFO B and Sub are refused (`RIG_ENTARGET`). Not modelled: Hamlib's per-model `newcat_valid_command` table for `MR`/`MT`/`MC`/`VM`. Mock-tested only.
- Added `set_mem`/`get_mem` for the Kenwood handhelds and mobiles: TH-F6A/F7E (`th_set_mem`/`th_get_mem`, th.c:1700/1741: `BC` then `VMC <band>,1` to enter memory mode, then `MC <0|1>,%03d`; the read is `MC <0|1>` with the channel after the comma, followed by `BC <band>`), TH-D72/D72A and TH-D74/D75 (`thd72_set_mem`, thd72.c:1225, `thd74_set_mem`, thd74.c:1890: `MR <band>,%03d` / `MR <band>`; the D74 family also checks that the reply names the requested band and a channel in 0...999) and TM-D710/V71 (`tmd710_set_mem`, tmd710.c:2146: control band from `BC`, then `MR <band>,%03d` / `MR <band>`). Channels are limited to 0...999 for the 3-digit field. Divergences: Hamlib's cached current VFO is not modelled (TM reads the control band from the radio; TH-F6A/F7E restore the band they read; the D7x use the band this port last selected), and the TH-F6A/F7E read always switches to memory mode. Mock-tested only.
- Added native channel reads, starting with the newcat Yaesu radios (`newcat_get_channel`, newcat.c:7925): new trait `SupportsNativeChannelRead` and public `NativeChannel`, so rigctld `h <channel> 1` answers for the 15 newcat models whose Hamlib backend has its own `get_channel` (`MT<ch>;` on FT-991/FT-991A, FT-710, FTDX-101D/MP, else `MR<ch>;`; frequency, mode, memory flag, RIT/XIT, shift and CTCSS tone/squelch from `common_ctcss_list`; a `?;` reply is an empty channel). `h <channel> 0` answers RPRT -4 (`RIG_ENIMPL`) before any I/O, as Hamlib does after its read; every other backend with a native `get_channel` that is not yet ported answers RPRT -11 (the FTX-1 is covered by the next entry). Mock-tested only.
- Added radio clock control (`RigClock`, `SupportsClock`, `RigController.setRadioClock`/`radioClock`) and rigctld `\set_clock`/`\get_clock`, matching Hamlib's timestamp grammar and reply format. Supported on 13 Icom models whose Hamlib backend sets `icom_set_clock` (addresses generated from `icom_clock_cmds`) and on the TH-D75 (`RT`). Unlike Hamlib, every acknowledgement and reply is checked. Radios have no seconds field on Icom (writes drop it, reads report 0) and the TH-D75 accepts only a zero UTC offset. `RigctldCommand.setClock`/`.getClock` are new public enum cases (the hex short forms 0xf8/0xf9 are not parsed).
- Added TH-D72/D72A auto power-off (read-modify-write of `MU` item 3) and read-only TH-D74 clock time as parameters. Hamlib's TIME setters return an error, so TIME is not writable; its TH-D74 getter parses `RT` at an offset that matches only a different reply layout, so the validated 12-digit form is decoded instead. TH-D72 TIME is not served (no evidence for its reply layout).
- Added TH-F6A/TH-F7E parameters (beep, display lamp, auto power-off) following Hamlib `th_set_parm`; `HamlibParameter.autoPowerOff` (`APO`, minutes) is a new public enum case.
- Added radio parameters (`HamlibParameter`, `RigController.setParameter`/`parameter`) and rigctld `\set_parm`/`\get_parm` with `has_get_parm`/`has_set_parm` masks in `dump_state`. Icom backlight, beep, key light, screen saver, clock, AF/IF audio source and keyer type are served from addresses generated from Hamlib's `extcmds` tables for 16 models; only parameters a model's Hamlib masks declare are exposed. ANN and BANDSELECT are not ported. `HamlibParameter`, `SupportsHamlibParameters` and `RigctldCommand.setParm`/`.getParm` are new public API (the two enum cases break exhaustive `switch` statements).
- Fixed the FTX-1 RF power meter to follow Hamlib `bdd8272`: the new calibration table (150 W at raw 235), a tenth of that reading on a field head, and a fraction of the head's 10 W or 100 W maximum.
- Added Icom IC-746/746PRO/7400 and IC-756PRO/PROII/PROIII RTTY-filter control through rigctld and `RigFunction.rttyFilter`.
- Added read-only receiver-overflow reporting through rigctld for IC-705, IC-7300/MK2, IC-7610, IC-7760, IC-905, IC-9700 and IC-R8600.
- Added rigctld monitor on/off and readback for Kenwood TS-2000, TS-480SAT/HX and TS-590S/SG, using their monitor level.
- Enabled the IC-703's documented CW keyer and break-in controls, and corrected Icom break-in response parsing.
- Corrected Icom preamp and Boolean function readbacks to validate the CI-V subcommand and decode the actual state byte.
- Limited IC-R8600 preamp and attenuator stages to its documented values, and stopped advertising keyer-only controls for radios without that capability.
- Added the TS-570D/S fast-AGC function through rigctld.
- Enabled the documented tone switch on TS-450S/TS-690S and validated Kenwood tone readbacks.
- Added Ten-Tec Jupiter AF, RF gain, squelch, attenuator, IF shift and AGC controls with binary CAT readbacks. RF gain follows the documented inverted scale. Jupiter frequency, mode and signal reads now use its native command family rather than the incompatible legacy receiver commands.
- Added Jupiter noise blanker, noise reduction and auto-notch functions, preserving their shared settings when changing one.
- Added Eagle preamp, attenuator, AGC, power, noise-reduction and auto-notch controls using its model-specific CAT commands.
- Added direct millisecond break-in delay on the FT-991/991A and FTX-1, including the FTX-1's discrete timing steps.
- Added TH-F6/F7 VOX delay and three-step power control, TS-2000/480/590 millisecond break-in delay, K4 mute emulation, and receiver CW pitch for the IC-R75/R8600/R9500.
- Added Hamlib-unit TH-D72/74/75 VOX delay, TH-D72 and TH-F balance, Orion IF/anti-VOX, and FTX-1 APF, notch, VOX delay, anti-VOX and IF controls. TH-D72/74 VOX delay follows Hamlib's legacy 2500–30000 table; TH-F balance readback follows Hamlib's signed scale.
- Added Orion VOX delay, VOX and optional tuner controls using the manufacturer's ASCII command formats; Hamlib's corresponding setters use inconsistent value formatting.
- Added automatic repeater offset (`ARO`) for the TH-D72, TH-F6/F7 and TM-D710/V71. `RigFunction.automaticRepeaterOffset` is a new public enum case.
- Added advanced interception point (`AIP`) for the TH-D72, TM-D710/V71 and TS-450S/690S/850S, and Hamlib's AIP mapping for IC-R8600 IP+, with rigctld function mapping. `RigFunction.advancedInterceptionPoint` is a new public enum case.
- Added three-state digital-mode squelch (`DSQL`) to rigctld for the Icom IC-R6/R30/R8600 and ID-31/51/52/52 Plus/4100/5100. Unlike the Boolean function interface, rigctld preserves states 0, 1 and 2; values outside this range are rejected.
- Added the second beat-cancel function (`BC2`) for Kenwood TS-480, TS-590, TS-890S and TS-2000, with distinct mode 1 and mode 2 readback.
- Added six-step squelch read/write for the TH-D74/D75 and squelch readback for the TH-D72, including rigctld level masks. TH-D72 writes remain unavailable because Hamlib's setter sends a power-control command.
- Added TH-D72/D74/D75 VOX gain, TH-D75 audio gain, TH-D74 attenuator, TH-F6/F7 VOX gain, attenuator and squelch, and TM-D710/V71 squelch control with model-specific CAT formats and rigctld level reporting.
- Added the IC-R30 attenuator's documented 15, 30 and 45 settings and rejected unsupported settings before sending CAT commands.
- Added Orion/Orion II receiver, transmit and keyer level controls, plus Hamlib's noise-blanker mapping. Added TM-D710/V71 power and reverse controls and TH-F6/F7 beat shift.
- Added Pegasus binary level writes and VOX, automatic notch and noise-reduction functions. Their readback is locally cached because the radio provides no query for these settings.
- Fixed Yaesu rigctld NB and NB2 readback to distinguish modes 1 and 2 and reject malformed noise-blanker replies. The general noise-blanker API continues to report either mode as enabled.
- Added FTX-1 break-in delay, meter selection and band selection in Hamlib units, and the `CSQL` DCS squelch function for supported Icom and Yaesu radios. `RigFunction.dcsSquelch` is a new public enum case.
- Added main-receiver APF function control for the FT-991/991A, FT-710, FT-891, FT-2000 and FTDX-10/101D/101MP/1200/3000/5000, with model-specific CAT frames and capability reporting.
- **rigctld reply framing now matches Hamlib rigctld byte for byte**
- Added the FTX-1 native channel read (`ftx1_get_channel`, ftx1/ftx1_mem.c:544): `MR<5-digit channel>;` gives frequency, RIT/XIT, mode (`PSK`, `RTTY`, `RTTYR`, `PKTLSB` and the rest of the FTX-1 table), shift and tone mode; when a tone is stored the channel is selected with `MC`, the tone is read with `CN00` and the VFO or memory position is restored, as Hamlib does (the front panel briefly changes). DCS codes are read by Hamlib but `NativeChannel` has no DCS field, so they are dropped. Like `ftx1_get_channel`, `h <ch> 0` is accepted (`read_only` is ignored; new `SupportsNativeChannelRead.refusesWritableChannelRead`), numbers outside 1-117 answer RPRT -1 without I/O, and a failed `MR` is an error rather than an empty channel. Mock-tested only.
- Added native channel reads for the Kenwood HF radios whose Hamlib backend has its own `get_channel`: `kenwood_get_channel` (kenwood.c:6559) for TS-450S, TS-570D/S, TS-690S, TS-850S and TS-940S (`MR0<bank><cc>;` then `MR1` for the split side; the tone comes from `kenwood38_ctcss_list` on TS-570 and TS-850S, none on the others; TS-940S uses bank `0` and its own mode table), and `ts2000_get_channel` (ts2000.c:1247, identical in tx500.c:373) for TS-2000 and TX-500 (offset, step, name, CTCSS/DCS, TONE/TSQL/REV and split). An empty channel is RPRT -11 as in Hamlib, `h <ch> 0` is RPRT -4 before any I/O, and a VFO target is RPRT -1 on the TS-2000/TX-500 but reads channel 0 and prints `VFO: VFO` on the others. `NativeChannel` gained name, split/transmit fields, offset, step, DCS, function names and a VFO name, `dump_chan` prints them, and `SupportsNativeChannelRead.readNativeChannel` now takes `isMemory`. Mock-tested only.
- Added native channel reads for the Kenwood handhelds and mobiles whose Hamlib backend has its own `get_channel`: `th_get_channel` (th.c:1899) for TH-F6A/F7E (request chosen from the radio's chan_list row: `MR 0,%03d`, `MR 0,I-n`, `MR 0,Ln`/`Un`, `MR 0,PRn`, `CR 0,n`, `VR n`; step, shift/offset, tone, DCS, mode, optional split read with band digit 1, `MNA` name) and `tmd710_get_channel` (tmd710.c:2178) for TM-D710(G)/TM-V71(A) (`ME %03d` with its sixteen fields plus `MN %03d`; an empty name or a short reply fails the read, as in Hamlib). A VFO target is RPRT -4 and a channel outside the TH-F list RPRT -2; `h <ch> 0` is accepted on the TM radios (Hamlib ignores `read_only` there). New `NativeChannelError` carries those two refusals. TH-D72/D72A/D74/D75 are still unported. Mock-tested only.
- Added native channel reads for the IC-746PRO (`ic746pro_get_channel`, ic746.c:929: `1A 00 <ch>` decoded at Hamlib's `mem_buf_t` offsets, quirks copied and documented in the file, including the always-none repeater shift and the TX block and name that Hamlib reads two bytes early; the band's default offset from `1A 05 14/15/16`; width through `icom2rig_mode` and the radio's filter list) and PiHPSDR (`pihspdr_get_channel`, pihpsdr.c:358, the TS-2000 routine with `common_ctcss_list`/`common_dcs_list`). The catalog's IC-7400 entry shares the callback but its backend is no longer in the Hamlib source, so it still answers RPRT -11, as do TH-D72/D72A/D74/D75 and IC-R75. Mock-tested only.
- Added the first native `set_channel`: FTX-1 (`ftx1_set_channel`, ftx1/ftx1_mem.c:192). New trait `SupportsNativeChannelWrite`; rigctld `H` now hands the parsed body to the backend when Hamlib's radio has its own `set_channel`, and the body now keeps the CTCSS tone and squelch values. The FTX-1 writes VFO B (frequency, mode, FM tone and shift, clarifier) and commits with `BM`, then restores VFO B from the `FB;`/`MD1;` read at entry, as Hamlib does because `MW` is broken in firmware. Modes outside the FTX-1 table and channels outside 1-117 are RPRT -1; every other radio with a native `set_channel` still answers RPRT -11. Mock-tested only.
- Added native `set_channel` for the 14 non-FTX-1 newcat Yaesu models (FT-2000, FT-450/450D, FT-710, FT-891, FT-950, FT-991/991A, FTDX-10, FTDX-101D/MP, FTDX-1200, FTDX-3000, FTDX-5000, FTDX-9000; `newcat_set_channel`, newcat.c:7757): `MW<ch><freq><±clarifier><rit><xit><mode><0><tone mode><tone index><shift>;` then `VM;` to leave memory mode. Only MEM and EDGE chan_list rows are writable (else RPRT -11); the tone is its `common_ctcss_list` index (a tone outside the list goes out raw, as `%02u` does in Hamlib); the frequency is 8 digits when the radio's `IF;` reply is the 27-byte family, else 9. Divergence: this library keeps no memory-VFO state, so `VM;` is always sent (Hamlib skips it only when its cached VFO is memory) and the VFO Sub refusal is not modelled. Mock-tested only.
- Added native `set_channel` for the Kenwood HF radios whose Hamlib backend has its own (`MW0…`/`MW1…` pairs): TS-450S, TS-690S, TS-940S (`kenwood_set_channel`, kenwood.c:6681), TS-570D/S and TS-850S (`ts570_set_channel`, ts570.c:686; `ts850_set_channel`, ts850.c:507), TS-2000, TX-500 and PiHPSDR (`ts2000_set_channel`, ts2000.c:1485; tx500.c:611; pihpsdr.c:596). `H` now passes the whole body (transmit side, split, offset, step, DCS, scan group, skip flag, name, function names) to native writers. Hamlib quirks kept on purpose and documented in `KenwoodProtocol+ChannelWrite.swift`: the TS-570/850 frames are cut at the NUL that `mode_to_char` leaves for an unsupported or unsplit transmit mode; the TS-2000 transmit frame writes the DCS number plus 1 and ends `;\n;`. A tone on a radio with no CTCSS list (TS-450S/690S/940S, where Hamlib would read a NULL list) answers RPRT -1. Mock-tested only.
- Added native `set_channel` for the Kenwood handhelds: TH-F6A/F7E (`th_set_channel`, th.c:2221: the request follows the chan_list row, memory rows write the full record with `%8s`/`%10s` padding as Hamlib prints it, a simplex memory-0 or call channel with a transmit frequency gets the `MW 1,` frame, memory rows then `MNA`) and TM-D710(G)/TM-V71(A) (`tmd710_set_channel`, tmd710.c:2282: `ME` record then `MN`; tuning step, tone, DCS and mode must match exactly, else RPRT -1). TH-D72/D72A answer RPRT -1 (`thd72_set_channel` is a stub, thd72.c:1269); TH-D74 answers RPRT -4 (thd74.c:2157) and the TH-D75's own write is not ported, so it answers RPRT -4 too. `H` now maps `NativeChannelError` to RPRT -4/-2. Mock-tested only.
- Added native `set_channel` for the IC-746PRO (`ic746pro_set_channel`, ic746.c:1095): `1A 00 <ch> <44-byte record>` laid out as `get_channel` reads it, an ACK required, or `08 <ch>` then `0B` to erase when frequency and mode are both empty. Kept from Hamlib: a transmit mode of None is RPRT -1 even without a split (`rig2icom_mode`), tones default to 88.5 Hz and DCS to 023 so the radio accepts the record, and the duplex byte is the raw `rptr_shift` enum. `H` bodies now carry the data flag and the transmit width. PiHPSDR's write (same routine as the TS-2000) is covered by a test. Every Hamlib backend with its own `set_channel` is now ported except the TH-D75 and IC-7400. Mock-tested only.
- Added native `get_channel` for the TH-D74 and TH-D75 (`thd74_get_channel`, thd74.c:2388; memory channels through `ME %03d` and a strict codec, `THD7XMemoryRecord`, matching `thd7x_parse_me`/`thd7x_serialize_me`) and native `set_channel` for the TH-D75 (`thd74_set_channel`, thd74.c:2148: erase on frequency 0, a fresh record with Hamlib's defaults for an empty channel, strict mode, step, split and tone validation). `THD72Protocol` gained an `isTHD75` init parameter (default false) because only the D75 writes. VFO-target reads (`FO`) and the TH-D72/D72A reads are not ported and answer RPRT -11. Mock-tested only.
- Added native `get_channel` for the TH-D72 and TH-D72A (`thd72_get_channel`, thd72.c:1390): `ME %03d` parsed at Hamlib's fixed offsets (`thd72_parse_channel`, thd72.c:1275) and `MN %03d` for the name; `read_only = 0` is RPRT -4. The tone-number offsets follow Hamlib and disagree with this library's own `KenwoodFOLayout.thd72`; neither is hardware-verified. VFO-target `h` on the TH-D7x handhelds (Hamlib reads `FO`) is not ported and answers RPRT -11. Mock-tested only.
- Added native `get_channel` and `set_channel` for the IC-R75 (`icr75_get_channel`, icr75.c:331; `icr75_set_channel`, icr75.c:262): `1A 00` records of 23 bytes with the radio's own filter table, attenuator and preamp reported as 20 when set, and an unset width written as filter byte `FF` (unlike the IC-746PRO's Medium). `NativeChannel` now carries antenna and levels. The IC-7400 needs no port: no current Hamlib backend or reference-build model by that name exists (`rigctl -l` lists only the IC-746 and IC-746PRO), so its catalog entry has no Hamlib channel behaviour to match. Mock-tested only.
  (completion-plan Milestone 2, [bridge parity](Documentation/BRIDGE_PARITY_2026-12-02.md)).
  Default-mode getters print only their values, without the `RPRT 0` we used
  to append; setters still end with `RPRT 0`. The per-command `+` and
  separator prefixes work. **Migration:** code that parsed our replies and
  expected `RPRT 0` after a getter must stop waiting for it.
  `RigctldResponse.formatDefault()` follows the same rule.
- **`\chk_vfo` answers 0 by default**, as rigctld does without `-o`, so
  Hamlib clients no longer switch into VFO-argument mode. Use
  `RigControlServer(rigController:vfoMode: true)` for `rigctld -o`
  behaviour; clients can also send `\set_vfo_opt`.
- TS-950S/SDX no longer advertise CAT split: `ts950.c` registers no split
  hooks, so Hamlib reports `RIG_ENAVAIL`.
- `RigController.setPTT` records the commanded PTT state, as Hamlib's
  cached routing does. rigctld split routing uses it, and polling no longer
  re-emits a change the controller just made.
- Hamlib is tracked at upstream master rather than a pinned revision.
  Differential harnesses accept any build, record the `SHA=` reported by
  `rigctl --version`, and warn when the source checkout is ahead of the
  build. Dated evidence keeps its measured revision (`49d0aeb`, still
  upstream master on 2026-12-01). See the policy in `CLAUDE.md`.
- CI now runs every offline `Scripts/test_*.py` regression (split,
  antenna-catalog, Kenwood/Yaesu antenna fixtures and reference-revision
  checks), not just the coverage report tests.
- Kenwood FR/FT split-off now always returns receive and transmit to VFO A
  (`FR0` then `FT0`). Operators receiving on VFO B when disabling split end
  up on A. This deliberately differs from Hamlib, which can leave RX B / TX A.

### Added

- **Icom ID-51 is hardware-verified** (`verificationStatus: .hardware`): an ID-51A Plus passed frequency, mode, S-meter and PTT on 2026-12-10 through the DATA jack (OPC-2350LU, 9600 baud, address 86h). New `ID51Validator` in `Tools/SwiftRigControlTools/HardwareValidation/`. The ID-5100 stays definition-only: its CI-V is on the [SP2] (REMOTE) jack, not the DATA jack, and was not reachable on the bench.
- `IcomLANTransport.reconnectAttempts` (`IcomLANReconnectAttempt`: start time, duration, failure): the recent background reconnect attempts of a session with `autoReconnect` on, and `RigctldEmulator --icom-lan` prints each loss, recovery and attempt. Added on the 2026-12-09/10 IC-9700 bench, where it showed that after a long link loss the radio ignores every "are you there" from this host until its own session timeout expires (about 2-4 minutes from the loss), and then answers at once; a reconnect cannot be faster than that. **Known limit (safety):** the IC-9700 does not unkey when its network link drops (keyed over LAN, cable pulled: it kept transmitting until unkeyed by hand). The library's unkey-after-reconnect therefore reaches it only once the radio accepts a new session. Set the radio's transmit time-out timer when operating keyed over the LAN.
- `RadioDefinition.withSerialDefaults(_:)`: opens a radio's serial port with different stop bits, parity or flow control than its definition, the equivalent of Hamlib's `-C stop_bits=…` / `serial_parity` / `serial_handshake`. A later `withCivAddress(_:)` keeps the override. For USB-serial adapters that mishandle a radio's framing: on the 2026-12-09 bench a PL2303-style adapter garbled the K2's 8-N-2 (Hamlib `k2.c:133`) and was clean at 8-N-1, and Hamlib itself only worked with `-C stop_bits=1`. `RigctldEmulator` accepts `-C stop_bits=1|2` (rigctld syntax), and `K2HardwareTests` / `K2Validator` read `K2_STOP_BITS`. Hardware-checked on the K2 at 8-N-1. Serial connections only; the XPC helper still builds definitions from a model name and does not carry the override.
- `RigFunction.civTransceive` (Hamlib `TRANSCEIVE`, rigctld `U`/`u TRANSCEIVE`): switches the radio's CI-V transceive reporting on the IC-705, IC-7300, IC-7300MK2, IC-7610, IC-7760, IC-7850/7851, IC-905, IC-9700 and IC-R8600, through each model's `1A 05` menu item from Hamlib's `extcmds`. Frames match `rigctl` on all ten. Mock- and simulator-tested.
- IC-910H band scope (`RigFunction.scope`, rigctld `SCOPE`) on `1A 08`, as Hamlib's `ic910.c:137-170`; frames and read-back match `rigctl`.
- `RigControlServer(rigController:maxClients:vfoMode:listenAddress:)`: an optional numeric IPv4 or IPv6 address to listen on, like Hamlib `rigctld -T` (`tests/rigctld.c:628`, `:965`). `RigControlServer.loopbackAddress` (`127.0.0.1`) limits the server to apps on this Mac. The default, `nil`, keeps listening on every interface, so existing code behaves as before. Unlike `-T`, host names are refused rather than resolved; an address that is not numeric or not on this Mac makes `start(port:)` throw `cannotBind`. Tests bind loopback and IPv6 loopback, and show a loopback server refusing the Mac's own LAN address while the default server accepts it (review 2026-12-08, S2).

- **Icom LAN (network) control, in progress** ([design](Documentation/ICOM_LAN_DESIGN_2026-12-07.md)): new public `IcomLANTransport` (a `SerialTransport` that carries CI-V over the radio's built-in UDP server, so `IcomCIVProtocol` runs unchanged), `IcomLANConfiguration` (host, control port, network user name and password up to 16 bytes, radio selection) and `IcomLANError` (wrong password, login rejected, radio not advertised, CI-V address mismatch, unsupported sample rate, session lost). `RigController` gains `init(radio:transport:)`, so a transport that is not a serial port can be supplied; no `ConnectionType` case was added. CAT only (no audio or I/Q). The six models Hamlib has network backends for are accepted: IC-705, IC-7300MK2, IC-7610, IC-7760, IC-905, IC-9700. Slices 7a to 7e are in: the packet codec (vectors generated by compiling Hamlib's `network_proto.c`), the login, token, capabilities and connection-info handshake, keepalives, teardown that gives the token back, and loss handling as Hamlib does it: gaps in the radio's numbering are asked for again (every 100 ms, four tries), copies are dropped, a restarted or far-jumped sequence resynchronises, and the radio's own retransmit requests are answered. Each socket has a liveness timeout (`IcomLANConfiguration.livenessTimeout`, default 5 s, `nil` = never); a radio that ends the session fails calls with `IcomLANError.sessionLost`, while plain silence keeps timing out, as in Hamlib, and is readable from `IcomLANTransport.lossReason`. `IcomLANConfiguration.autoReconnect` (off by default) re-establishes a lost session in the background, retrying after 1, 2, 4, 8, 16 and then every 30 s. All six models share one scenario set (connect, frequency through `RigController`, wrong-model and CI-V-address refusals, a changed address); Hamlib's own status is Beta for the IC-705, IC-7610 and IC-9700 and untested for the IC-905, IC-7760 and IC-7300MK2 over the network. `HamlibDiffClient --icom-lan host[:port]` and `RigctldEmulator --icom-lan host[:port]` connect over the LAN (credentials from `ICOM_LAN_USER` / `ICOM_LAN_PASSWORD`), and `Scripts/hamlib-coverage.py` records Hamlib's network models 3095-3100 as twins of the serial rows. `Scripts/hamlib-icom-lan-diff.py` runs Hamlib's `rigctl -m 3096` and `HamlibDiffClient --icom-lan` against the same simulator and compares the datagrams: three scenarios match byte for byte apart from the client name and ephemeral ports, and it found one real difference, now fixed (the CI-V stream close carried the running send counter; Hamlib sends 0). See `Documentation/HAMLIB_ICOM_LAN_2026-12-07.md`. Fixes from the pre-v1.5.0 review: opening a socket to a host name that does not resolve (or with no network) now fails with `IcomLANError.handshakeTimeout(step: "socket")` at the timeout instead of hanging `connect()`, the reconnect loop and `disconnect()`; an answer to one retransmit request is capped at 256 distinct sequences (the replay window), where Hamlib answers every range in full, so a malformed or spoofed request cannot make the session send millions of packets; and after a reconnect, a radio the lost link may have left keyed (the last PTT command was a key, or an unkey sent after the radio was last heard) is sent an unkey first, and the reconnect waits up to one handshake timeout for the radio's ACK or NAK before draining stale frames (a reply slower than the drain's 50 ms quiet period was read as the answer to the application's next command). `close()` during `open()` now ends the handshake (it was a no-op, and each step kept retrying to its timeout) and `open()` throws `RigError.notConnected`; a status reply with CI-V port 0 is refused as `IcomLANError.invalidResponse`. A socket that the system refuses its local address (`EADDRINUSE`) is restarted until the socket timeout instead of waiting it out: Network.framework sometimes gives a new socket the local port the previous socket to the same radio had, and a reopen or reconnect straight after a close then failed after 3 s with `handshakeTimeout(step: "socket")` (about one LAN test run in 60). The local CI-V and audio ports are now always different: each was found with a probe socket closed at once, so the second could be given the port the first had just released (about one connect in 20,000), and the connect failed with `IcomLANError.invalidHost`. Credentials must be printable ASCII (`IcomLANError.credentialNotEncodable`), since other characters fail as a wrong password, and a configuration's description, debug description and `dump` redact the password. The credentials pass through the protocol's fixed substitution table, which offers no secrecy: use the radio's network server on a trusted LAN only. A live check on an IC-9700 is still open. **Mock-tested only** (a fake radio built from Hamlib's behaviour): not hardware-verified, status stays definition-only. Packet layout and handshake follow Hamlib's `rigs/icom/network_*.c` (OH3BHX, LGPL-3.0-or-later).

- **Hamlib-unit levels** ([level parity](Documentation/LEVEL_PARITY_2026-12-02.md)):
  `HamlibLevel` (VOXDELAY, BKINDL, ANTIVOX, PBT_IN/OUT, NOTCHF(_RAW), AGC_TIME,
  APF, SLOPE_LOW/HIGH, USB_AF, METER, IF, BAL, BAND_SELECT) with
  `RigController.setLevel(_:value:)`, `level(_:)` and
  `readableHamlibLevels` / `writableHamlibLevels`, gated by each model's Hamlib
  declarations. Implemented for Icom/Xiegu, Yaesu newcat and the Kenwood
  family; all frames Hamlib sends on 39 captured models match.
  `SupportsHamlibLevels` is the protocol trait.
- **SLOPE_LOW / SLOPE_HIGH** on the TS-2000, SDR-Console, TS-480SAT/HX and
  TS-590S/SG through Hamlib's per-model slope tables (Hz → `SL`/`SH`
  index for the current mode, TS-480 data-filter rows via `EX045`), and as
  raw indexes on the Flex 6000, PowerSDR and Thetis.
- **TONE / TSQL / LOCK functions** on the FT-817/818/857/897 (and TONE/TSQL
  on the FT-847 family), write-only as in Hamlib; on the TM-D710/V71
  (FO flags, `LK`), TH-D72/D74/D75 (FO flags; TH-D75 VOX), TH-F6A/F7E and
  Orion (LOCK) and FTX-1 (TONE/TSQL). rigctld `dump_state` now reports
  `has_get_func` separately and leaves write-only functions out of it.
- IC-910H VOXDELAY (`1A 03`) and read-only VOXDELAY/BKINDL/METER on PiHPSDR.
- rigctld: `_` / `\get_info`, `1` (`dump_caps`), `K` / `k`, `\get_vfo_info`,
  `\get_vfo_list`, `\client_version` and `\set_vfo_opt`; `A` / `a` answer
  `RPRT -18` as Hamlib does. 50 more Hamlib command names are recognised and
  answered `RPRT -11` instead of an unknown-command error.
- `RigController.currentVFO()`: reads Kenwood `IF`/`CB`, Yaesu `VS` or TM-D710
  `BC`, else the last selected VFO. `RigctldCommandHandler.handle(_:)` for a
  parsed `RigctldRequest`, which carries the VFO token and prefix.
- `IcomCIVProtocol.setSplitMode(_:)` / `getSplitMode()` (icom_set_split_mode):
  `26 01` on Hamlib's targetable models, `XCHG` swap, or select-and-restore.
- `Scripts/hamlib-bridge-diff.py`: compares our server's reply framing with
  Hamlib rigctld command by command.
- Upstream Hamlib catch-up (completion-plan Milestone 1, `3fd5b99`..`49d0aeb`).
  New API on concrete actors:
  - `ElecraftProtocol.setSplitFrequencyMode(_:mode:)`: the K3/K3S/K4
    verified split preparation (VFO B frequency, then mode, then split).
  - `ElecraftProtocol.performVFOOperation(_:vfo:)`: K3/K3S step VFO B with
    `UPB`/`DNB`; plain `UP`/`DN` always move VFO A (`7d35955`).
  - `YaesuCATProtocol.setIFFilter(_:vfo:)` / `getIFFilter(vfo:)`: FTX-1 Sub
    width with `SH1` (`dcd9013`), plus the receiver digit on FTDX-101/FT-891
    and targetable `qualifierOnly` radios. Others reject Sub before I/O.
- Catalog antenna completion: explicit FTDX-5000/9000/101D/101MP receiver
  paths, provisional RX-input state control on FT-2000/FTDX-5000/9000
  (postcondition-checked; disable semantics and FT-2000 applicability are not
  manufacturer-established and await hardware), read-only
  FT-817/818 EEPROM antenna maps, missing Icom and TH-F6A/F7E paths,
  TX-500/PiHPSDR short AN and Orion/Orion II receiver routing.
- `AntennaRouting`, `SupportsAntennaRouting` and controller receiver-targeted
  antenna APIs. Unknown routes remain nil; no receiver/menu identity is guessed.
- Antenna commands retain rigctld VFO targets and reject unimplemented aliases.
  **Migration:** exhaustive switches over RigctldCommand must handle its two
  new targeted antenna cases; existing unqualified cases remain available.
- Fresh 137-entry antenna declaration audit and 20-case receiver differential.
  Hardware validation and firmware-specific FTDX-101 ANT3 TX identity remain pending.

- FT-2000 two-antenna control and RX-input-aware rigctld readback. The RX
  flag maps to ANT5 independently of TX1/2. (A provisional RX-input setter
  was added later in this cycle; see the catalog antenna completion entry.) Six measured cases retain two intentional Hamlib RX differences.

- FTDX-3000 three-antenna control and conditional menu-032 TX/RX bridge
  routing. Strict replies and transaction ownership are mock-tested;
  documented Hamlib differences remain visible in differential evidence.

- FT-950 and FTDX-1200 antenna selection/readback, strict AN0n0 reply
  validation and rigctld ANTn metadata. Setters preserve routing menus.
  Eight differential cases agree with Hamlib 49d0aeb; hardware checks remain pending.

- TS-2000, TS-870S, TS-570D and TS-570S two-antenna capability and short AN
  selection/readback, verified against Hamlib backend masks and command paths.
  TS-2000's fixed-band AN0 reply maps to logical antenna 1 only on that model.

- Six-model split differential harness with explicit startup/state
  replies, cache controls, raw frame evidence and offline false-match checks.

- `KenwoodSplitProfile` and an optional protocol initializer argument for
  independently verified split command/status paths. Existing mapped and
  unmapped adapter defaults remain available without inheriting routing
  merely from a shared meter profile.

- `AGCSpeed.superfast` and IC-R75 CI-V/rigctld read/write mapping, distinct
  from ordinary FAST. **Migration:** exhaustive switches over `AGCSpeed`
  need the new case; existing Codable raw values are unchanged. Generic
  timing estimates return 0 (unspecified) for the new model-dependent speed.
- X6200 AGC OFF/FAST/SLOW/AUTO from Radioddity's firmware V1.0.6 CI-V guide.
  X6100 enables only unambiguous OFF/FAST: the v1.1.8 guide conflicts on
  codes 2/3, which remain unavailable pending a firmware-specific trace.
- Manufacturer-backed AGC reads/writes for IC-703/IC-706MKIIG (FAST/SLOW),
  IC-R75 (OFF/FAST/SLOW) and IC-R9500 (OFF/FAST/MID/SLOW), with factory,
  malformed-response, unsupported-speed and rigctld translation tests.
  Unmapped speeds reject before I/O; superfast requests are never silently
  converted to ordinary FAST.
- IC-905 and IC-9100 AGC speed control/readback using manufacturer-documented
  FAST/MID/SLOW byte mappings, with rigctld enum translation tests. Strict
  CI-V function reply widths reject trailing data. IC-7200 tone and IC-F8101
  tuning-step exclusions now have manufacturer evidence and no-I/O regressions.
- Common receiver-setting API and rigctld commands for tuning steps, repeater
  direction/offset, and CTCSS/DCS values. Per-model direction manifests cover
  Icom/Xiegu, Kenwood HF/handheld/mobile, Yaesu text/binary and Ten-Tec tuning
  paths. Packed record writes retain unrelated fields and transaction ownership;
  units, tone/code lists and receiver targeting are validated before writes.
  Pegasus's software increment is explicitly local. See the
  [implementation report](Documentation/RECEIVER_SETTINGS_PARITY_2026-11-30.md)
  for exact model availability, remaining exceptions and hardware limits.
- DCD/carrier-status trait, uncached controller API and rigctld `get_dcd`
  command with model/link availability for 87 catalog entries. CI-V, BY,
  binary RX status and FTX-1 RI layouts are independently validated. Unsupported
  models fail without I/O; handheld busy parsing checks the exact band and 0/1
  flag with bounded unsolicited-line handling. Default and extended bridge
  response framing follow Hamlib, including netrigctl's optional VFOA token.
- Receiver-setting differential harness and complete catalog inventory
  of the new read/write declarations. Existing audit commands now probe these
  setting directions. Hardware verification remains pending.

- Refreshed catalog and declared-operation audit against freshly built Hamlib
  `49d0aeb`: all 137 catalog entries mapped, 129 serial entries measured,
  eight native SmartSDR TCP slices explicitly unprobed. The direction-aware
  matrix records 10,637 operation-directions excluding scope, distinguishing
  accepted wire I/O, failed attempts, local successes, unsupported failures
  and bridge gaps. Original ID-52 proxy and Orion II label exceptions remain
  visible. Six offline reporting regressions now run in CI; these measurements
  do not establish wire correctness or hardware parity.

- Native SmartSDR, QMX, uSDX and both Ten-Tec engines now serialize complete
  public operations and connection lifecycle calls. SmartSDR retains ownership
  of sequenced replies across its PTT command sequence; QMX raw meters and
  the power-scale probe share a gate with delegated Kenwood commands. Legacy
  Ten-Tec frequency writes wait for mode-cache updates to commit. Eighteen
  concurrency tests cover 35 scenarios, including reply/status ordering,
  failures, cancellation and lifecycle operations. Full suite: 1,429 tests
  in 106 suites passing; hardware suites skipped without configured ports.
  All 16 current physical protocol actors now have transaction boundaries;
  per-model wire correctness and hardware parity remain separate audits.

- Yaesu portable, FT-100, FT-847 and FT-1000MP/FT-920 adapters now serialize
  complete CAT operations and connection lifecycle calls. Protection covers
  partial status reads, portable ACKs, satellite routing state, FT-920
  mode/filter writes and paired clarifier writes. FT-847 status queries now
  discard stale bytes left by failed reads before sending the next query.
  Eight concurrency tests cover 30 scenarios. Full suite: 1,411 tests in
  103 suites passing; hardware suites skipped without configured serial ports.

- Kenwood TH-D72/TH-D74-family, TH-F6A/TH-F7E and TM-D710/TM-V71
  protocol actors now serialize complete CAT operations and connection
  lifecycle calls. Packed-record edits retain frequency, mode and unrelated
  settings across competing calls; PTT/split band selection and busy-status
  reply draining retain ownership. Nine concurrency tests cover 28 scenarios,
  including malformed/wrong-band replies, read errors, queued cancellation,
  reconnect and disconnect. Full suite: 1,403 tests in 102 suites passing;
  hardware suites skipped without configured serial ports.

- KenwoodProtocol and ElecraftProtocol now serialize all public command
  operations and connection lifecycle calls across serial awaits. Compound
  operations retain ownership through receive-VFO restoration, DATA submode
  writes, antenna band selection, meter reply draining and K4 split setup.
  Added 11 concurrency tests, including parameterized error, cancellation
  and lifecycle cases. Full suite: 1,394 tests in 101 suites passing;
  hardware suites skipped without configured serial ports. Separate
  handheld/mobile and other protocol adapters remain pending.

- Icom/Xiegu CI-V command calls now serialize complete transactions across
  serial awaits, including VFO selection, mode/DATA flag sequences, nested
  filter controls, model-specific helpers and antenna option bridge calls.
  Queued cancelled commands do not write; errors release the gate, and
  reconnect/disconnect wait for pending replies. Twelve concurrency tests
  added; full suite reports 1,383 tests in 100 suites passing, with hardware
  suites skipped without configured serial ports.

- Yaesu newcat command entry points and lifecycle operations share an async
  CAT transaction gate, including the FTX-1 dynamic-power bridge paths.
  Ordinary reads and writes wait for compound operations and VFO restoration.
  Regression tests cover concurrent commands, queued cancellation, malformed
  replies, receive-VFO restoration and disconnect. Full Swift test run reports
  1,371 tests in 99 suites passing; hardware suites remain skipped without
  configured serial ports. Other protocol families remain pending.

- Catalog-wide parity execution plan covering existing models and new
  CAT-capable releases. The Hamlib watch now detects new source files across
  all vendor directories and model registrations inside existing files;
  offline detection fixtures run before the weekly upstream scan.

- Icom AGC regression coverage now locks the eight models without a
  cross-checked Hamlib `agc_levels` table to unsupported, no-write behavior
  until their CI-V manuals provide verified wire mappings.

- Yaesu rigctld split-VFO readback now reports the model's actual transmit
  VFO from `FT` or `ST`, including the selected receive VFO where Hamlib's
  `VS` command is supported. Mock-tested across FT-991A and FT-710 paths.

- Elecraft K3/K3S and K4 transmit-antenna selection and readback using
  their `AN` command. The K4's second and third antennas require the
  optional KAT4; hardware confirmation remains pending.

- IC-7610 antenna selection, readback and rigctld RX antenna option use
  the CI-V `12` format. The current RX option is preserved when no option
  is requested. Mock-tested; hardware confirmation remains pending.

- TS-480SAT/HX antenna selection and readback using their short `AN` command;
  hardware confirmation remains pending.

- TS-590S/SG, TS-890S and TS-990S antenna selection and readback via
  `AN`, preserving receive antenna, drive and external-receiver settings
  as applicable. TS-990S selection targets the operating main/sub band.
  Hardware verification remains pending.

- Elecraft monitor gain through SupportsMonitorGain, RigController and
  rigctld MONITOR_GAIN for K3/K3S/KX2/KX3/K4. Public 0–100 maps to
  ML 0–60 for the current operating mode. K4 uses the K3-compatible
  form documented in [Elecraft's reference](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Invalid readbacks are rejected; K2 remains unsupported.
  Build passed; 1,685 tests passed, 57 skipped. Hardware checks pending.

- Elecraft speech-compressor level through SupportsCompressorLevel,
  RigController and rigctld COMP. Public levels 0–100 map to CP 0–40
  for K3/K3S/KX2/KX3 (Hamlib), or 0–30 for K4 per
  [Elecraft's reference](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Strict readback validation; K2 rejects the operation without commands.
  Build passed; 1,672 tests passed, 57 skipped. Hardware checks pending.

- Elecraft microphone gain through SupportsMicGain, RigController and
  rigctld MICGAIN. The public 0–100 scale maps to MG 0–60 on K3/K3S
  and 0–80 on KX2/KX3/K4, with strict readback validation. K2 returns
  unsupported without sending commands. Hamlib supplies the K3/KX
  scales; K4 follows [Elecraft's D5 reference](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Build passed; 1,658 tests passed, 57 skipped. Hardware checks pending.

- K3/K3S high-resolution S-meter readings: query MCU firmware with RVM
  on the first signal read, then use SMH for 4.37+ and Hamlib's
  K3_SMH_CAL table. Cache the selection until reconnect. Older firmware
  or an explicit RVM rejection uses standard SM; malformed replies and
  transport errors remain errors. K4/KX keep standard SM pending
  validation of their separate firmware versions.
  Xcode build passed; 1,594 tests passed, 57 skipped. Hardware checks pending.

- PowerSDR/Thetis RF power and SWR meter implementations through the
  library and rigctld. ZZRM5 reports watts and watts / 100; ZZTX checks
  return zero power in receive, including when TX ends during a read.
  ZZRM8 retains the last SWR in receive or on a meter timeout (initially
  zero). Malformed replies and other transport errors are surfaced.
  Mock-tested: 1,545 passed, 57 skipped; hardware verification pending.

- KX2/KX3 RF power and SWR meters through the library and rigctld.
  Normalized power uses TQ/BG; watts use PO with OM amplifier detection
  (whole watts with KXPA100, tenths otherwise). The combined library
  reading queries both sources; RX skips BG but still reads PO.
  ALC remains unavailable, matching Hamlib. Mock-tested only.

- TS-890S calibrated RF power, SWR, ALC, compression, voltage and current
  meters, and TS-990S SWR with its model-specific table and one-decimal
  rounding. RM reads enable the requested meter, as Hamlib does, and use
  an ID boundary to consume other enabled meter replies.
- TS-890S power preserves Hamlib's watts-only level availability:
  rigctld RFPOWER_METER_WATTS returns calibrated watts, while RFPOWER_METER
  returns unavailable. The library still provides watts / 100 as a display
  value, marked by `supportsNormalizedRFPower == false`.
- TS-480HX/SAT and TS-2000 SWR, ALC, compression and normalized power
  meters through the library and rigctld. TS-480 consumes the RM triple;
  TS-2000 reads only the selected meter and follows Hamlib's zero fallback
  for unselected meters. Main-receiver power checks TX status before SM0.
- Normalized-only power readings expose no watts calibration
  (`MeterReading.watts == nil`); rigctld returns unavailable for
  `RFPOWER_METER_WATTS` on TS-480/2000 instead of applying an unrelated
  calibration. Existing calibrated meters retain their behavior.
- K3/K3S RF power, SWR and ALC meters through the library and rigctld.
  Power/ALC follow the front-panel meter selection, return zero in RX,
  and reject unavailable readings without changing that selection. Power
  honors the standard and extended PC range formats; SWR uses SW.
  Mock-tested only.
- K4 RF power, SWR and ALC meters through the library and rigctld. Power
  uses one `PO;` query with tenths-of-a-watt scaling (Hamlib `b7a9bfab7`).
- TS-590S/SG RF power, SWR, compression and ALC meters. All three `RM;`
  replies are consumed; power checks TX status before reading `SM0;`.
  Normalized power and calibrated watts retain their distinct Hamlib
  scales. These additions are mock-tested, not hardware-verified.

### Fixed

- **Concurrent commands could read each other's replies** (all protocols through v1.4.1). A protocol actor suspends while it waits for the radio, so a second call on the same controller could write between another call's command and its reply, and each took the other's answer. On the IC-7600 this failed about one MacWinlink gateway-browser tune in four ("Radio rejected VFO selection" or an invalid response) when a tune overlapped the app's 2 s frequency/mode/PTT poll; sequential tests and validators could not show it. Each operation, including the IC-7600's select-Main-then-set-frequency pair, now holds the radio until its last reply (`CATTransactionGate`; the per-family entries under Added list the coverage), and an Icom reply that does not answer the command sent is skipped rather than returned, as Hamlib does (`frame.c:438-454`). Mock-tested (`IcomTransactionTests`); on the IC-7600, 180 tunes under a 20 ms frequency/mode/PTT poll had no failure (`IC7600HardwareTests/frequencyUnderPolling`, bench step 2.6, 2026-12-10).

- **A cancelled command broke the next one or two** (all serial protocols through v1.4.1, and the v1.5.0 candidate). A task cancelled while its command waited for the reply stopped reading; the reply stayed on the port and the next command took it as its own. On the IC-7600, 30 of 30 commands after a cancelled read or tune failed with `invalidResponse` or "Radio rejected VFO selection" (bench 2026-12-10). MacWinlink's gateway browser cancels a tune already under way when the operator clicks again, so this was a second cause of its failed tunes. A transaction now runs to completion once it starts, as Hamlib's do: the serial read pacing and the protocols' inter-command delays no longer stop on cancellation inside a transaction (`CATTransactionGate.pause`). A cancelled command still waiting for the radio sends nothing, as before; a key cancelled after its write now finishes and reports success instead of `CancellationError` (the cache already treated it as keyed). CW sending and the Yaesu power-on poll still stop on cancellation, between complete exchanges. Mock-tested (`TransactionCancellationTests`, Icom and Kenwood); on hardware, 0 of 30 failures on the IC-7600, IC-7100 and IC-9700 (`commandAfterACancelledCommand`, bench step 2.7).

- Kenwood TH-D72 / TH family / TM family: `setPTT` sent `TX`/`RX` without reading the radio's acknowledgement (the TH-D72 answers `TX 0` / `RX`; Hamlib reads it in th.c:1809 and tmd710.c:2385-2391), and these protocols do not flush input before a command, so every PTT cycle left a reply for the next command to take as its own. The TH-D72 unkey also sent `BC 0` while transmitting, which the radio refuses (`N`). Found on the TH-D72 bench run 2026-12-10: after an unkey, `BY 0` read the stale `N` and failed. The ack is now read (skipping APRS/NMEA lines), and the TH-D72 unkey sends `RX` alone. TH-D72 checked on hardware; TH/TM family mock-tested only.
- **Icom: the memory-channel API did not work on any radio** (found on hardware 2026-12-10; the `1A 00` layout never matched a real radio). `setMemoryChannel`, `getMemoryChannel` and `clearMemoryChannel`, and with them `storeCurrentToMemory` and `recallMemoryChannel`, wrote and read `1A 00` in a layout this library made up (channel, frequency, mode, filter, data, a 3-byte duplex, a 2-byte tone, a 10-byte name) and cleared with `0B <channel>`. The IC-7600 refused the write of channel 99 (`RigError.commandFailed`), the IC-9700 NAKed `1A 00 00 01` and the IC-7100 did not answer it. Now:
  - **IC-7600:** write and read use `1A 00` in the 27-byte layout of the IC-7600 Instruction Manual, "Memory content setting" (p. 159): channel, select-memory setting, frequency, mode, filter, DATA and tone type, repeater tone, tone squelch, 10-character name. Decoded against the bench read of channel 1 (53.090 MHz FM, "VE3ORF Rx"); a blank channel (`1A 00 <ch> FF`) throws `commandFailed`. Split, DCS, duplex offset, scan skip, lockout and power are not in the record and are refused with `unsupportedOperation`; names over 10 characters or outside printable ASCII with `invalidParameter`.
  - **Every other Icom** follows Hamlib's channel emulation (`rig_set_channel` / `rig_get_channel`, `src/mem.c:690-930`, upstream `8e7062d`; Hamlib has no `set_channel` / `get_channel` for the IC-7100, IC-7600 or IC-9700). Write: `08 <ch>`, `07` (VFO mode), save the displayed VFO's frequency and mode, set the channel's, `09` (VFO to memory), put them back. Only frequency and mode (with DATA) are stored; a channel that sets a name, tones, offset, split, filter or other field is refused with `unsupportedOperation` before anything is sent. Read: `08 <ch>`, `08` (memory mode), read frequency and mode (`03 FF` is a blank channel, `icom.c:1809-1813`), `07`. Radios without Hamlib FROM_VFO, or without CI-V memories (IC-R6, IC-RX7), throw `unsupportedOperation`. The IC-9700 uses `25 00` / `26 00` for the selected band, as its VFO A path does.
  - **Clear (all Icoms with Hamlib MCL):** `08 <ch>`, `08`, `0B`, `07`, the IC-7600 manual's front-panel procedure (p. 103); it returns to VFO mode even when the clear is refused.
  - Behaviour to know: Icom radios cannot report VFO/memory mode or the selected channel, so every write (except on the IC-7600), read (except on the IC-7600) and clear leaves the radio in VFO mode with the channel selected. When a write had to change the VFO's mode, the mode is put back with the filter `setMode` uses. Channel numbers go out as two-byte BCD (`08 0099`), as the IC-7600 command table gives them.
  - The mock tests that encoded the invented layout were replaced with wire tests on the real frames (IC-7600 bench record as a decode fixture; IC-7100 and IC-9700 against echoing model radios). Mock-tested only; re-check with `memoryWriteReadClear` on the IC-7600, IC-7100 and IC-9700.
- IC-9700: `frequency(vfo: .a)` and rigctld `f` could report the Sub band instead of the selected one, and `setFrequency(_, vfo: .a)` / rigctld `F` could retune it (found on hardware 2026-12-09, USB CI-V and LAN). With UHF 444.100 MHz selected and the Sub band on 145.030 MHz, the bridge answered `f` with 145030000 where Hamlib 4.7.2 (`rigctl -m 3081 f`) answered 444100000: the library sent `07 00` + `03`, which act on the CI-V operating band, and the radio answered `03` with the Sub band; `25 00` answered with the selected band. VFO A / B reads and writes on the IC-9700 now use `25 00` / `25 01` (selected / unselected VFO, `0x01` and `0x00` swapped once `selectVFO(.b)` has made B current), as Hamlib does (`icom_get_freq` / `icom_set_freq`, `icom_get_vfo_number_x25x26`, `icom.c:1490-1535`, `1725-1752`, `10457-10516`; `x25x26_always`, `ic9700.c:205`; upstream `8e7062d`). `.main` and `.sub` keep `07 D0` / `07 D1` + `03` / `05`, which the bench readings matched; after an explicit `selectVFO(.sub)`, `.a` / `.b` keep the old path (the Sub band's VFOs). A NAKed `25` read (satellite mode) falls back to the old path for that call, where Hamlib returns the error; a NAKed `25` write is reported, as in Hamlib. `get_powerstat` on the IC-9700 now probes with `25 00`, as Hamlib's `rig_get_freq(VFO_A)` does. Other Icoms are unchanged. Mock-tested only (echoing-radio model of the bench state); re-check on the radio.
- IC-9700: `setMode(_, vfo: .a)` / rigctld `M` could change the Sub band's mode, and `mode(vfo: .a)` / rigctld `m` could read it (found on hardware 2026-12-09, LAN). With UHF 444.100 MHz selected and the Sub band on VHF 145.030 MHz, both D-STAR, `M FM 0` answered RPRT 0 but `\get_vfo_info Sub` became FM while Main stayed D-STAR, and `m` then read `FM`: the library sent `07 00` + `06` / `04`, which act on the CI-V operating band, as `03` / `05` do. VFO A / B mode on the IC-9700 now goes through `26 nn` with the same selected / unselected VFO byte as the frequency fix above, as Hamlib does (`icom_get_mode_x26` / `icom_set_mode_x26`, `icom.c:2251-2416`; `icom_set_mode` / `icom_get_mode`, `icom.c:2440-2615`, `2863-2923`; upstream `8e7062d`): a read is `26 00` → `26 00 mode data filter`, with the DATA flag taken from that frame (no `1A 06`); a write reads first, then sends `26 00 mode data filter` with no `06`, keeping the filter the radio reported (Hamlib: the IC-7300 and IC-9700 default to FIL2 on a mode change otherwise, `icom.c:2313-2316`) except for FM, FM-N, DATA-FM, WFM and AM-N, which take the mode's filter (FIL1, FIL2 for the narrow modes). `.main` / `.sub` keep `07 D0` / `07 D1` + `04` / `06` / `1A 06`. A NAKed `26` read (satellite mode) falls back to `07` + `04` for that call, where Hamlib returns the error; a NAKed write is reported, where Hamlib sends `1A 06` to whichever band the CI-V pointer is on. The IC-7300 / MK2 `0x26` path is unchanged, and so are other Icoms. Mock-tested only (echoing-radio model of the bench state); re-check on the radio.
- Elecraft K2: TUNE (`performVFOOperation(.tune)`, rigctld `G TUNE`) sent `SWH20;`, copied from Hamlib `k2.c:816`, which the K2 ignores: `SWT`/`SWH` are K3/KX commands. The K2 has one switch command, `SWnn;`, and HOLD TUNE is `SW20;` (KIO2 Pgmrs Ref rev E, Table 3). Checked on the K2 2026-12-09: `SW20;` keys a tune carrier and the KAT2 tunes an antenna. Hamlib still sends `SWH20`.
- Elecraft K2: `power()` read the K2's `PCnnnx;` reply as K3 K22 tenths of a watt, so 5 W (`PC0050;`) read as 1 W and 3 W as 0 W (found on the K2 bench run, 2026-12-09; broken since v1.4.0). On the K2 the fourth digit is the power range (0 = 0-15 W, 1 = KPA100), and `nnn` is watts, as Hamlib reads it (`rigctl -m 2021 l RFPOWER` gave 7/15 for `PC0070;`). The K22 reading now applies to the K3 family only.
- Serial: a `RigController` (or `IOKitSerialPort`) dropped without `disconnect()` / `close()` never closed its serial descriptor, so its exclusive (`TIOCEXCL`) claim lasted for the life of the process and every later open of the same port failed with "the port is in use by another application". Found on hardware 2026-12-09: the K2 hardware suite, which builds a new controller per test, passed its first test and failed every later one. Apps that recreate a controller (reconnect UI, switching radios) hit the same thing. Affected v1.2.18 onward (the release that added `TIOCEXCL`; before it the descriptor still leaked, but a second open succeeded). `IOKitSerialPort` now closes the descriptor in `deinit` if it is still open (restoring the saved terminal settings, as `close()` does; nothing is written to the radio), and `RigController`'s `deinit` cancels its polling and health-monitor tasks and finishes its `events` streams, which until now never ended for a dropped controller. Running polling or a running health monitor also kept a dropped controller alive (their tasks held it strongly); they now hold it weakly. `disconnect()` is still the way to finish, and its DocC now says so. Pty-tested; re-run the K2 suite on hardware to confirm.
- Icom / rigctld: `m` (and `get_vfo_info`) reported a fixed per-mode passband (USB / DATA-USB 2400, CW / RTTY 500, AM 6000) whatever filter the radio had selected, so an IC-7600 on a 3.0 kHz DATA-USB filter read `PKTUSB 2400` through the bridge and `PKTUSB 3000` through Hamlib 4.7.2 (found on the IC-7600, 2026-12-09). The bridge now reads the selected filter's width with `0x1A 0x03` (`0x1A 0x02` on the IC-7200) for the current VFO, as Hamlib `icom_get_dsp_flt` does (`icom.c:1946-2051`, upstream `8e7062d`): SSB, CW, RTTY and DATA-USB/LSB through Hamlib's 50-3600 Hz table, AM as `(index + 1) * 200`. Other modes, other VFOs, radios Hamlib never asks (IC-706 family, IC-756 / PRO II / PRO III, IC-910H, IC-R30, Xiegu G90) and radios that refuse the command (asked once per connection) keep the nominal width. New public `IcomCIVProtocol.getPassband(for:)`. Mock-tested only.
- Icom: AM and FM on filter FIL2 read back as AM-N and FM-N on every Icom, so an IC-7100 set to AM and left on FIL2 reported AM-N (found on the IC-7100 bench run, 2026-12-09), and rigctld `m` printed `AMN` / `FMN`. On transceivers FIL1-3 is an IF passband, not a mode: AM and FM now read back as AM and FM whatever the filter, and rigctld prints `AM` / `FM`, as Hamlib does (`frame.c:955-985`, upstream `8e7062d`). Filter `0x02` still reads as AM-N / FM-N on the IC-R30 and ID-5100, as in Hamlib (`frame.c:955-985`, `id5100.c:198-240`), and on the ID-52 PLUS, whose CI-V guide names `02 02` AM-N and `05 02` FM-N (Hamlib reports FM with a narrow passband there; deliberate divergence). Present since v1.3.0 (ID-52 PLUS support). Mock-tested only.
- IC-7100: `getPOMeterLevelIC7100()` no longer crashes. It read the two BCD bytes least significant first in `UInt8` arithmetic, so any reading from `0003` up overflowed and trapped (a transmit reading of 50%, `01 43`, would crash the host app). It now reads them most significant first, as every Icom meter is sent (Hamlib `from_bcd_be`), so `02 13` is 213. Present since before v1.4.1.
- IC-7100: `getSquelchStatusIC7100()` and `getVariousSQLStatusIC7100()` refused every real reply: they required two data bytes after `15 01` / `15 05`, and the radio sends one (Hamlib `icom_get_dcd`, `icom.c:5594-5608`, accepts exactly one).
- IC-7600: the doc comments for `setBalanceIC7600`, `setDriveGainIC7600` and `setBrightLevelIC7600` named sub-commands `14 11`, `14 13` and `14 18`; the methods send `14 10`, `14 14` and `14 19`, which match Hamlib `S_LVL_BALANCE`, `S_LVL_DRIVE` and `S_LVL_BRIGHT`. Comments only.
- New mock wire tests cover 118 IC-9700, IC-7600 and IC-7100 model-specific methods, which only the hardware suites reached before; they found the two IC-7100 faults above. Project review 2026-12-08 T1. Mock-tested only.
- A `setPTT(true)` that throws now leaves the cached PTT state as keyed, because the key may have reached the radio first (for example, a task cancelled while the reply or settle delay was awaited). Before, the cache stayed unkeyed, so the keyed-state guards (rigctld `h`/`H`, FT-817 family `I`, K3 split routing) let commands through while the radio transmitted. Call `setPTT(false)` after a failed key; PTT polling also corrects the cache. Project review 2026-12-08 S1. Mock-tested only.
- Docs: `NETWORK_CONTROL.md` now warns that the rigctld server listens on every interface with no authentication; the README install snippets name v1.4.1 instead of 1.0.0, and its test counts are current.
- Docs: the README, `XPC_HELPER_GUIDE.md` and the `XPCClient` / `XPCServer` DocC now mark `RigControlXPC` and `RigControlHelper` experimental and unsupported, and list the known gaps: the helper accepts any local client with no code-signing check, installs with the deprecated `SMJobBless`, and does not unkey the radio when a client disconnects while transmitting. The README had listed it as "Mac App Store Compatible". No code change; whether to fix or drop the helper is still open (review 2026-12-08, S5).
- Icom: `setMemoryChannel`, `getMemoryChannel` and `clearMemoryChannel` refuse a channel number outside 0...9999 with `RigError.invalidParameter`, before anything is sent. The number was reduced modulo 10 000, so writing or clearing channel 10050 reached channel 50, and a negative number trapped in the BCD encoder. The native channel paths already refused this range.
- New mock tests cover the shared Icom `14` levels (AF, RF gain, squelch, NR, CW pitch, RF power, mic gain: big-endian BCD writes and reads, rejected writes, short replies), Icom `setPower`/`getPower` (percent of 255, clamped; a reply for another level is refused), the Icom memory channel header, clear and range guard, and Elecraft K3-family `PC` clamping, `PS;` reads and memory guards. Project review 2026-12-08 T2/T3. Mock-tested only.
- FTX-1: rigctld `power2mW` / `mW2power` now scale by the attached head, as Hamlib `ftx1_power2mW` / `ftx1_mW2power` do since upstream `7f22515` (`ftx1_audio.c:1020-1046`): 10 W full scale on the field head, 100 W on the SPA-1 or when `PC;` can't be read. They used 100 W on every head, so `power2mW 0.5` reported 50 W where a field head sets 5 W. The result now rounds to the nearest milliwatt rather than truncating to whole watts. A field head on battery (Hamlib: 6 W) is treated as 12 V, as for `RFPOWER`. Hamlib digest #82. Mock-tested only.
- rigctld `\get_vfo_list` now frames its reply as Hamlib does since upstream `67fb464` (`rigctl_parse.c:3388`): each VFO name followed by a space, then the separator and a newline. Plain mode prints `VFOA VFOB \n\n` (a blank line after the list), `+` mode `VFOs: VFOA VFOB \n\nRPRT 0\n`, and `;` mode `VFOs: VFOA VFOB ;\nRPRT 0\n`, byte for byte as `rigctld` at `75706af`. Clients that read one line per command will see the blank line, as they do with Hamlib.
- rigctld `I` on the FT-817, FT-818, FT-857, FT-857D, FT-897 and FT-897D no longer toggles VFOs while the radio is keyed (re-check N1, 2026-12-07). As in Hamlib (`rig.c:4933-4943`, `8fbfedd`), a keyed `I` whose frequency VFO B was set to within the last second answers `RPRT 0` without I/O; any other keyed `I` answers `RPRT -9`, where Hamlib toggles to VFO B and back mid-transmission. The frequency written by `I` is now cached for VFO B, as Hamlib's `rig_set_cache_freq` does. Mock-tested only.
- IC-7800: DATA-USB / DATA-LSB (rigctld `PKTUSB` / `PKTLSB`) are written with the PSK / PSK-R mode byte (`06 12` / `06 13`) plus the DATA flag, as Hamlib does (`frame.c:813-831`; `rigctl M PKTUSB 0` sends `26 01 12 01 01`). Reading PSK and writing the result back now leaves the radio in PSK; before, the write moved it to USB with the DATA flag (re-check N2, 2026-12-07). Mock-tested only.
- **rigctld `h`/`H` no longer emulate a channel access while the transmitter is keyed, and `H` no longer stores a channel whose frequency write failed.** Emulating `h` (read) selects the memory and, off Icom, copies it into the operating VFO, and `H` retunes the radio; while keyed (the last PTT state commanded through `RigController.setPTT`, seen by PTT polling or reported by an Icom transceive frame) both now answer RPRT -9 without touching the radio. Read-only `h` and `h currVFO` still answer. When `H`'s frequency write fails, the rest of the restore and the `VFO_TO_MEM` store are skipped and that failure is answered; the memory and VFO are still put back. Hamlib checks neither and answers RPRT 0 (`mem.c:525`); this is a deliberate difference (pre-v1.5.0 review I4, owner decision). Keying from the front panel or a PTT line is seen only with PTT polling on. Mock-tested.
- **A cancelled task could not unkey the radio, and an unkey waited behind every queued command.** The CAT transaction gate added after v1.4.1 checked for cancellation before writing and served callers first in, first out. `RigController.setPTT(false)` from a cancelled task (an abort path, a SwiftUI `.task` going away) sent nothing, and with five unanswered reads queued the unkey reached the port about 5 s late; v1.2.17 wrote it at once. Unkeying now runs to completion whatever the caller's cancellation, goes ahead of queued commands (waiting only for the one in progress), and rigctld `T 0` skips the rigctld command queue and no longer answers an error when its task is cancelled. An Icom command resending after CI-V collisions stops when an unkey is waiting, instead of holding it for up to 10 s (a divergence from Hamlib's 20 resends, `frame.c:350`). Keying still honours cancellation. Calls made directly on a protocol through `rawProtocol` are not covered: use `RigController.setPTT`. Found by the pre-v1.5.0 review. Mock-tested.
- **A stray CI-V reply threw every later Icom read off by one frame.** The receive loop returned the first frame that was not an echo or a broadcast, so a late reply to an earlier command (or one meant for another controller on the bus) was taken as the answer, and the real answer as the next command's. It now skips a data frame that does not carry the command sent, as Hamlib does (`frame.c:438-454`, upstream `4a9adfd`, which our 2026-12-02 review wrongly recorded as not applying). Found by the simulator audit. Mock-tested.
- **Icom function reads accepted any reply.** `getFunction` read the last byte of whatever came back, so a bare ACK (`FB`) or a reply for another command read as "on". It now takes only the command echoed back with one status byte, as Hamlib's `icom_get_func` does (`icom.c:7738`). Found by comparing `u SCOPE` with `rigctl`. Mock-tested.
- **RIT/XIT reads on Kenwood-protocol radios cleared the offset.** `getRIT`/`getXIT` sent `RC;` (clear) to "read" it and reported 0. They now read `IF` (`RF` on the TS-890S/990S) and change nothing.
- **RIT/XIT writes on Kenwood-protocol radios used a form the radios do not take** (`RU+0500;`). They now follow Hamlib per model (new `KenwoodClarifierStyle`): `RC` then `RUnnnnn` on the TS-480/590/2000 and Flex 6000, a move from the `RF` reading on the TS-890S/990S, and `RC` then one step per `RU`/`RD` on the older HF models, TX-500 and PiHPSDR. Mock-tested only; offset frames compared with `rigctl` on the TS-890S, K3 and FTDX-101D ([audit](Documentation/HAMLIB_SIM_AUDIT_2026-12-07.md)).
- PowerSDR, Thetis and SDR-Console no longer claim a RIT or XIT offset (`supportsRIT`/`supportsXIT` are `false`): Hamlib has no `set_rit`/`get_rit` for them. PowerSDR and Thetis keep the on/off switches, which Hamlib writes as `RT1;`/`XT1;` (`flex6xxx.c:1174` falls through to `kenwood_set_func`): new `KenwoodClarifierStyle.switchOnly`, `KenwoodProtocol.setClarifierSwitch(xit:enabled:)` and `clarifierSwitch(xit:)`, and rigctld `U`/`u RIT`/`XIT`. SDR-Console has neither. Mock-tested; frames compared with `rigctl` against an acknowledging fake.
- Elecraft RIT/XIT: the offset read took in the RIT flag, so +500 Hz read as 5001 (all models, K2 included; not re-run on a K2). The K3, K3S, KX2, KX3 and K4 ignored the offset when setting it; they now send `RO` / `RC`.
- Yaesu newcat XIT: `setXIT` sent only `XT1;` and dropped the offset, and `getXIT` always reported 0. Both now use the shared clarifier offset.
- TS-890S: S-meter reads used `SM0;` instead of `EX00011;` + `SM;` (0-70 scale), the speech compressor switch sent `PR1;`/`PR0;` (queries there, so nothing changed) instead of `PR01;`/`PR00;`, and AF gain carried a receiver digit it does not have. Now identical to `rigctl`. Mock-tested only.
- Reading the IC-7760 backlight (`p BACKLIGHT`) failed on every reply: the check ignored the `14 19` subcommand. Found by the `P`/`p` differential. Mock-tested only.
- The IC-746PRO, IC-7400 (backlight, beep) and IC-R75 (auto power-off, backlight, beep, time) refused parameters Hamlib implements in backend-specific functions. Added; auto power-off now accepts up to 1439 minutes. IC-R75 matches `rigctl`; on the IC-746PRO and IC-7400 we deliberately differ, because Hamlib's setter sends an uninitialised byte ([evidence](Documentation/HAMLIB_PARAMETERS_GET_2026-12-07.md)). Mock-tested only.
- `RigControlServer.start(port:)` returns only once the port is bound, so a client can connect straight away, and throws `RigControlServerError.cannotBind` if another program holds the port. Before, it returned early and the failure was only printed.
- The rigctld server still answers a final command that arrives in the same read as the client's end of stream. Mock-tested.
- Icom memory-channel content commands (`getMemoryChannel`, `setMemoryChannel`, `clearMemoryChannel`) sent the channel number little-endian (channel 123 as `23 01`); Hamlib sends big-endian BCD everywhere (`to_bcd_be`, ic746.c:938, icom.c:8608), so it is now `01 23`. The record layout those commands carry is still this library's own, not Hamlib's per-radio layout; the IC-746PRO's is ported in the native channel read. Mock-tested only.
- rigctld split commands now use the transmit VFO opposite the current
  selection instead of always VFO B. `i`/`I` write the backend's reported TX
  VFO; on Icom radios `X`/`x` honour a B or Sub receive selection, and the
  IC-7610, IC-7760 and IC-785x address Main/Sub absolutely with `26`
  (Hamlib `icom_get_vfo_number_x25x26`). The IC-7600, IC-7610, IC-7760,
  IC-7800 and IC-785x read the front-panel receiver with `07 D2`
  (`icom_get_vfo`).
- `RigController.setLevel(_:value:)` rejects NaN, infinite and
  out-of-range values before they reach a protocol encoder.
- Yaesu newcat `getFunction(.ctcssTone)` reported on for any CTCSS mode,
  including tone squelch; it now follows Hamlib (TONE is `CT0` 2, TSQL 1).
- The balance level is `BAL`, Hamlib's name; `BALANCE` was never offered
  and the bridge answered `RPRT -4`. Icom integer levels (BKINDL, IF) are
  sent unscaled as 4-digit BCD like Hamlib (BKINDL above 255 was refused).
- rigctld `L`/`l` VOXDELAY and IF now work in Hamlib units (they answered
  `RPRT -11`), and BKINDL, ANTIVOX, PBT_IN/OUT, NOTCHF, NOTCHF_RAW, AGC_TIME,
  APF, USB_AF, METER, BAL and BAND_SELECT are served where the model has
  them; `dump_state` level masks include them.
- rigctld `get_vfo` always answered `VFOA`; `F`/`f`/`M`/`m` always used VFO A,
  so `V VFOB` followed by `F <hz>` retuned VFO A. Both now follow the selected
  VFO, and a VFO token is honoured or rejected with `RPRT -12`.
- rigctld `dump_state` function/level masks are built per radio. The fixed
  function mask made Hamlib clients refuse NB, NR, VOX and other functions
  before sending them.
- rigctld `I` enables split before writing the transmit VFO, as
  `rig_set_split_freq` does.
- rigctld `X` / `x` work on Icom radios other than the IC-7610.
- TM-D710/TM-V71 `selectVFO` sends `VM n,0` + `BC n,n` (tmd710.c); it was a
  silent no-op.
- K4 CAT boundary recovery (`98700ea`): after a timeout, malformed reply or
  cancellation, the next operation flushes input and re-opens the stream
  with `ID;`, so a late reply is never read as the next command's answer.
  It fails closed when no ID reply arrives.
- K4 frequency and split writes are verified (`8963b31`): read first, send
  once, then require two matching readbacks; a retained old value is
  reported as a refusal. K4 split uses `FT` alone, because `FR` cancels K4
  split (the previous `FR0` + `FT1` briefly dropped it). Strict `FA`/`FB`/`FT`
  reply validation.
- K3/K3S verified writes (`e49e472`, `aa6c530`): frequency writes skip when
  already tuned, wait 200 ms after a >1 MHz jump, and confirm (allowing the
  dropped units digit with FINE off). Split enables with `FT1` and disables
  with `FR0`, confirmed by `FT`, so a refused split (incompatible VFO modes,
  band recall) is an error instead of success. DATA modes select DATA
  before `DT` and confirm both; VFO B modes are confirmed with `MD$`.
- K3/K3S/K4 DATA-REV readback follows upstream's `reverse_audio_data`:
  `MD9` with PSK D reads as DATA-LSB and with AFSK A as DATA-USB. KX2/KX3
  are unchanged.
- K3/K3S AGC and noise blanker parse the K22 reply forms (`d0b184f`):
  `GT00nm` honours the enable bit (`GT0020` is off, previously read as
  fast), and `NB` suffixes are validated.
- rigctld `I` (split frequency) on Elecraft follows `rig_set_split_freq`:
  K3/K3S use the combined verified transaction when not transmitting; the
  K4 enables split (verified) and then writes VFO B.
- rigctld bridge: `\set_lock_mode` / `\get_lock_mode` are implemented as
  server-wide state, as in Hamlib rigctld (`rigctl_parse.c:6550-6606`).
  Hamlib's `rig_set_mode` queries the lock before every mode change
  (`rig.c:2981`), so without it each `M` from a Hamlib network client
  (`rigctl -m 2`, and apps using it) stalled about 8 seconds on a read
  timeout. Verified with Hamlib `49d0aeb`'s own client: 8.2 s → 0.36 s.
  **Migration:** exhaustive switches over `RigctldCommand` need the two
  new cases.
- Serial discovery now identifies TM-D710, TM-V71, TH-F6A and TH-F7E from
  their CR-terminated `ID` replies (Hamlib `kenwood.c:127-138`), and a
  handheld definition only matches its own model (a TH-D72 definition no
  longer claims a TH-D74).

- Antenna replies use ANTn/ANT_UNKNOWN labels consistently, including Icom
  RX-option replies and unknown Elecraft TX/RX metadata. Flex CAT variants
  no longer advertise unimplemented software antenna switching.
- Icom RX options are preserved on every explicitly mapped option-bearing
  model; IC-7850/7851 per-port options are readable without changing selection.
  IC-7700/7800 use manufacturer-defined four-choice framing instead of the
  Hamlib backend's inconsistent count/length.

- Kenwood get_ant bridge replies now use ANTn labels and ANT_UNKNOWN for
  unreported separate TX/RX routing, matching the reference format instead of
  inventing mirrored routes. Clients must accept the named antenna fields;
  Swift integer antenna APIs are unchanged. A 17-case differential slice passes.

- TS-480SAT/HX routing reads documented FR/FT selectors, including reverse
  split. IF's independent split flag supports Boolean memory-state reads;
  routing in memory RX stops before the invalid FT query. Dedicated fixtures
  retain differences from Hamlib's shared IF path rather than hiding them.

- TS-990 split routing uses its dedicated TB path and fixed Main/Sub result.
  TS-890 Boolean split reads work with memory TX via TB. TS-570D/S compare
  FR/FT for status, correctly identifying reverse split and memory Boolean
  state, while full memory TX routing remains unsupported.
- Split bridge responses preserve Main/Sub receiver names on mapped Kenwood
  and Yaesu radios, and TS-570's split-off `currVFO` alias. Clients must accept
  those model-specific names instead of assuming every radio reports A/B.

- TS-450S/TS-690S split setters select FR0 before FT1/FT0 using explicit
  profiles. TS-940S uses its dedicated SP1/SP0 split toggle instead of FT.
  Stateful, bridge and queued rejection/drain tests cover the audited paths;
  TS-950S/SDX split behavior still requires manufacturer evidence.

- TS-480SAT/HX split setters select FR0 before FT1/FT0. TS-570D/S follow
  their dedicated backend: FR0 clears split and only enable adds FT1.
  Stateful enable/disable and queued rejection/drain tests cover the four
  factories. Hardware verification remains pending.

- TS-590S/SG, TS-890S, TS-2000, TS-850S and TS-870S default split setters
  select receive A before transmit B/A, preventing RX B/TX B from being
  mistaken for enabled split. Rejection/drain and concurrency tests cover
  both stages. TS-890S readback uses its dedicated FT/TB status path;
  memory routing explicitly remains unsupported.

- Yaesu ST split routing queries actual FT transmit selection on FT-710
  and on split-off FTDX-10/101D/101MP/FTX-1. Verified split-on routes and
  Main/Sub identities are preserved; malformed FT replies fail within the
  transaction. Memory routing and hardware verification remain pending.

- TS-990 split writes use Main selection (`CB0`) and `TB1`/`TB0`, rather
  than generic `FT` commands. The selection and enable stages share a CAT
  transaction, stop on rejection and drain verification replies.
- Split bridge requests reject unimplemented reverse TX targets, unknown
  target names, unsupported receive prefixes and unused trailing arguments
  before changing the radio. Disabling split validates the TX token but
  rejoins RX/TX through the model's existing path, as Hamlib does.
- Kenwood direct split-state reads now use IF's split flag or TS-990 TB,
  rather than treating transmit VFO B as split. Yaesu FT-based reads compare
  transmit and receive selections when VS is available. ST/FT replies reject
  trailing or unknown values; ST2 is enabled only by the FT-891 preset's
  explicit offset-split status quirk. Hardware validation remains pending.
- Original ID-52A/E defaults to CI-V address A6; ID-52 PLUS retains B4.
  The original's receiver value commands use independently verified manual lists.
- Orion II catalog label correctly identifies TT-566. Its old enum raw string
  remains available for compatibility with stored values.
- Manufacturer-backed FT-100/FT-847 tone tables correct legacy Hamlib duplicate
  or extra entries; FT-991A squelch tones include both required CN selectors.
  FT-710/FTDX-10 tuning steps use documented EX menus instead of unavailable FS.


- IC-7610 mode operations address main/sub directly with CI-V `26`,
  avoiding receiver-selection changes during split-mode reads and writes.
  Malformed and wrong-receiver replies are rejected; a NAK does not fall
  back to a receiver-switching command. Other Icom/Xiegu split-mode
  requests return not supported until receiver selection can be restored.
  Mock-tested; hardware feedback pending.

- QMX rigctld split-mode requests now reject instead of changing or
  reading the selected VFO. TH-D72 and TM-family `FO` requests reject
  replies for a different VFO before a write-back; TH-D74/D75 mode reads
  validate the response command as well as its band.

- TS-890S mode changes validate the complete `SF` frequency/mode reply
  before rewriting it, rejecting wrong VFOs and malformed records. The
  corrected mock fixtures use the record length in Kenwood's reference.
- rigctld split-mode commands reject K2 and KX2/KX3 requests whose mode
  readback cannot target VFO B. K3/K3S/K4 direct targeting remains enabled;
  Elecraft mode replies now reject trailing or malformed data.

- Yaesu newcat mode readback validates the requested VFO qualifier and
  response length; a VFO-A reply can no longer be reported as split VFO-B
  mode. The `.sub` alias now targets VFO B on directly targetable models.

- rigctld serializes complete requests across handlers sharing a controller,
  preventing their CAT transactions from interleaving while an actor is
  suspended, including across server instances. Direct library calls are
  outside this queue.

- rigctld now applies and reports the IC-7600 RX antenna option, rejects
  unsupported nonzero options on other radios and rejects malformed option
  text. Other radios still report default antenna-option fields.

- IC-7100 antenna connectors are band-specific and no longer advertised as
  selectable. Icom antenna readback now decodes the response data correctly;
  IC-7600 antenna selection preserves the required RX antenna option. These
  changes are mock-tested; hardware validation remains pending.

- The original IC-706 no longer advertises or sends CI-V preamp control;
  its instruction manual does not list that command. The IC-706MKIIG
  retains its documented preamp support. Hardware verification is pending.

- Xiegu G90 NR controls and compressor level operations now reject unsupported
  commands before sending them; undocumented level reads can return fixed
  values. Microphone gain remains available because the G90 manual lists
  its CI-V read and write commands. Hardware confirmation remains pending.

- rigctld split-mode set/read now returns not supported for Kenwood
  current-VFO mode commands and non-targetable Yaesu newcat radios,
  instead of silently setting or reporting the selected receive VFO.
  This is an interim limitation until model-specific receive-VFO switching
  and restoration are implemented. Directly targetable modes remain available.

- K4 VOX toggles now include the mode group returned by VX (CW/direct
  data, voice, or AF data), following Elecraft's VXmn format. Strict
  readback validation rejects malformed replies before any setting write.
  Other Elecraft models retain their existing commands. Protocol and
  rigctld coverage added; build passed, 1,773 tests passed, 57 skipped.
  Source: [Elecraft K4 Programmer's Reference, VX](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Hardware checks pending.

- K4 audio peak filter reads the enable field rather than bandwidth.
  On/off changes preserve the selected bandwidth by reading AP first.
  Malformed responses prevent the write. Follows Elecraft's APmb format.
  Build passed; 1,759 tests passed, 57 skipped. Hardware checks pending.

- K4 AGC readback accepts native GT0/1/2, K3-compatible GTnnn,
  and K2-extended GTnnnx replies. Extended replies with the enable
  digit cleared now report AGC off instead of the stored speed.
  Invalid formats are rejected; existing compatible setters remain.
  Source: [Elecraft K4 Programmer's Reference, GT](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Build passed; 1,743 tests passed, 57 skipped. Hardware checks pending.

- K4 preamp commands now include stage and enable (PAnm). Readback
  honors the enable digit, so a stored stage with the preamp disabled
  reports zero. Legacy single-stage replies remain accepted; malformed
  replies and invalid stages are rejected. Stage availability remains
  band-dependent on the radio.
  Source: [Elecraft K4 Programmer's Reference](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Build passed; 1,724 tests passed, 57 skipped. Hardware checks pending.

- K4 noise blanker honors explicit levels 0–15 using NBnnm and reads
  the enable digit correctly. On/off-only requests preserve the stored
  level via NB0/NB1. Legacy state-only replies return an unspecified
  level rather than a fabricated value; invalid replies are rejected.
  Source: [Elecraft K4 Programmer's Reference](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Build passed; 1,710 tests passed, 57 skipped. Hardware checks pending.

- K4 noise reduction uses NRnnm (level 0–10 plus enable), honoring
  requested levels and correctly parsing state. Disabling preserves
  the stored level. Independent NR level control preserves enable state,
  and rigctld NR reports the stored fraction even while disabled.
  Source: [Elecraft K4 Programmer's Reference](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Build passed; 1,697 tests passed, 57 skipped. Hardware checks pending.

- K4 squelch now scales the public 0–255 level to native SQ000–SQ040,
  instead of the inherited K3 0–29 range. K4 replies require three
  decimal digits within range. Library and rigctld regression coverage
  passes: 1,644 tests passed, 57 skipped; hardware verification pending.
  Source: [K4 Programmer's Reference D5, SQ](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).

- K4 AF/RF gain now uses its native command scales: AG000–AG060
  for audio and RG-60–RG-00 for RF gain. The public 0–255 scale is
  preserved; malformed and out-of-range K4 readbacks are rejected.
  Main receiver only. This corrects inherited K3 formats rather than
  copying Hamlib's shared K3 gain implementation.
  Source: [K4 Programmer's Reference D5, AG/RG](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Build passed; 1,632 tests passed, 57 skipped. Hardware checks pending.

- K4 attenuation now uses Elecraft's documented RAnnm format: exact
  3 dB steps from 0 through 21, plus an enable digit. Disabled readings
  return zero; unsupported settings and malformed replies are rejected.
  This deliberately differs from Hamlib's conflicting 5/10/15 dB table
  and shared K3 code. Main receiver only, matching the existing API.
  Source: [K4 Programmer's Reference D5, RA](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4ProgrammersReferencerev.D5.html).
  Build passed; 1,617 tests passed, 57 skipped. Hardware checks pending.

- Elecraft K3/K3S/K4/KX2/KX3 standard SM readings now use Hamlib's
  K3_SM_CAL table instead of treating bar counts as decibels. For
  example, SM0006 is S9 and SM0012 is S9+40; rigctld STRENGTH reports
  calibrated dB relative to S9. Malformed SM replies are rejected.
  Xcode build passed; 1,574 tests passed, 57 skipped. Hardware checks
  and firmware-gated high-resolution SMH support remain pending.

- Flex TX meter capability audit: PiHPSDR no longer advertises RF power
  or compression meters. Hamlib's RFPOWER and COMP levels are controls,
  not meter readings; those controls remain available.
- SDR-Console now exposes TS-2000 normalized power, SWR, ALC and
  compression meters through the library and rigctld. Hamlib registers
  TS2000_LEVEL_GET and ts2000_get_level for this model; its narrower
  SDRCONSOLE_LEVEL_GET macro is unused. Watts remain unavailable.
  Validation: 1,550 tests passed, 57 skipped; hardware testing pending.

- G90 SWR queries reject non-BCD digits and mismatched replies instead of
  displaying a false reading (Hamlib `f78a899fe`). A NAK remains a command
  rejection. The separate G90 RFPOWER full-scale workaround is preserved.

## [1.4.1] - 2026-11-07

### Fixed

- Reject semicolons and ASCII control characters in Kenwood, Elecraft and
  Yaesu CW text before sending any commands, including invalid characters
  beyond the first chunk or Yaesu's truncation limit.
- Flex discovery now uses nonblocking UDP reads and asynchronous idle
  waits. Concurrent scans no longer occupy concurrency workers while idle;
  cancellation and early stream exit close the socket.
- Validate FTX-1 power reply grammar and physical range before integer
  conversion, rejecting malformed replies without trapping and preserving
  valid fractional-watt field-head replies.
- Scale FTX-1 rigctld RFPOWER reads and writes against the attached head:
  10 W field head or 100 W SPA-1. Field-head fractional watts are retained.
  Battery versus external power is not detected; the field-head scale
  assumes 12 V operation (10 W). Hardware verification remains pending.

Validation: Xcode test run: 1,346 passed, 0 failed, 57 hardware tests
skipped. New regression coverage includes CW framing, malformed power
replies, head-specific scaling, concurrent discovery and socket cleanup.

## [1.4.0] - 2026-11-06

Hamlib parity release. A differential audit harness compared our wire
bytes with Hamlib's on the Hamlib simulators. A capability-coverage
measurement against every mapped radio's Hamlib caps drove the
capability syncs for Icom, Xiegu, Yaesu newcat, Kenwood and Elecraft.
Highlights: CW keyer and CW text on Yaesu / Kenwood / Elecraft,
calibrated Yaesu TX meters and S-meter, RF power in each radio's own
units, Yaesu newcat split without `ST`, rigctld values in Hamlib's
units, `Mode.dataAM`, FTX-1 Main/Sub clarifier and
`FlexRadioDiscovery`. Includes the Hamlib upstream reviews through
`9199f8a`. Shipped in jjones9527/SwiftRigControl#53, #55, #56, #59, #60,
#61 and #63. Test count 1001 → 1178 (`swift test`). Hamlib capability
coverage 49% → 71.3%.

This is a minor release because it adds public API and new cases on
two public enums, and changes how rigctld reads and reports several
levels. See **Migration** below.

**Verification status:** mock-tested only. No change in this release
has been run on a radio. `Documentation/HARDWARE_CHECK_v1.2.19.md` and
the ROADMAP 5.10.4 hardware items are still outstanding.

### Migration

- **New enum cases.** SwiftRigControl is built without library
  evolution, so a `switch` that lists every case of these enums and has
  no `default` arm will stop compiling:

  | Enum | New cases |
  | --- | --- |
  | `Mode` | `.dataAM` |
  | `RigctldCommand` | `.setRIT(hz:)`, `.getRIT`, `.setXIT(hz:)`, `.getXIT` |

- **RF power units.** `RigCapabilities.init` now defaults `powerUnits`
  to `.watts(max: maxPower)`. A custom CI-V `RigCapabilities` that
  relied on the old `.percentage` default must pass it explicitly.
- **rigctld level semantics follow Hamlib.** `L` / `l RFPOWER`, `NR`,
  `NB`, `PREAMP`, `STRENGTH` and `RAWSTR` now use Hamlib's units (see
  Fixed). Clients that worked around the old values need re-checking.
- **Capabilities removed.** RIT / XIT on 40 / 41 Icom and Xiegu records
  and IC-7760 `scope` are no longer advertised, because Hamlib's caps
  don't list them.

### Added

- **FTX-1 Main/Sub clarifier control.** `YaesuCATProtocol` gains
  `setRIT(_:vfo:)`, `getRIT(vfo:)`, `setXIT(_:vfo:)` and `getXIT(vfo:)`,
  reached through `rig.vendorExtensions`. On the FTX-1, `.a`/`.main`
  address the Main clarifier (`CF0…`) and `.b`/`.sub` the Sub clarifier
  (`CF1…`), per Hamlib `ftx1_clarifier.c` (`ftx1_get_cf_vfo_param`).
  Each write reads that side's current RX/TX enable pair first, so the
  other clarifier on the same side is preserved, and replies must echo
  the requested side. Other Yaesu radios accept `.a`/`.main` only and
  throw `unsupportedOperation` for the Sub side without touching the
  wire. The unqualified `setRIT`/`getRIT`/`setXIT`/`getXIT` still target
  Main. Mock-tested only. Test count 1001 → 1009.
- **FlexRadio SmartSDR network discovery.** `FlexRadioDiscovery`
  listens for the VITA-49 discovery packets SmartSDR radios broadcast
  to UDP port 4992 (stream ID `0x800`, packet class `0xFFFF`, ASCII
  `key=value` payload) and returns `FlexRadioAnnouncement` values:
  model, serial, firmware version, nickname, callsign, address, API
  port, status and free client / slice counts. `discover(timeout:)`
  returns each radio once, by serial; `announcements()` streams every
  packet. `announcement.connection` and `radioDefinition(slice:)` plug
  straight into `RigController` with the native SmartSDR slice
  definitions. Listen-only, `SO_REUSEPORT`, so it coexists with
  SmartSDR for Mac. Hamlib has no equivalent. Tested with loopback and
  broadcast datagrams; not yet checked against a real radio.
- **`RigControlServer(rigController:maxClients:)`**: limits concurrent
  rigctld clients (default 32, `RigControlServer.defaultMaxClients`).
  Connections past the limit are closed immediately and the open ones
  are not disturbed, as Hamlib `rigctld -N` / `--max-clients` (upstream
  `2870074`). Before this the server had no limit.
- **rigctld RIT/XIT, `STRENGTH` and `RAWSTR`.** `J` / `j` / `Z` / `z`
  (`\set_rit`, `\get_rit`, `\set_xit`, `\get_xit`) map to the RIT/XIT
  API as new `RigctldCommand` cases `setRIT` / `getRIT` / `setXIT` /
  `getXIT`. `l STRENGTH` reports dB relative to S9, `l RAWSTR` the raw
  meter value, per Hamlib `rig.h`. **Migration:** the new
  `RigctldCommand` cases break exhaustive `switch`es over it.
- **Calibrated S-meter readings.** `SignalStrength` gains
  `calibratedDBRelativeToS9` and `init(dBRelativeToS9:raw:)`, filled in
  when the protocol knows the radio's calibration (Yaesu newcat, see
  Fixed). `CalibrationTable` does the piecewise-linear conversion, as
  Hamlib `rig_raw2val`. Decoding older `SignalStrength` JSON still works.
- **`KenwoodLevelProfile`**, a per-model description of how a Kenwood
  radio encodes AGC, the attenuator, squelch and the secondary levels.
  `KenwoodProtocol.init` takes `levelProfile:` (default `.generic`);
  every catalog Kenwood, Flex-family and Lab599 definition passes its own.
- **`YaesuCATProtocol.Quirks` level scales**: `squelchMax`, `rfGainMax`,
  `noiseReductionLevelMax`, `attenuatorSteps` and `sMeterCalibration`,
  set with `withLevelScales(...)`. The `with…` modifiers now copy every
  field; `withTargetableMode` used to drop `usesFTX1ClarifierCommands`.
- **`ElecraftProtocol.Family.kx`** for the KX2 and KX3, which scale AF,
  RF and squelch differently from the K3 (see Fixed).
- **`BCDEncoding.decodeLevel`**, which decodes a CI-V level reply and
  clamps it to 0–255.
- **Developer tooling** (not shipped to library consumers):
  `Scripts/hamlib-diff-audit.py` runs Hamlib's `rigctl` and
  SwiftRigControl against the same Hamlib simulator and compares the
  frames and values, command by command. `Scripts/hamlib-set-matrix.py`
  tabulates the set frames Hamlib sends per model, and can now put ours
  next to them (with a built-in ACK radio for CI-V).
  `Scripts/hamlib-wire-capture.py` captures Hamlib's bytes, and
  `Tools/SwiftRigControlTools` `HamlibDiffClient` is the Swift side. Most
  of the fixes below were found with these.
- **Icom and Xiegu capabilities now follow Hamlib's caps.** 55 radios
  share `IcomCIVProtocol`, but most of their records didn't advertise
  what that code does. On the IC-7300, for example, SWR / ALC meters,
  CW speed and pitch, and scanning all returned `unsupportedOperation`.
  `Scripts/hamlib-caps-sync.py` set each record from its Hamlib model:
  CW keyer, send-CW, TX meters, scans, VFO ops and functions. It only
  adds; nothing Hamlib omits was removed. Every newly enabled command
  was byte-compared with Hamlib on every radio first (772 identical;
  the four differences are under Fixed). Icom/Xiegu coverage of
  Hamlib's capability list went from 49% to 77%
  (`Documentation/HAMLIB_COVERAGE_2026-10-30.md`). Mock-tested only.
- **CW keyer on Yaesu newcat, Kenwood and Elecraft.**
  `YaesuCATProtocol`, `KenwoodProtocol` and `ElecraftProtocol` now
  conform to `SupportsCWKeyer`.
  - **Speed** is `KS%03d` on all three.
  - **Pitch:**
    - Yaesu `KP%02d`, scaled per model with
      `Quirks.withFunctionForms(cwPitch:)` (`newcat.c:4310-4323`).
    - Kenwood `PT` (3 digits on the TS-890S/990S), or an `EX` menu item
      on the TS-590 (040), TS-480 (034) and TS-2000 (031), set by the new
      `KenwoodLevelProfile.cwPitch`.
    - Elecraft: none, since Hamlib's K-series caps have no pitch.
  - **Break-in:**
    - Yaesu `BI1` / `BI0`.
    - Kenwood TS-590/480/2000 full break-in through the delay,
      `SD0000` / `SD0050`. `.off` throws, because Kenwood switches
      break-in off in the menu.

  `supportsCWKeyer` is set from Hamlib's caps on 33 records. Mock-tested only.
- **CW text on Yaesu newcat, Kenwood and Elecraft** (`SupportsSendCW`).
  - **Yaesu newcat:** `KM1<text>` then `KY6`. A single digit plays a
    stored message (`newcat.c:7304-7387`).
  - **Kenwood / Elecraft:** `KY` in 24-character chunks after polling
    `KY;` (`kenwood_send_morse`). The format is per model:
    - `KY %-24s` by default.
    - `KY %24s` on the TS-590S.
    - `KY2%s` on the TS-890S.
    - `KY %s` on the K3/K3S/KX2/KX3.
  - **Stop:** `KY0` on Kenwood, `KY \u{04}` on the K3 family, `KY @` on
    the K4. New `ElecraftProtocol.CWMessageForm` and
    `KenwoodLevelProfile.cwMessageForm`.

  `supportsSendCW` is set from Hamlib's caps on 36 records. Mock-tested only.
- **Yaesu newcat TX meters** (`SupportsTXMeters`):
  - **Commands:** SWR `RM6`, ALC `RM4`, power `RM5`, COMP `RM3`, voltage
    `RM8`, current `RM7`. The FTDX-9000 uses two-digit meter numbers.
  - **Calibration:** each model's Hamlib tables, generated by the new
    `Scripts/hamlib-meter-cal.py` into `YaesuCATProtocol.MeterCalibration`
    (`newcat.c:5317-5432`, `5617-5750`).
  - **New `FloatCalibrationTable`**, Hamlib's `rig_raw2val_float`.
    `MeterReading.dB`, `volts` and `amps` now use a protocol-supplied
    physical value. Mock-tested only.
- **Yaesu / Kenwood / Elecraft capabilities follow Hamlib's caps**:
  functions, VFO ops and `preampLevels` on 44 records, limited to what
  each protocol implements. Coverage of Hamlib's capability list: Yaesu
  newcat 46% → 78%, Kenwood family 65% → 74%, Elecraft 77% → 80%;
  catalog 63.8% → 71.9%.
- **`RigCapabilities.preampLevels`**: the radio's preamp settings in
  Hamlib's units (IC-7600 `[10, 16]`, IC-7300 `[1, 2]`), set for every
  Icom and Xiegu radio from Hamlib. `RigCapabilities` encoded before
  this still decodes.
- **`Mode.dataAM`** (`"DATA-AM"`): AM with the DATA input, Hamlib
  `RIG_MODE_PKTAM`. On Icom it is AM plus the DATA flag, in the `0x26`
  frame or as `0x06` then `0x1A 0x06` (`icom.c:2508-2511`). On the
  TS-590S/SG it is `MD5;` + `DA1;`. rigctld parses `PKTAM` / `AM-D` and
  prints `PKTAM` (`misc.c:463`, `490`). Advertised on the radios whose
  Hamlib caps list PKTAM: IC-705, IC-7100, IC-7300, IC-7300MK2, IC-7600,
  IC-7610, IC-7700, IC-7760, IC-7800, IC-7850, IC-7851, IC-905 and
  TS-590S/SG. Hamlib only reads AM + `DA1` on the TS-590
  (`kenwood.c:3012`), and its set path doesn't map PKTAM there
  (`kenwood.c:2537-2558`); we write the pair we read. **Migration:** the
  new case breaks exhaustive `switch`es over `Mode`. Mock-tested only.
- **`SupportsNoiseReductionLevel`** and
  `RigController.setNoiseReductionLevel(_:)` / `noiseReductionLevel()`
  set and read the NR level without switching NR on or off, as Hamlib
  `RIG_LEVEL_NR` does. The level is Hamlib's 0.0–1.0 fraction, so each
  protocol scales it exactly as Hamlib does. Implemented by
  `IcomCIVProtocol` (`14 06`), `YaesuCATProtocol` (`RL0`) and
  `KenwoodProtocol` (`RL`, on radios with an NR level).
- **Developer tooling:** `Scripts/hamlib-coverage.py` measures, per
  radio, how much of Hamlib's capability list we implement.
  `Scripts/hamlib-caps-sync.py` compares capability records with Hamlib
  and can rewrite them. `hamlib-set-matrix.py --tx` compares every frame
  written, reads included. `HamlibDiffClient --list --caps / --traits`
  dump our records and protocol traits.

### Fixed

- **Split on Yaesu newcat radios without `ST`.** `setSplit` threw on
  the FT-991/991A, FT-950, FT-450/450D, FT-2000 and FTDX-1200/3000/5000/
  9000, so rigctld `S 1 VFOB` (WSJT-X "Split Operation: Rig") failed.
  Hamlib does split there by choosing the TX VFO
  (`newcat_set_split_vfo` / `newcat_set_tx_vfo`, `newcat.c:2770-2950`,
  `8248-8370`): on is `FT` to VFO B, off is VFO A, using the family's
  `FT2` / `FT3` or `FT0` / `FT1` digits; `getSplit` reads `FT;`. The
  FT-891 has its own `ST1;` / `ST0;` split in Hamlib (`ft891.c:377-466`),
  so `hasSplit` is now `true` there and `ST2` (split + 5 kHz) reads as
  on. The FTDX-9000 is not in Hamlib's `FT2` / `FT3` list
  (`newcat.c:8301-8307`), so its `selectVFO` now sends `FT0` / `FT1`
  (it sent `FT2` / `FT3`). New `Quirks.withFT23VFOSelection(_:)`.
- **Icom AGC on the IC-746, IC-746PRO, IC-7400, IC-756, IC-756PRO/II/III,
  IC-R8600 and IC-7850** threw `unsupportedOperation`: they had no AGC
  table. They now use their Hamlib `agc_levels` (`ic746.c`, `ic756.c`,
  `icr8600.c`, `ic785x.c`). The IC-746 family is reversed (SLOW 1,
  FAST 3). Radios without a Hamlib table (IC-703, IC-706MKIIG, IC-905,
  IC-9100, IC-R75, IC-R9500, X6100, X6200) stay unsupported: Hamlib
  falls back to generic bytes (`icom_defs.h:235-241`) that don't match
  their CI-V manuals.
- **rigctld integer levels** (`CWPITCH`, `KEYSPD`, `PREAMP`, `ATT`) are
  read like Hamlib's `sscanf("%d")` (`rigctl_parse.c:4317-4324`), so
  `L CWPITCH 600.000000` works. It used to return `RPRT -1`.
- **rigctld `L NR` sent NR-on, then a rounded level.** Hamlib writes
  the level alone, scaled per protocol: Icom truncates `f × 255`
  (`icom.c:3555-3557`, so `0.5` is `14 06 01 27`, not `01 28`), Kenwood
  truncates `f × 9` (`ts590.c:649-653`), and Yaesu newcat rounds
  `f × 15` (`newcat.c:4555`). `L NR 0` used to switch NR off and now
  sets level 0. `l NR` reads the level whether or not NR is on. Radios
  without `SupportsNoiseReductionLevel` keep the old behavior. The
  IC-R75's NR level is 0–240 (`icom.c:3566-3572`, `4778-4784`); we sent
  0–255.
- **FTX-1 power** is `PC1nnn;` on the field head and `PC2nnn;` with the
  Optima / SPA-1 (`ftx1_audio.c:310-455`). We sent `PCnnn;` and read the
  head digit as part of the watts, so `PC1005` (5 W) read as 100 W.
  `setPower` reads `PC;` first to find the head, clamps to 5–100 W
  (SPA-1) or 0.5–10 W (field head; `0` sends `PC10.5;`), and `getPower`
  parses `PC10.5`. Hamlib's open also tells battery from 12 V by setting
  8 W; we don't change the power on connect, so a field head on battery
  rejects anything above 6 W. rigctld `L RFPOWER` still scales by the
  catalog's 100 W, not the head's maximum.
- **FTDX-3000 / FTDX-5000 SWR with the tuner on** reads `RM2`, after
  checking the tuner (`AC;`) and that the meter is set to SWR (`MS;`).
  With the tuner on and another meter selected it throws
  `unsupportedOperation`, as Hamlib returns `-RIG_ENAVAIL`
  (`newcat.c:5327-5345`). It always read `RM6`.
- **Elecraft `getPower` reads K22 extended replies.** A radio left in
  K22 mode by another program replies `PCnnnx`, where `x = 0` means
  tenths of a watt (`k3.c:2333-2352`): `PC0500` is 5 W, and we read it
  as 50 W. We still don't send `K22;`, so our sets stay in whole watts
  (`PCnnn`). Hamlib turns K22 on at open (`elecraft.c:190-197`) and
  sends `PCnnnx`.
- **Capabilities Hamlib doesn't list, removed** with
  `Scripts/hamlib-caps-sync.py --allow-removals` (hardware-verified
  radios excluded):
  - **RIT** on 40 and **XIT** on 41 Icom / Xiegu records. Among them were
    receivers advertising XIT and HTs with no `0x21` clarifier.
  - **`scope`** on the IC-7760.

  The IC-7100's RIT, XIT and `scope` and the IC-9700's XIT are also
  missing from Hamlib's caps, but stay until they are checked on the
  hardware.
- **Icom AM with the DATA flag read as plain AM.** `getMode` now
  returns `.dataAM`, as Hamlib returns PKTAM (`icom.c:2976`).

  Mock-tested only. Test count 1135 → 1178. Hamlib capability coverage
  70.9% after the over-claim removals, 71.3% with the split and AGC
  fixes.
- **Yaesu newcat function bytes that differed from Hamlib**,
  compared on the Hamlib simulators:
  - **Manual notch** is `BP00` + 3 digits, `BP00001` (`newcat.c:6148`);
    we sent `BP001`.
  - **Compressor** is `PR0n` only on the FT-891/991/710, FTDX-1200/3000
    and FTDX-101D/MP, and `PRn` elsewhere (`newcat.c:6354-6366`).
  - **Lock** is `LK7` / `LK4` on the FTDX-1200/3000/5000/101D/101MP
    (`newcat.c:6227-6243`). It is read as off for both `0` and `4`.
  - **ATU tune** is `AC003` on the FT-710; **copy VFO** is `VV` on the
    FT-450 (`newcat.c:7563-7583`).
  - **CW text** was gated on the FTX-1 clarifier quirk, which the FT-710
    also sets, so the FT-710 would have sent FTX-1-only `KM5` / `KY05`.
    The new `Quirks.cwMessageStyle` replaces that gate.
- **Kenwood tuner was inverted.** `setFunction(.tuner, enabled: true)`
  sent `AC111`, which starts a tune cycle, and `false` sent `AC110`,
  which is Hamlib's *on* (`AC1<n>0`). Per-model forms:
  - TS-590 `ACnn0` (`ts590.c:490`).
  - TS-570 `AC n0` (`ts570.c:266`).
  - PowerSDR / Thetis `ZZTUn` (`flex6xxx.c:1170`).

  The tuner state is read with `AC;`, not `AC11;`. Per-model lock forms:
  `LKn0` on the TS-590S/SG, `LKnn` on the TS-480/2000. PowerSDR/Thetis
  VOX is `ZZVEn` (`KenwoodLevelProfile.lockForm`, `tunerForm`,
  `voxPrefix`, new `.powerSDR` / `.sdrConsole` presets).
- **K4 preamp** has three stages (`PA1`-`PA3`); `setPreamp(3)` threw.
- **PowerSDR / Thetis mode replies** with one digit (`ZZMD4`) failed to
  parse. Hamlib reads them with `%d`.
- **rigctld `U FBKIN 0`** falls back to semi break-in when the radio
  can't switch break-in off over CAT. That gives Hamlib's `SD0050` on
  Kenwood and keeps Icom's real off.

- **Icom function and VFO-op bytes that differed from Hamlib**
  (`hamlib-set-matrix.py --tx`):
  - **Voice squelch control** sent `16 4D`; Hamlib `S_FUNC_VSC` is
    `16 4C` (`icom_defs.h:334`).
  - **Dual watch** sent `16 59` on every radio. That is right only on
    the IC-9100 / IC-9700 / ID-5100. The others take `07 C1` on, `07 C0`
    off and `07 C2` to read (`icom.c:7290-7303`, `7547-7560`).
  - **IC-910H satellite mode** is `1A 07` (`icom.c:7312-7323`); we sent
    `16 5A`.
  - **CPY on Main/Sub radios** (IC-756 family, IC-7600, IC-7610, IC-7760,
    IC-7800, IC-7850/7851) is MAIN=SUB `07 B1`, as Hamlib picks from the
    VFO list (`icom.c:8773-8791`); we sent A=B `07 A0`. The IC-7600 is a
    hardware-verified radio; this command needs re-checking on it.
- **rigctld values as Hamlib clients send them:**
  - **`L` / `l PREAMP`** is a value from the model's preamp list (0 =
    off, otherwise its position picks the stage: `icom.c:3650-3675`,
    `kenwood.c:3591-3613`, `newcat.c:4457-4474`). We read it as the
    stage number, so `L PREAMP 10` failed on 57 radios.
  - **Mode names** `FM-D`, `USB-D`, `LSB-D`, `CW-R` and `RTTY-R` are
    accepted (`misc.c:460-480`; Hamlib prints PKTFM as `FM-D`).
  - **`U` / `u RIT` and `XIT`** switch the clarifier and keep its
    offset (were `RPRT -4`).
  - **`b` / `send_morse`** returns `RPRT -1` unless the radio is in CW
    or CW-R, as `rig_send_morse` does (`rig.c:7536-7545`).
    `RigController.sendCW` itself is unchanged.

  Mock-tested only. Test count 1089 → 1105; the text-protocol work takes
  it to 1135.
- **Elecraft KX2 and KX3 were driven as a K2.** `ElecraftProtocol`
  decided "K2" from `maxPower <= 15`, which also matched the 12 W KX2
  and 15 W KX3. Hamlib drives both from `k3.c`, not `k2.c`. They had
  the K2's 2 s timeout and 100 ms delay after every command, sets
  that were never checked with `ID;`, K2 AGC codes and the K2-only
  `RA02` attenuator step. The family is now explicit:
  `ElecraftProtocol.Family` (`.k2` / `.k3`), passed by every
  `RadioDefinition.Elecraft` factory. `init(transport:capabilities:family:)`
  infers it when omitted (≤ 15 W *and* no AM → K2). The K2 path is
  unchanged.
- **Elecraft K3-family level commands now match Hamlib `k3.c`.**
  These apply to the K3, K3S, K4, KX2 and KX3. They had to be fixed
  together, or the KX2 and KX3 would have regressed when they moved
  off the K2 path:
  - **AGC** is `GT000` off, `GT002` fast, `GT004` slow
    (`k3.c:1939-1962`, `2180-2207`). It used to be `000`/`001`/`002`,
    so `.fast` turned AGC off and `.slow` selected fast. `.medium`
    maps to slow. `.auto` now throws `unsupportedOperation` (Hamlib
    `-RIG_EINVAL`). Other `GT` replies throw `invalidResponse`.
  - **S-meter** reads `SM;`, not `SM0;` (`k3.c:2059-2080`).
  - **Attenuator**: `RA01` reads back as 10 dB, not 6 dB
    (`k3.c:2209-2226`).
  - **Power** `PC` is watts on every Elecraft (`k3.c:2023-2027`,
    `2325-2345`), clamped to the radio's maximum. The wire bytes are
    unchanged on the 100 W K3/K3S/K4. The KX2/KX3 keep the watts they
    already sent.

  Mock-tested only.
- **SmartSDR status lines with empty values** (`mode=`, `state=`,
  `RF_frequency=`) no longer wipe the slice's known mode, PTT state or
  frequency; they're ignored, as Hamlib does since `780da9c`
  (`smartsdr_parse_status_value`). Narrow FM stays `NFM`, the token in
  SmartSDR's `mode_list`. Hamlib sends `FMN`, which isn't in that list,
  so this is a deliberate difference, now documented in the code.
- **RF power was scaled wrongly on every radio that isn't 100 W.** On
  a 200 W Icom (IC-7700, IC-7760, IC-7800, IC-7850/7851), rigctld
  `L RFPOWER 0.5` keyed **full power**. rigctld turned the fraction
  into watts, and `IcomCIVProtocol.setPower` reads its argument as a
  percentage, so 100 W became "100%". On a 10 W IC-703, IC-705,
  IC-905 or X6100, `L RFPOWER 1.0` gave 10%. Hamlib sends
  `fraction × 255` on every Icom (`icom.c:3558`); ours now matches it
  byte for byte on all 11 non-100 W CI-V radios (checked with
  `Scripts/hamlib-set-matrix.py` against Hamlib `91e7b97`). Related
  fixes:
  - **`RigCapabilities.powerUnits`** said `.percentage` for every
    catalog radio except the FTX-1. It is now `.percentage` on
    `IcomCIVProtocol` radios (Icom, Xiegu) and `.watts(max: maxPower)`
    on all others. The `RigCapabilities.init` default is now
    `.watts(max: maxPower)`, not `.percentage`. **Migration:** a custom
    CI-V `RigCapabilities` that relied on the default must pass
    `powerUnits: .percentage`.
  - **`RigController.setPower`** checked every radio against
    `0...maxPower`, so a 10 W IC-705 refused anything above 10%.
    Percentage radios now accept `0...100`. The doc comment said
    percentage radios take 0–255; they take 0–100, as the command set
    always did.
  - **Kenwood and Yaesu newcat `PC` is watts** (`kenwood.c:3459`;
    newcat RFPOWER step `1/200` on the FTDX-101MP, `ftdx101mp.c:121`).
    Both used to send a percentage of `maxPower`. Same bytes on
    100 W radios. On the 200 W TS-990S, TS-480HX, FTDX-101MP and
    FTDX-5000, and the 400 W FTDX-9000, that was half or a quarter of
    the power asked for. On the 10 W Lab599 TX-500, `setPower(5)` sent
    `PC050`. `getPower` reads watts. Divergences: Hamlib caps the TS-480
    at 100 W (`kenwood.c:3179`), and gives the FTDX-5000 / FTDX-9000
    the generic 1/255 step; ours follows the CAT manuals. Both are
    commented in the code.

  Mock-tested only.
- **Icom level replies above 255 crashed the host app.** Level and
  meter replies went through `UInt8(_:)`, which traps on values over
  255. A G90 AF reply of `14 01 55 00` did that. All 26 call sites now
  use `BCDEncoding.decodeLevel`, which clamps to 0–255.
- **rigctld levels follow Hamlib's units** (`rig.h`, `rigctl.1`):
  - `L` / `l NB` and `NR` take 0.0–1.0 floats. They used to parse an
    integer 0–255, so a Hamlib client's `L NB 0.5` failed.
  - `U` / `u NB` and `NR` switch the noise blanker and NR. They used
    to return `RPRT -4`.
  - `L` / `l IF` (IF shift in Hz) and `VOXDELAY` (tenths of a second)
    return `RPRT -11`. They used to misread Hamlib's units, and `IF`
    selected the IF filter; `IFFILTER` still does.
  - `s` reports VFOA as the TX VFO when split is off.
- **Yaesu newcat levels** (all 16 `YaesuCATProtocol` radios):
  - **AGC and attenuator reads** sent `GT;` / `RA;`. Real radios reject
    those; Hamlib sends `GT0;` / `RA0;` (`newcat.c:5061`, `5189`).
  - **NB and NR "off" never worked.** Sets sent `NB0;` / `NR0;`, which
    are reads. They are now `NB0n;` / `NR0n;`, with the NR level on
    `RL0nn` (1–15; 1–11 on the FT-450), per `newcat.c:6258-6330`,
    `4549-4590`.
  - **Attenuator codes** are an index into each radio's dB list
    (`RA0n`), as Hamlib does with the model's `.attenuator` caps
    (`newcat.c:4492-4533`): `RA01` is 12 dB on the FT-991A, FT-891 and
    FTX-1, and 20 dB on the FT-450. The FTDX-9000 has none.
  - **Squelch** is 0–100 on the FT-991/991A, FT-891, FT-710, FTDX-10
    and FTDX-101D/MP. **FT-891 RF gain** is 0–30. Both follow Hamlib's
    `level_gran` steps.
  - **Frequency replies** of any digit width parse, as in
    `newcat_get_freq`.
- **Yaesu newcat S-meter read the power meter.** `getSignalStrength`
  sent `RM5;`, which on the FT-991A and FTDX-101 selects the power-output
  meter. It now sends `SM0;` (`newcat.c:5304-5316`) and converts the
  0–255 reading with the model's Hamlib `.str_cal` table
  (`newcat.c:5818-5845`): the 16-point `FT710_STR_CAL` family,
  `FT450_STR_CAL`, `FTDX101D_STR_CAL`, or `yaesu_default_str_cal` on the
  FTDX-10/1200/3000/5000. rigctld `l STRENGTH` reports the calibrated
  value.
- **FT-710 RIT/XIT** sent `RC` / `RU` / `RT` / `XT`. Hamlib drives the
  FT-710 clarifier with `CF` (`ft710.c:281-284`,
  `newcat.c:11236-11290`), as on the FTX-1, and so do we now.
- **Elecraft AF, RF and squelch** went out unscaled. They are now scaled
  per family: K3/K4 `AG` / `RG` 0–250; KX2/KX3 `AG` 0–60 and `RG`
  190–250; `SQ` 0–29 (`k3.c:2004-2014`, `kx3_set_level` `2397-2405`).
  The K2 path is unchanged.
- **Kenwood levels use each model's own encoding.** One table served 22
  radios. The bytes now come from what Hamlib sends for each model:
  - **AGC**: TS-590S/SG `GT00/05/10/20` (`ts590.c`); TS-2000 and
    SDR-Console `GT000/005/010/020`; TS-480 `GT001` fast, `GT002` slow;
    TS-890S `GC0`–`GC3` (`ts890s.c`). All of them used to get
    `GT000`–`GT003`. Reads map back as in `ts590_get_level`. The
    TS-570, TS-870S, TS-990S and TX-500 keep their old codes; Hamlib's
    generic path for them sends `GT420` for "medium", which isn't a
    usable reference.
  - **Attenuator**: `RA` carries the index into each model's dB list
    (`kenwood.c:3560`). 12 dB only on the TS-590/2000/480, 18 dB on the
    TS-570, 20 dB on the TX-500 and PiHPSDR, a 1-digit `RA` on the
    TS-890S, and none on the TS-450S/690S/850S/940S, Flex, PowerSDR and
    Thetis.
  - **TS-890S** squelch is `SQnnn` (no receiver digit); NB is `NB1n`.
  - **TS-480** RF gain is 0–100.
  - **Monitor** `ML` is 0–20 on the TS-590SG and 0–9 on the TS-590S,
    TS-2000 and TS-480. **VOX gain** `VG` is 0–9 on all of them.
    **Speech processor** `PL` is two 3-digit values (0–255 on the
    TS-990S).
  - **NR level** is set on `RLnn` (0–9). It used to switch to NR2
    instead.

  Mock-tested only. These commits took the test count from 1040 to 1082.

### Hamlib upstream review (2026-11-05, `91e7b97` → `9199f8a`)

68 new commits, most of them an IC-7760 cleanup series checked on real
hardware. Ported:

- **`bba61a9` select memory scan:** `.selectedMemory` sends `0E 23`
  (`S_SCAN_SLCTN`), not `0E 01`, which scans every channel. Applies to
  every Icom / Xiegu radio with `supportsSelectedMemoryScan`.
- **IC-7760:** no AGC OFF (`04f897d`), no priority scan (`4197119`),
  P.AMP 1 is 12 dB (`dae8f61`, `preampLevels` `[12, 20]`), VOX delay is
  `1A 05 03 65` (`720268f`).
- **Elecraft VFO B mode** (`0b58218` / `1246091` led here): `setMode`
  and `getMode` ignored `vfo`, so rigctld `X` (split mode) changed VFO A.
  VFO B is now `MD$` on the K3 family and `DT$` on the K4
  (`k3.c:1219-1291`); reads use `MD$` on the K3, K3S and K4 and `MD` on
  the KX2 / KX3, as `kenwood.c:2945-2948` does.
- **Icom VOX delay sent VOX gain.** While checking `720268f`: our
  `setVOXDelay` sent `14 16`, the VOX *gain* command. It now writes each
  model's `1A 05` menu item (from the Hamlib backends' `extcmds`; IC-7200
  `1A 03 55`), 0.0–2.0 s in tenths. Models without a known item throw
  `unsupportedOperation`.

- **Already matched:** `0e3c8d9` (IC-7760 power state by reading a
  frequency; we do this on every Icom since v1.2.10), `45390a1` (antenna
  selection sent once; ours always was), `eb4f48f` / `ea260ab` (IC-7760
  Main/Sub in `25` / `26`; we don't send those to the IC-7760).
- **Not applicable:** scope and spectrum (`3150a92`, `f27ddc8`,
  `c2c6053`, `21f27ea`, `986585b`), Morse queue threading (`547ab82`,
  `c75e0dc`, `96331d9`), rigctld stream and clock (`67e01ff`, `93b9061`),
  `rig_open` settling (`316d514`), `get_vfo` gating (`5fb1ef9`), PRM80
  (not in the catalog), CI and tests.
- **Not ported:** IC-7760 tuning step, attenuator list, CI-V baud range,
  OVF / backlight / extra switches; we have no API for them.

### Hamlib upstream review (2026-10-30, `075b78c` → `91e7b97`)

32 new commits, mostly rigctld daemon hardening. Nothing needed
porting:

- **Already matched:** `58af5b2` / `6e67889` (`rig_set_split_freq`
  always sends the TX frequency). Our `I` / `\set_split_freq` never had
  the skip. `6e67889` adds the skip back only while transmitting, to
  protect Hamlib's band check in `rig_set_freq`, which we don't have.
- **Not applicable:** rigctld password authorization (`e4a12d3`,
  `04aedf3`, `2e49bb4`), per-client VFO mode (`72a2003`), long-command
  parsing (`479dce7`, `add899a`), lock scope and power refresh
  (`af176c3`, `06cb759`), state output (`e2b67bc`), spectrum events
  (`0147d62`), Meade and build changes. We have no password, `chk_vfo`
  state, spectrum or rotator support. Our parser works line by line
  and doesn't end the session on a bad command.
- **Not ported:** `22406fa` (FTX-1 Field-head ATAS tuner type; we only
  switch the tuner on and off with `AC`), `ed69537` (opt-in G90 AF
  readback decoder; off by default in Hamlib and confirmed on only one
  radio), and `14c618f` (new truSDX backend; candidate radio for a
  minor release, ROADMAP 5.10.4).

Test count 1082 → 1089.

### Hamlib upstream review (2026-10-26, `06335264` → `075b78c`)

Nine new commits. Ported: `2870074` (rigctld client cap) and `780da9c`
(SmartSDR status values). Already matched: `d269f30` (FTX-1 reads the
`CF` flags before every write, as we already did). Not applicable:
`a96343d` (FTX-1 `IF` layout; our FTX-1 path never parses `IF`),
`dcd9013` (FTX-1 `SH` to Sub; our IF-filter API has no VFO argument),
`69b2aa1`, `1391875`, `ca55bcf` (netrigctl string parms, `send_raw`,
`send_cmd_rx`; we expose none of these), `2b5608a` (Windows build).
Test count 1009 → 1025; the Elecraft family fix takes it to 1040.

## [1.3.1] - 2026-10-22

DATA-mode wire fixes from a MacWinlink 0.99.56 field report: an FT-710
asked for `Mode.dataUSB` (VARA HF, ARDOP) over native serial CAT went
into RTTY-U. The rigctld / Hamlib path was not affected. Every protocol
family's DATA-mode encoding was then re-checked against Hamlib
`7bbde19`. Test count 985 → 1001 (`swift test`).

**Verification status:** mock-tested only. None of these radios has
been checked on hardware for DATA modes.

### Fixed

- **Yaesu newcat `MD` codes** (FT-450/450D, FT-891, FT-950, FT-991/991A,
  FT-710, FT-2000, FTDX-1200/3000/5000/9000, FTDX10, FTDX101D/MP).
  The shared table mapped `.dataUSB` to `9`, which is RTTY-U on these
  radios. It now uses Hamlib `newcat_mode_conv[]` (`newcat.c:10963-10980`):
  DATA-U is `C`, so `setMode(.dataUSB)` sends `MD0C;`. `.rttyR` (`9`),
  `.dataFM` (`A`), `.amN` (`D`), `.c4fm` (`E`) and `.dataFMN` (`F`) are
  new. `.fmN` is `B`; it used to send plain FM (`4`).
- **Yaesu newcat `getMode`** parses the mode as a character. It used to
  call `Int(_:)`, so any reply from `A` to `F` (for example `MD0C;`) threw
  `invalidResponse`.
- **Elecraft K3 / K3S / K4 / KX2 / KX3 DATA modes** add the `DT`
  sub-mode, as Hamlib `k3_set_mode` does (`k3.c:1217-1251`, `1355-1365`):
  DATA-USB is `MD6;` + `DT0;`, DATA-LSB is `MD9;` + `DT0;`, RTTY is
  `MD6;` + `DT2;`. Before this fix DATA-USB sent `MD6;` alone, so a radio
  left in FSK D stayed there, and RTTY sent `MD8;`, which these radios
  don't have. `getMode` reads `DT` for `MD6` / `MD9`. `.rttyR` is new
  (`MD9;` + `DT2;`; Hamlib sends `DT1`, which its own `k3_get_mode`
  reads back as PKT-LSB).
- **Elecraft K2 DATA modes were swapped.** The K2 has its own table
  (`k2.c:46-58`): `MD9` is PKT-USB and `MD6` is PKT-LSB. DATA-USB now
  sends `MD9;`. RTTY, AM and FM now throw `unsupportedOperation` on the
  K2, matching Hamlib's `K2_MODES`. The K2 hardware validator didn't
  catch this because a set followed by a read-back used the same
  swapped table both ways.

### Checked, no change needed

- **Kenwood** (fixed in v1.2.18): only the TS-590S/SG use `MD` + `DA`
  (`kenwood.c:2634-2644`). TS-890S uses `SF`, TS-990S uses `OM`, and the
  TS-480 has no PKT modes (`ts480.c:36`).
- **Icom CI-V and Xiegu**: base mode plus the DATA flag (`0x26`, or
  `0x06` then `0x1A 0x06`), as fixed in v1.2.19. Only stale comments
  changed.
- **Yaesu binary CAT**: FT-817/818/857/897 and mcHF (DIG `0x0A`, PKT
  `0x0C`), FT-1000MP (`ft1000mp.c:1053-1055`, PKT-USB shares RTTY-USB),
  FT-920, FT-100 and FT-847 (no PKT modes in Hamlib) all match Hamlib.
- **Ten-Tec**: no Hamlib Ten-Tec backend has PKT modes, so they throw.

### Added

- `YaesuCATProtocol.newcatModeCodeTable`, the shared newcat `MD` table.

## [1.3.0] - 2026-10-21

New radios, new modes and a Hamlib parity audit of every mapped radio
against Hamlib `06335264` (`Documentation/HAMLIB_AUDIT_2026-10-19.md`).
The catalog grows 126 → 137 radios: native Flex SmartSDR slices A–H,
QRP Labs QMX, Hamgeek uSDX and the Icom ID-52A/E PLUS. Shipped in
jjones9527/SwiftRigControl#46–#51. Test count 911 → 985 (`swift test`).

This is a minor release rather than a patch because it adds public API
(new `Mode` cases, `RadioDefinition.preferredDataMode`,
`FlexSmartSDRProtocol`) and new cases on public enums. See
**Migration** below.

**Verification status:** mock-tested only. Every new radio is
definition-only. The hardware check in
`Documentation/HARDWARE_CHECK_v1.2.19.md` has still not been run.

### Migration

New cases were added to four public enums. SwiftRigControl is built
without library evolution, so a `switch` over one of these enums that
lists every case and has no `default` arm will stop compiling:

| Enum | New cases |
| --- | --- |
| `Mode` | `.amN`, `.dataFMN`, `.c4fm`, `.dstar` |
| `RadioDefinition.Manufacturer` | `.qrpLabs`, `.hamgeek` |
| `IcomRadioModel` | `.id52Plus` |
| `KenwoodModeCommandStyle` | `.qmx` |

Handle the new cases explicitly where the meaning matters, and add a
`default` arm so later additions don't break the build:

```swift
switch mode {
case .usb, .dataUSB: return .usbFamily
case .fm, .fmN, .dataFM, .dataFMN: return .fmFamily
case .am, .amN: return .amFamily
case .dstar, .c4fm: return .digitalVoice
// ...
default: return .other   // future Mode cases land here
}
```

Code that already has a `default` arm still compiles, but the new modes
fall into it. Check that this is the right answer: a radio reporting
`.dataFMN` or `.amN` should probably not be shown as USB.

`Mode` raw values are new strings (`"AM-N"`, `"DATA-FM-N"`, `"C4FM"`,
`"D-STAR"`). A value encoded with `Codable` by v1.3.0 will fail to decode
in an app still linked against v1.2.x.

`RadioDefinition.init` gained a trailing `preferredDataMode: Mode? = nil`
parameter, and `MeterReading.init` a trailing `physicalValue: Double? = nil`.
Both have defaults, so existing calls still compile.

The **`Flex.flex6000` doc example now uses port 5002.** Port 4992 is
SmartSDR's native API, which the Kenwood-style `flex6000` definition
does not speak; the CAT bridge listens on a port set in SmartSDR CAT.
For port 4992, use the new `Flex.smartSDRA`…`smartSDRH` definitions.

### Added

- **Native Flex SmartSDR slice control.** `FlexSmartSDRProtocol` speaks
  SmartSDR's own TCP API on port 4992 (`C<seq>|<command>` commands,
  `R<seq>|<code>|` replies, `S` status lines) and controls one slice.
  `RadioDefinition.Flex.smartSDRA` through `smartSDRH` cover slices A–H,
  with frequency, mode (LSB/USB/CW/AM/FM/FM-N/DATA-LSB/DATA-USB), PTT,
  VFO selection and CW sending. The Kenwood-compatible `Flex.flex6000`
  definition is still available for SmartSDR CAT. Cross-referenced with
  Hamlib `smartsdr.c` and `smartsdr_caps.h`; definition-only.
- **Icom ID-52A/E PLUS.** Added a distinct Hamlib-backed definition using
  CI-V address `0xB4`, Main/Sub operation, D-STAR, tones/DCS/VOX, and the
  model's documented receive/transmit ranges. CI-V FIL2 is now preserved so
  FM-N and AM-N set and read back accurately. ID-50, ID-5200, and IC-R15 are
  deferred because Hamlib does not yet provide authoritative backends.
- **Expanded FTX-1 modes.** Added AM-N, C4FM, and DATA-FM-N to the public mode
  model and completed the FTX-1 table with Hamlib's executable mappings for
  DATA-FM (`A`), AM-N (`D`), C4FM (`E`), and DATA-FM-N (`F`), plus WFM receive.

- **Native D-STAR digital-voice mode support.** `Mode.dstar` now maps to
  Icom CI-V mode `0x17`, Kenwood TH-D74/TH-D75 mode index `1` (and index
  `7` on readback), and rigctld `D-STAR`/`DSTAR`/`DV`. Capabilities and
  frequency ranges now advertise DV for the applicable Icom transceivers,
  IC-R30/IC-R8600 receivers, and Kenwood handhelds. Cross-referenced with
  current Hamlib source; hardware validation remains pending user feedback.
- **Hamgeek uSDX definition-only support.** A dedicated minimal adapter
  implements the radio's VFO-A-only TS-480 subset, firmware mode aliases,
  asymmetric PTT replies, and non-printable-byte cleanup without advertising
  unsupported Kenwood features. Cross-referenced with Hamlib `hamgeek.c`.
- **QRP Labs QMX definition-only support.** A dedicated TS-480-subset
  adapter covers frequency, mode, VFO, split, PTT, and the QMX `PC`/`SW`
  power and SWR meters. `RadioDefinition.preferredDataMode` identifies
  ordinary USB for QMX digital applications, avoiding the radio's `DiGi`
  mode. Cross-referenced with Hamlib `ts480.c`; hardware remains unverified.

### Fixed

- Completed FT-1000MP/MARK-V/MARK-V Field and FT-920 core status support:
  frequency and mode readback now decode both VFOs from their Hamlib-defined
  binary status layouts, split has set/read support, and FT-920 PTT readback
  uses its flags block. FT-920 mode changes now also select the normal-width
  VFO filter. Corrected FT-1000MP CW/CW-R and packet-mode selectors to current
  Hamlib behavior. FT-1000MP PTT readback remains explicitly unsupported
  because Hamlib does not advertise it.
- Added Hamlib-aligned RIT/XIT control and readback to FT-1000MP/MARK-V and
  FT-920, including signed clarifier decoding, independent FT-1000MP enable
  flags, range validation, and disable semantics. Removed unsupported RF-power
  set claims from both families; Hamlib exposes meter readback, not RF-power
  level setting, for these radios. Removed the FT-920 signal-strength claim
  because its Hamlib backend exposes no signal-strength getter.
- Added FT-1000MP/MARK-V S-meter readback using Hamlib's twelve-point
  `FT1000MP_STR_CAL` curve, plus normalized RF-power, ALC, compression, and
  SWR meter reads using the radio's five-byte `0xF7` response. FT-920 meter
  calls remain explicitly unsupported because its Hamlib backend exposes no
  corresponding getters.
- Split the FT-1000MP-family capability records by hardware variant: the
  original FT-1000MP and MARK-V Field now correctly report 100 W, while the
  desktop MARK-V reports 200 W. Their CAT commands and feature flags remain
  shared.

- **Icom catalog capability parity.** IC-7000 no longer advertises DATA
  modes its Hamlib backend and command set do not support; ID-31 and ID-51
  now include their Hamlib-declared AM receive mode. New catalog invariants
  verify that all Icom definitions have encodable modes, internally
  consistent frequency ranges, and DATA-capable command paths. The official
  IC-7300MK2 CI-V `DATA MOD` menu address (`1A 05 00 85`) is recorded alongside
  the original IC-7300 address (`1A 05 00 67`).
- **FT-847 satellite routing and capability parity.** Satellite RX/TX
  mode writes now use the required `0x17`/`0x27` opcodes, split state is
  exposed through the public split trait, and RX/TX status bytes provide
  S-meter and ALC readings. Removed unsupported RF-power control and
  DATA-mode claims; the FT-847 CAT command set uses ordinary USB/LSB for
  sound-card operation. Cross-referenced with current Hamlib `ft847.c`.
- **Xiegu G90 RIT now uses the radio's SET-only CI-V form.** The G90
  accepts `21 00` with a ±500 Hz value and treats zero as disabled; it
  does not accept the normal Icom `21 01` enable follow-up. Its negative
  readback is lossy, so `getRIT` is explicitly unsupported, matching
  Hamlib `aff6e940`.
- **FTX-1 RIT/XIT now uses the `CF` command family.** The shared Yaesu
  `RC`/`RU`/`RD`/`RT`/`XT` path does not apply to the FTX-1. Main-side
  RX/TX clarifier operations now preserve the paired enable state and
  validate exact `CF` replies, following Hamlib's FTX-1 backend.
- **The Hamlib watcher now sees FTX-1 subsystem changes.** Its quoted
  literal `rigs/yaesu/ftx1/*.c` path never expanded, so it missed upstream
  CW fix `91deb674`. The watcher now tracks the whole directory.

### Documentation

- Added `Documentation/HAMLIB_AUDIT_2026-10-19.md`, a current-source
  review of all 126 mapped radio definitions against Hamlib `06335264`.
- Definition-only radios are marked as such in the catalog.
- `Mode`, `RadioDefinition.Manufacturer`, `IcomRadioModel` and
  `KenwoodModeCommandStyle` docs now say that new cases can be added in
  minor releases and that callers should keep a `default` arm.

Planned work remains in `Documentation/HAMLIB_TRIAGE_2026-10.md`
("Remaining work"), the new audit, and ROADMAP Phase 5.10.

## [1.2.20] - 2026-10-19

The rest of the mock-testable Hamlib-review batch: Elecraft on/off
reply validation, the G90 full-power readback clamp, a line-length cap
on the rigctld server, and the Yaesu newcat monitor commands. Also a
hardware check for v1.2.16–v1.2.19, CI that runs the tests before
publishing docs, and a timing fix in one test. Shipped in
jjones9527/SwiftRigControl#41, #42 and #44. Test count 894 → 911.

**Verification status:** mock-tested only. The hardware check in
`Documentation/HARDWARE_CHECK_v1.2.19.md` covers the verified
IC-7100 / IC-7600 / IC-9700 / K2 and has not been run yet.

### Added
- `IcomReleaseValidator` (Tools/SwiftRigControlTools) and
  `Documentation/HARDWARE_CHECK_v1.2.19.md`: a hardware check of the
  v1.2.16–v1.2.19 changes on the IC-7100 / IC-7600 / IC-9700 (DATA-mode
  set and readback including front-panel changes, AGC, `TIOCEXCL`,
  power-state probe, opt-in PTT), plus rigctld and K2 steps.

### Changed
- CI: the GitHub Pages deploy is its own job, run after the build
  and test job passes. It used to run before the tests, so a Pages
  outage skipped the tests on `main` (runs for
  jjones9527/SwiftRigControl#36 and #37).

### Fixed
- **Elecraft on/off replies are validated.** `getSplit` (`FT`),
  `getTXStatus` / K2 `getPTT` (`TQ`), `getRIT` (`RT`) and `getXIT`
  (`XT`) used to check the prefix only and read anything but `1` as
  off. A reply other than `<cmd>0` / `<cmd>1` now throws
  `RigError.invalidResponse`, matching Hamlib `parse_binary_response`
  (`elecraft.c:594-608`, upstream `ffe227a3` / `900c4d3`).
- **Icom power readback is clamped to 100%.** At full power the
  Xiegu G90 replies `02 5F` instead of `02 55`, which read as 103%.
  Hamlib clamps it in `g90_get_level` (upstream `b61dd14d`); ours
  clamps in the shared parser, which no valid reply ever exceeds.
- **rigctld lines are capped at 4096 bytes.** The server's line buffer
  had no limit, so a client that never sent a newline could grow it
  without bound. Overlong lines are now dropped whole. Prompted by
  Hamlib `c0adbb2` (bounded command parsing).
- **Yaesu newcat monitor commands used the wrong format.**
  `setMonitorGain` / `getMonitorGain` sent `ML0` + level, which is the
  monitor on/off switch; they now send `ML1` + level (bare `ML` on the
  FTDX-9000), per Hamlib `newcat.c:4873-4880` / `5478-5485` and FTX-1
  `ftx1_audio.c:630`. `setFunction(.monitor)` sent `ML01` / `ML00`,
  two digits short; it now sends `ML0001` / `ML0000` (`newcat.c:6254`).
  Affects every `YaesuCATProtocol` radio. Mock-tested only. Found while
  checking Hamlib #2170 (FTX-1 monitor).
- `RigControllerPollingTests.frequencyOnlyEmitsOnChange` no longer
  depends on timing: it stops on the last frequency set instead of
  after two events (failed on `main` after
  jjones9527/SwiftRigControl#38).

## [1.2.19] - 2026-10-08

Icom DATA-mode wire and readback fixes (cross-checked against Hamlib
`rigs/icom/icom.c` and `ic7300.c`); set-command handling for Yaesu newcat
(`rigs/yaesu/newcat.c`) and Elecraft K3/K4/KX (`rigs/kenwood/kenwood.c`);
the IC-F8101 command set, D-STAR mode-list cleanup and Yaesu power on/off.
Shipped in jjones9527/SwiftRigControl#34, #35, #36 and #37. Test count
851 → 894.

**Verification status:** mock-tested only; no hardware was available.
The most useful field checks: DATA-USB set *and read back* on an IC-7300 /
IC-7300MK2 (and read back on the verified IC-7100 / IC-7600 / IC-9700);
frequency and mode changes on any modern Yaesu (FT-991A, FTDX-10, …) and
on a K3 / K4, which should now apply without a one-second stall.

### Fixed

- **Every Yaesu newcat set command waited for an echo the radio never
  sends.**  All 16 radios on `YaesuCATProtocol` (FT-991/991A, FT-710,
  FT-891, FT-450/450D, FT-950, FT-2000, FTDX-10, FTDX-101D/MP,
  FTDX-1200, FTDX-3000, FTDX-5000, FTDX-9000, FTX-1) read one reply after
  almost every set (`FA`, `MD`, `PC`, `FT`, `SV`, levels, RIT…) on the
  belief that "Yaesu radios echo the command back".  They don't, so each
  set should have waited out the 1 s timeout and thrown even though the
  radio applied it, and a `?;` rejection was taken as success.  Set
  commands now follow Hamlib `newcat_set_cmd` (`newcat.c:10911-11095`):
  `FA` / `FB` / `TX` / `MD` / `ST` are written with no read
  (`newcat.c:10966-10973`); every other set is followed by `ID;` (`AI;`
  on the FTDX-9000) and its reply is read; `?;` means busy, so the
  command is resent once, then `RigError.commandFailed`; `N;` throws
  `unsupportedOperation`; unsolicited frames are skipped.
- **Elecraft K3 / K3S / K4 / KX2 / KX3 set commands required an echo
  the radio never sends.**  `setFrequency`, `setMode`, `setPower`,
  `selectVFO`, `setSplit` and the RIT/XIT commands read one reply and
  threw unless it echoed the command ("K3/K4 and newer radios echo SET
  commands"); the level, DSP, antenna, function and VFO-operation sets
  read and discarded one.  Elecraft radios answer set commands with
  nothing, so each should have timed out.  They now go through
  `sendSetCommand`, which follows the set with `ID;` and checks for a
  `?;` / `N;` / `E;` / `O;` rejection, as Hamlib `kenwood_transaction`
  does for every Elecraft model (`kenwood.c:400-443`, `655-700`).  `PS`,
  `RX`, `RU`, `RD` and `K22` stay unverified, as in Hamlib.  The K2
  path (write, then wait 100 ms) is unchanged: it is the behaviour the
  K2 hardware validation ran against; moving it to `ID;` verification
  waits for a hardware re-check.
- **IC-F8101 frequency, mode and PTT used commands the radio doesn't
  implement.**  The IC-F8101 takes them as `0x1A` sub-commands, not the
  amateur `0x05` / `0x06` / `0x1C`: `1A 35` frequency set, `1A 36` mode
  set, `1A 34` mode read, `1A 37` PTT (Hamlib `rigs/icom/icf8101.c`).  New
  public `ICF8101CommandSet` implements them and the catalog uses it; the
  IC-F8101 now advertises DATA-LSB / DATA-USB (LSB-D1 `0x18` / USB-D1
  `0x19`).  Still definition-only.
- **D-STAR radios advertised DATA modes as a stand-in for DV.**  ID-31,
  ID-51, ID-52, ID-4100, ID-5100, IC-92AD, TH-D74 and TH-D75 listed
  `.dataFM` and the IC-R30 `.dataUSB`, none of which their protocols can
  set, so `setMode` threw and the rigctld `\dump_state` mode list
  over-claimed.  Removed; Hamlib models DV as `RIG_MODE_DSTAR`, which
  SwiftRigControl doesn't have.  The ID-4100 / ID-5100 also dropped
  `.usb` (FM/AM mobiles per Hamlib).
- **Yaesu newcat power on/off.**  `setPowerState` wrote `PS` once and
  waited out a reply that never comes.  Now it follows Hamlib
  `newcat_set_powerstat` (`newcat.c:3719-3800`): power-off writes `PS0;`
  and reads nothing; power-on sends `PS1;` twice 1.2 s apart (the first
  only wakes the radio) and polls `FA;` until the radio answers, throwing
  `RigError.timeout` after about 10 s.  Unlike Hamlib it doesn't close
  and reopen the serial port.
- **Rejected tuner commands desynchronised the next transaction**
  (Hamlib upstream `635d11fe`).  `AC` (tuner on/off, `AC002;` tune) is
  now sent once and drained through the `ID;` reply, so a `?;` is
  reported and never left queued, and an accepted tune is never resent.
- **Reading RIT cleared it.**  `getRIT` sent `RC;` to read the offset,
  but `RC` is the clarifier-clear command.  The offset is now read from
  `IF;` as Hamlib `newcat_get_rit` does (`newcat.c:3011-3070`).

- **IC-7300 / IC-7300MK2 `0x26` frame was missing its VFO byte.**  We
  sent `0x26 [mode, data, filter]`; Hamlib sends
  `0x26 [vfo, mode, data, filter]` (`icom.c:2392-2394`), with `0x00`
  for the selected VFO.  DATA-USB/LSB on both radios put the wrong
  bytes on the wire.
- **IC-7300 / IC-7300MK2 couldn't leave a DATA mode.**  Voice modes went
  through `0x06`, which doesn't touch the DATA flag, so DATA-USB → USB
  stayed in DATA-USB.  Every mode now goes through `0x26` with the DATA
  byte set or cleared, as Hamlib does for these radios
  (`x25x26_always = 1`, `ic7300.c:543`, `652`).  If the radio NAKs `0x26`
  (firmware without it), we fall back to `0x06` + `0x1A 0x06` until the
  next `connect()`.
- **DATA modes read back as voice modes on every Icom.**  `getMode`
  sent only `0x04` and treated filter byte `0x00` as DATA, but modern
  Icoms report FIL1-3 there.  It now reads the flag the way Hamlib
  `icom_get_mode` does (`icom.c:2904-2952`): from the `0x26` reply on
  the IC-7300 / MK2, and with `0x1A 0x06` on every other radio that
  has DATA modes, including the verified IC-7100, IC-7600 and IC-9700.
  Apps reading the mode back (WSJT-X, fldigi and JS8Call through the
  rigctld bridge) now see PKTUSB / PKTLSB / PKTFM.
- **IC-7700 sent `0x26` for DATA modes.**  Hamlib switches `0x25` /
  `0x26` off when the IC-7700 opens (`ic7700.c:153-158`).  It now uses
  `0x06` + `0x1A 0x06`.
- **Radios without DATA sub-modes were sent `0x1A 0x06` after every
  mode set.**  The IC-718, IC-703, IC-735, IC-751, IC-756, IC-756PRO,
  IC-910H, IC-820H, IC-970, IC-7400, IC-2730, the ID-series D-STAR
  radios and the IC-R receivers inherited `supportsDataMode = true`.
  Hamlib sets `data_mode_supported` for none of them; they now pass
  `supportsDataMode: false` and get a single `0x06`.
- **`getDataModeIC7600()` always threw `invalidResponse`.**  It expected
  the reply as command `[0x1A, 0x06]`, but `CIVFrame.parse` returns
  `[0x1A]` with `0x06` in the data.

### Added

- `ICF8101CommandSet`, and `CIVCommandSet.parseDataModeFlag(_:)` (default
  `nil`) for radios whose mode codes carry the DATA variant.
- `YaesuCATProtocol.Quirks.verifyCommand` (default `"ID"`) and
  `withVerifyCommand(_:)`; the FTDX-9000 uses `"AI"`.
- `StandardIcomCommandSet.ic7300MK2` (CI-V `0xB6`), now used by the
  IC-7300MK2 definition so it no longer borrows the IC-7300's set.
- `IcomRadioCommandSet.acceptsSelectedVFOModeCommand` and
  `CIVCommandSet.usesSelectedVFOModeCommand`, plus an
  `acceptsSelectedVFOModeCommand:` parameter on
  `StandardIcomCommandSet.init` and a `supportsDataMode:` parameter on
  `IC756CommandSet.init` (both additive, defaulted).
- An internal per-model table of `1A 05` menu numbers for the IC-7300
  and IC-7300MK2 from Hamlib (`ic7300.c:323-354`, `424-430`).  The MK2
  renumbered every one (jjones9527/SwiftRigControl#19), so the first
  menu-setting feature has verified numbers for both.
- `.dataFM` on the IC-7300 (Hamlib `IC7300_ALL_RX_MODES` includes
  PKTFM; the MK2 already listed it).

### Changed

- `0x26` is now opt-in per radio rather than implied by
  `vfoModel: .targetable`.  A custom `StandardIcomCommandSet` built
  with the default `.targetable` model now sets DATA modes with
  `0x06` + `0x1A 0x06` unless it passes
  `acceptsSelectedVFOModeCommand: true`.
- `getMode` on radios with DATA sub-modes costs one extra `0x1A 0x06`
  transaction when the mode is USB, LSB, FM or AM, as in Hamlib.

### Tests

- `ICF8101CommandSetTests` (frequency, mode set/read including D2/D3
  DATA profiles, PTT), `DStarModeCapabilityTests`, and Yaesu power-state
  tests in `YaesuSetCommandTests`.
- `ElecraftSetCommandTests` — K3 sets verified with `ID;`, rejection
  drained, unsolicited frame skipped, `PS` write-only, K2 path unchanged;
  `ElecraftProtocolTests` updated for the `ID;` round trip.
- `YaesuSetCommandTests` — write-only `FA`/`MD`/`TX`/`ST`, `ID;`
  verification (accept, `?;` resend and give-up, `N;`, unsolicited
  frame, timeout), FTDX-9000 `AI;`, `AC` drain without resend, and
  `getRIT` reading `IF;`.  `YaesuCATProtocolTests` /
  `Tier1SafetyFixesTests` updated for the `ID;` round trip.
- `IcomSelectedVFOModeTests` — `0x26` set and read frames on the
  IC-7300 / MK2, NAK fallback and reset on reconnect, IC-7700 DATA path,
  `0x1A 0x06` readback (including one-byte replies and no query for
  CW), `getDataModeIC7600` parsing, MK2 menu-number table, and which
  command sets use `0x26` or `0x1A 0x06`.
- `IcomDataModeTests` / `IcomProtocolTests` updated for the new frames;
  `StandardIcomCommandSetVariantsTests` covers `.ic7300MK2`.

## [1.2.18] - 2026-10-07

The P0 and P1 items from `Documentation/HAMLIB_TRIAGE_2026-10.md`.
Shipped in jjones9527/SwiftRigControl#30, #31 and #32. Test count
817 → 851.

**Verification status:** mock-tested only. No Kenwood, Flex, Lab599,
FT-100 or FT-920 hardware is available; this release ships to gather
field feedback. Additive public API only (`KenwoodModeCommandStyle`,
`KenwoodProtocol.modeStyle`, `YaesuFT100CAT`,
`YaesuFT1000MPCAT.Family`).

### Fixed

- **Every Kenwood-protocol set command waited for a reply the radio
  never sends.**  Real Kenwood radios answer set commands (`FA`, `MD`,
  `PC`, `FT`, `FR`, `RT`, `GT`, `AG`, …) with nothing, but
  `KenwoodProtocol` read a reply after most of them, so on hardware
  each one should have timed out after 1 s and thrown even though the
  radio applied it.  Others (`setFunction`, VFO operations, `IS`, the
  secondary levels) didn't read at all and so never noticed a
  rejection.  All set commands now go through one helper that
  follows the command with `ID;` and reads that reply, exactly as
  Hamlib `kenwood_transaction` does (`kenwood.c:427-443`).  A `?;`,
  `N;`, `E;` or `O;` before the ID reply now throws
  (`kenwood.c:518-600`); unsolicited `FA` / `FB` replies are skipped
  (`kenwood.c:691-696`).  PTT (`TX;` / `RX;`) and power-off (`PS0;`)
  are unchanged.  Affects all 22 radios that use `KenwoodProtocol`:
  Kenwood HF, FlexRadio family and Lab599 TX-500.
- **Kenwood DATA modes sent an invalid command.**  `setMode(.dataUSB)`
  sent `MD13;` and `.dataLSB` sent `MD12;`.  No Kenwood accepts a
  two-digit `MD`, and readback only parsed one character.  DATA
  handling now follows Hamlib per radio, through a new public
  `KenwoodModeCommandStyle` (additive `modeStyle:` init parameter,
  default `.standard`):
  - TS-590S / TS-590SG: `MD<n>;` then `DA1;` / `DA0;`, read back with
    `DA;` (`kenwood.c:2537-2556`, `2670-2727`, `2989-3020`).
  - TS-990S: `OM0<hex>;` for every mode, `C` / `D` / `E` = LSB / USB /
    FM DATA (`ts990s.c:94-120`, `kenwood.c:2631-2653`).
  - TS-890S: `SF<v>;` read-modify-write, mode character at offset 14
    (`kenwood.c:2602-2630`, `2899-2912`).
  - Flex 6000 (SmartSDR): `MD6;` = DIGL, `MD9;` = DIGU, and no RTTY or
    CW-R, per `flex_mode_table` (`flex6xxx.c:58-70`).
  - PowerSDR / Thetis: `ZZMD07;` = DIGU, `ZZMD09;` = DIGL, with the
    whole mode table on `ZZMD` (`powersdr_mode_table`).
  - Everything else (TS-2000, TS-480SAT/HX, TS-870S, TS-850S, TS-570,
    TS-450S, TS-690S, TS-940S, TS-950S/SDX, TX-500, SDR-Console,
    PiHPSDR): DATA modes now throw `RigError.unsupportedOperation`.
    None of these lists `RIG_MODE_PKT*` in its Hamlib caps.
- **Five radios advertised DATA modes they can't select.** Removed
  `.dataUSB` / `.dataLSB` from `supportedModes` on TS-480SAT,
  TS-480HX, TS-2000, SDR-Console and TX-500, so the rigctld
  `\dump_state` mode list and app pickers match what works.

- **FT-100 and FT-920 were driven with the FT-817 protocol at the
  wrong baud rate.**  Both were wired to `YaesuPortableCAT` (mode byte
  first, opcode `0x07`; PTT opcodes `0x08` / `0x88`) at 38400 baud.
  Hamlib `rigs/yaesu/ft100.c` and `ft920.c` use the legacy layout —
  parameters in bytes 0-3, opcode in byte 4, little-endian BCD
  frequency, no ACK — and both radios run at **4800 baud only**, 8-N-2
  (`ft100.c:325-330`, `ft920.c:419-424`).  No mode, PTT or frequency
  command could have worked.
  - FT-100: new `YaesuFT100CAT` — frequency `0x0A`, mode `0x0C` with
    the FT-100 table (DIG = `0x05`, FM = `0x06`, WFM = `0x07`), PTT
    `0x0F`, VFO `0x05` (`ft100.c:210-230`).  Also reads frequency and
    mode from the 32-byte status block (binary × 1.25 Hz,
    `ft100.c:614-800`) and PTT from the flags block
    (`ft100.c:953-972`).  DATA-LSB removed from its `supportedModes`;
    Hamlib maps only PKT-USB to DIG.
  - FT-920: now `YaesuFT1000MPCAT` with a new `family: .ft920` (public,
    additive, default `.ft1000mp`) — same opcodes as the FT-1000MP, but
    DATA-L `0x08`, DATA-U `0x0A`, DATA-F `0x0B` (`ft920.c:109-132`,
    `975-1009`).

### Changed

- **Serial ports are now opened for exclusive access.**
  `IOKitSerialPort.open()` sets `TIOCEXCL` right after opening, as
  Hamlib `serial_open` does since upstream `4b39d3cd`
  (`src/serial.c`). A second program that tries to open the same CAT
  port now gets a clear "the port is in use by another application"
  error instead of silently sharing the line and corrupting both
  programs' traffic.  Failure to set the flag is ignored, as in
  Hamlib.  The lock is released when the port is closed.  Radio
  discovery already treated a port it can't open as "no radio", so it
  now skips ports another app is using rather than probing them.

### Tests

- `IOKitSerialPortExclusiveAccessTests` — on a pty, the kernel accepts
  `TIOCEXCL` and the port reopens after close.  (A pty does not refuse a
  second non-root open, so the "in use" path needs a real USB-serial
  port to observe.)
- `YaesuFT100FT920Tests` — FT-100 and FT-920 wire bytes, mode tables,
  FT-100 status / flags decoding, no-ACK writes, catalog wiring at
  4800 baud, and that every advertised mode is settable.
- `KenwoodModeStyleTests` — `ID;` verification (accept, `?;`, `N;`,
  skipped auto-info), each mode style's wire bytes and readback, the
  catalog's style per radio, and a guard that no radio advertises a
  mode its style can't set.
- `KenwoodProtocolTests` / `Tier1SafetyFixesTests` — updated for the
  set-then-`ID;` sequence; `MD12;` / `MD13;` expectations replaced by
  a test that `.standard` radios reject DATA modes.

## [1.2.17] - 2026-10-07

Outcome of the Hamlib upstream review covering watermark
`0839c031` → `7a556db` (2026-08-17 → 2026-10-03, digests
jjones9527/SwiftRigControl#18, #20–#25). Triage and the prioritized
follow-up plan live in `Documentation/HAMLIB_TRIAGE_2026-10.md`.
Shipped in jjones9527/SwiftRigControl#27 and #28.

**Verification status:** mock-tested only. None of these fixes has
been exercised on real hardware (AGC on IC-7100 / IC-7600 / IC-9700
and DATA-USB on FT-817 / FT-857 are the open checks). Field reports
welcome.

### Fixed

- **rigctld bridge rejected every frequency sent by Hamlib's own
  NET rigctl client.**  netrigctl formats frequencies with
  `"%"FREQFMT` = `"%lf"` (`include/hamlib/rig.h:505-514`,
  `rigs/dummy/netrigctl.c:1091-1095`), so WSJT-X / fldigi / JS8Call
  configured as "Hamlib NET rigctl" send `F 14074000.000000`.  Our
  parser used `UInt64(token)` and answered `RPRT -1`.  New
  `RigctldDecimal` mirrors Hamlib's canonical decimal grammar
  (`src/rigctl_protocol.c:25-90`, tightened upstream in `14f24827`):
  `F` / `I` / `\set_freq` / `\set_split_freq` / `2` / `\power2mW`
  accept integer or decimal hertz (rounded to the nearest Hz), and
  level values accept a decimal comma (`0,5`) like Hamlib's
  `RIGCTL_DECIMAL_DOT_OR_COMMA` policy.
- **A malformed rigctld client could crash the host app.**
  `L AF nan`, `L RF 1e300`, `\set_level MICGAIN inf`, or
  `2 1e300 14074000 USB` reached `Int(Double)` with a non-finite or
  out-of-range value, which traps in Swift.  Non-finite tokens are
  now rejected with `RPRT -1` (Hamlib: "require complete finite
  numeric tokens"), level values are clamped to 0.0…1.0 before
  scaling, and `power2mW` rejects power outside 0.0…1.0 exactly as
  Hamlib `rig_power2mW` does.
- **FT-817 / FT-818 / FT-857(D) / FT-897(D) / mcHF: DATA-USB and
  DATA-LSB selected FM packet.**  `YaesuPortableCAT` sent the PKT
  selector `0x0C` for `.dataUSB` / `.dataLSB`; on these radios PKT
  is FM packet.  Hamlib routes `RIG_MODE_PKTUSB` / `PKTLSB` to the
  DIG selector `0x0A` (`rigs/yaesu/ft817.c:1547-1598`,
  `ft857.c:1205-1250`) and only `PKTFM` to `0x0C`.  Fixed; readback
  now reports `0x0C` as `.dataFM` (`ft817.c:981-983`).  The USB/LSB
  sideband of DIG follows the radio's DIG MODE menu — Hamlib's
  EEPROM write to force it (upstream `65ce74ca`) is not ported yet.
- **Icom `setAGC` / `getAGC` used the wrong wire bytes and threw on
  most radios.**  The unified AGC path sent Hamlib's `RIG_AGC_*`
  enum values (`FAST=2`, `MEDIUM=5`) instead of each radio's CI-V
  byte (`FAST=1`, `MID=2`, `SLOW=3` on most models), so `.fast`
  selected MID and `.medium` was NAKed; a radio in FAST could not be
  read back.  IC-7300 / IC-7610 / IC-7851 / IC-7800 / IC-7700 /
  IC-705 were routed into IC-7600- or IC-7100-only helpers and threw
  `unsupportedOperation`.  Now table-driven from each model's Hamlib
  `agc_levels` (`ic7600.c:161`, `ic7300.c:454/563/670/726`,
  `ic7200.c:106`, `ic7410.c:102` — reversed order, `ic785x.c:156`,
  etc.), adding IC-7000 / IC-7200 / IC-7410 / IC-7300MK2 / IC-7760 /
  Xiegu G90.
- **Xiegu G90 default CI-V address `0xA4` → `0x88`.**  Hamlib
  upstream `5ac54e5b` moved `g90_priv_caps` to `0x88` ("stock G90
  … default CI-V 0x88", some units also answer `0x70` / `0xA4`).
  Same enumeration-fails-silently class as the v1.2.15 IC-7300MK2
  fix.  Users whose G90 is set to `0xA4` can keep it with
  `RadioDefinition.Xiegu.g90.withCivAddress(0xA4)`.

### Tests

- `RigctldDecimalParsingTests` — grammar, rounding, non-finite
  rejection, parser wiring for `F` / `I` / `\set_freq` / `2`, and
  handler no-trap cases.
- `IcomAGCWireTests` — wire bytes for IC-9700 / IC-7300, IC-7600
  OFF rejection, readback, reversed IC-7410 table, and a guard that
  no table emits `RIG_AGC_*` enum values.
- `YaesuPortableCATTests` — DIG vs PKT selector and readback.
- `IcomCIVAddressHamlibParityTests` — G90 expectation moved to `0x88`.

Test count 793 → 817, zero regressions.

### CI / Documentation

- **`main` CI unblocked.** `Scripts/check-public-docs.py` had been
  failing on 16 undocumented public symbols (transport
  `setDTR` / `setRTS` / `readExact`, `RadioDefinition.SerialDefaults`
  init, `StandardIcomCommandSet.supportsDataMode`, and the
  `THFamilyCAT` / `TMFamilyCAT` / `YaesuCATProtocol.Quirks` /
  `YaesuFT1000MPCAT` / `YaesuFT847CAT` inits). Because that step runs
  first, nothing after it — build, DocC, tests — had run on any
  `main` push since v1.2.0 (2026-07-25); v1.2.0 through v1.2.16
  shipped without CI test coverage. All 817 tests pass now.
  All 16 now carry DocC comments.
- **Four broken DocC symbol links fixed** (pre-existing, previously
  masked): two pointed at internal symbols
  (`TenTecLegacyProtocol.tuningFactors`,
  `YaesuBinaryFrame.encodeBCDLittleEndian8`) and two were
  under-qualified (`setIFFilter`, `SerialTransport/readExact`).

## [1.2.16] - 2026-08-21

### Fixed

- **`IcomCIVProtocol.receiveFrame` now skips unsolicited async
  broadcasts.**  macwinlink-releases#66 (v1.2.15 field-test
  followup, MacWinlink beta40 rc1 on IC-7100 via Direwolf 1.8.1):
  every PTT toggle still logged a Hamlib error even though
  v1.2.15 corrected the RPRT wire encoding:

      *1:rig.c(3679):rig_set_ptt returning(-9)
      Command rejected by the rig

  The v1.2.15 fix realigned `.rejected` from `-10` to `-9` (its
  canonical `RIG_ERJCTED` value), so the "arg truncated" wording
  is gone — but the underlying `.rejected` throw itself was
  unchanged.  Root cause: **the IC-7100 (and any Icom in
  transceive mode) sends unsolicited async broadcasts on the
  same CI-V bus used for CAT command replies** — frequency
  change, mode change, spectrum-scope data.  When one of those
  frames arrived between our `sendFrame` and the ACK read,
  `receiveFrame` returned it to the caller.  `setPTT` then saw
  `isAck == false` and threw `RigError.commandFailed` even
  though the CAT write itself succeeded and the radio keyed.

  Hamlib solved this exact bug two ways, both cited in the fix:

  1. **IC-7100-specific pre-transaction flush.**  Hamlib
     `rigs/icom/frame.c:158-165` flushes the input buffer
     before every command on the IC-7100 with a comment noting
     "The IC7100 cannot separate the CI-V port from the USB
     CI-V".  We add a `requiresPreTransactionFlush` opt-in flag
     on `CIVCommandSet`, defaulted `false`, overridden `true`
     on `IC7100CommandSet` (which is shared with the IC-705).
     `IcomCIVProtocol.sendFrame` honors the flag before every
     write.
  2. **General async-frame skip in the receive loop.**  Hamlib
     `rigs/icom/frame.c:216-236` checks `icom_is_async_frame`
     and does `goto again1` — read another frame.
     `IcomCIVProtocol.receiveFrame` now loops (bounded by
     `asyncFrameSkipBudget = 8`), skipping any frame that is an
     echo of our own command OR a broadcast (`to = 0x00`) OR
     spectrum-scope data (`to = 0xE0` + `cmd = 0x27` +
     `sub = 0x00`) — matching Hamlib's classification at
     `rigs/icom/icom.c:9253-9265`.

  Silently fixes the same class of race for `setMode`,
  `setFrequency`, `selectVFO`, `setPower`, and every other
  set-then-ACK CAT dispatch — they share the same
  `receiveFrame` code path.  Applies Icom-family-wide (the
  async-skip is universal; the flush is IC-7100-specific per
  Hamlib's own scoping).

  New public API surface on `CIVFrame`: `broadcastAddress`
  const, `isAsyncBroadcast`, `isSpectrumScopeData`,
  `isUnsolicitedAsync` computed properties.  These make the
  Hamlib async classification part of the CI-V frame's own
  vocabulary so future callers can classify without
  reimplementing the check.

  Also promotes `CIVCommandSet.requiresPreTransactionFlush`
  from a protocol-extension default to a full protocol
  requirement — a pre-release test caught that a pure
  extension default doesn't dispatch dynamically through the
  `any CIVCommandSet` existential, silently defeating the
  IC-7100 override.  The `IcomRadioCommandSet` sub-protocol
  also declares it explicitly so both authorities agree.

### Tests

- 7 new tests in
  `Tests/RigControlTests/ProtocolTests/IcomAsyncFrameSkipTests.swift`
  lock the receive-loop async skip against every scenario
  Hamlib guards: transceive frequency broadcast, transceive
  mode broadcast, spectrum-scope data broadcast, stacks of
  multiple async frames in a row, and PTT-off (which shows the
  same symptom pre-fix).  Each asserts that `setPTT`
  completes without throwing when a scripted transport
  delivers `[echo, async-frame(s), ACK]` on an IC-7100.  The
  baseline "no async frames" happy path is also covered so a
  future refactor that breaks the simple case is caught.
- 4 new tests in `IC7100PreTransactionFlushTests` lock the
  `requiresPreTransactionFlush` behavior matrix: IC-7100 opts
  in, IC-705 (same command set) opts in, IC-7300 / IC-7610 /
  IC-7600 / IC-9700 all opt OUT (Hamlib scopes the flush to
  IC-7100 only — enabling it globally would break async
  transceive support for the rest of the family).
- 1 new test locks the operation ordering on the IC-7100:
  `setPTT` produces `[.flush, .write(pttFrame)]` on the
  transport, in that order.  Any future edit that bypasses
  the flush or reorders it fails here.

Test count 782 → 793, zero regressions.

## [1.2.15] - 2026-08-20

### Fixed

- **`RigctldProtocol.ReturnCode` raw values now match Hamlib's
  canonical `rig_errcode_e` numbering
  (`hamlib/include/hamlib/rig.h`).**  macwinlink-releases#66
  (v1.2.14 field report, MacWinlink beta38 candidate on IC-7100
  via Direwolf 1.8.1): every PTT toggle logged

      *1:rig.c(3679):rig_set_ptt returning(-10)
      Command performed, but arg truncated, result not guaranteed

  in Direwolf's log even though the radio keyed and unkeyed
  correctly and Winlink Packet sessions completed cleanly.

  Root cause: our `ReturnCode` enum had a
  SwiftRigControl-invented `.communicationError = -5` wedged
  between `.notImplemented = -4` and `.timeout`, shifting every
  subsequent raw value by one relative to Hamlib.  Our
  `.rejected = -10` was therefore being decoded by Hamlib's
  client-side `netrigctl_transaction` as `RIG_ETRUNC`
  ("Command performed, but arg truncated") — hence the exact
  wording in Direwolf's log — instead of `RIG_ERJCTED`
  ("Command rejected by the rig"), which is `RIG_ETRUNC - 1 = 9`.

  The v1.2.14 `LineBuffer` fix eliminated the *transport-layer*
  reasons `setPTT` was throwing (fragmented / coalesced TCP
  reads), but any code path that legitimately maps to
  `.rejected` was still emitting the wrong wire code because
  the enum value itself was off by one.

  Fix: realign every `ReturnCode` raw value with Hamlib's
  `rig_errcode_e`.  Concretely:

  | Case                | Was  | Now  | Hamlib symbol    |
  |---------------------|------|------|------------------|
  | `.timeout`          | `-6` | `-5` | `RIG_ETIMEOUT`   |
  | `.ioError`          | `-7` | `-6` | `RIG_EIO`        |
  | `.internalError`    | `-8` | `-7` | `RIG_EINTERNAL`  |
  | `.protocolError`    | `-9` | `-8` | `RIG_EPROTO`     |
  | `.rejected`         | `-10`| `-9` | `RIG_ERJCTED`    |
  | `.notSupported`     | `-12`| `-11`| `RIG_ENAVAIL`    |
  | `.vfoNotTargetable` | `-13`| `-12`| `RIG_ENTARGET`   |

  `.communicationError = -5` (SwiftRigControl-invented, collided
  with `RIG_ETIMEOUT`) is removed; its two callers
  (`RigError.notConnected`, `RigError.serialPortError`) map to
  `.ioError` now, which is the closest Hamlib equivalent.

  Two new cases surface Hamlib codes we didn't previously name:
  `.argTruncated = -10` (`RIG_ETRUNC`) and `.busError = -13`
  (`RIG_BUSERROR`) / `.busBusy = -14` (`RIG_BUSBUSY`).
  SwiftRigControl does not intentionally emit `.argTruncated`;
  the case exists so external decoders classify a `-10` wire
  code correctly.  This also documents the collision the
  pre-v1.2.15 `.rejected = -10` was hitting.

  Cross-checked against `hamlib/include/hamlib/rig.h`
  `enum rig_errcode_e` (upstream watermark 7bbde194b4c8).

- **IC-7300 mk2 CI-V default address corrected from `0x94` to
  `0xB6`.**  Icom shipped the IC-7300 mk2 with a *new* CI-V
  default (Hamlib `icom.c:585`) specifically so a mk2 and an
  IC-7300 can coexist on the same CI-V bus without collision.
  SwiftRigControl v1.1.3–v1.2.14 assumed the mk2 shared the
  IC-7300's `0x94` — on a factory-default mk2 those releases
  addressed nothing and enumeration silently failed (frames go
  out, no response ever comes back, user assumes broken cable
  or wrong port).  This is a bug class historically painful in
  other amateur-radio rig-control apps due to the IC-7300 →
  mk2 CI-V divergence.

- **IC-7300 mk2 frequency coverage extended from 30 kHz–54 MHz
  to 30 kHz–74.8 MHz, and 4m TX band (70–70.5 MHz) added.**
  Matches Hamlib `ic7300.c:1309-1322` (`rx_range_list1` /
  `tx_range_list1` on the mk2, byte-identical to the base
  IC-7300 caps).  Pre-v1.2.15 caps were cloned from IC-7760
  (an HF+6m-only flagship), which is why 4m and upper-VHF RX
  were missing.  4m TX is ITU-Region-1-only in practice; the
  radio's own band-select UI gates real TX per region — the
  library models the wire-level range because Hamlib does.

- **IC-7760 CI-V default address corrected from `0xB0` to
  `0xB2`.**  Surfaced by the new Icom address drift test
  (below).  Hamlib `icom.c:588` and `ic7760.c:126` both say
  `0xB2`; SwiftRigControl had `0xB0`.  Same enumeration-fails-
  silently symptom on a factory-default IC-7760 as the mk2 bug
  above.

### Tests

- 20 new tests in
  `Tests/RigControlTests/ProtocolTests/RigctldReturnCodeHamlibParityTests.swift`
  lock every `ReturnCode` raw value against its Hamlib
  `rig_errcode_e` counterpart, plus explicit wire-format
  assertions for the exact bug from the field
  (`.rejected` must format as `RPRT -9\n`, `.timeout` as
  `RPRT -5\n`, etc.).  Any future edit that re-shifts a value
  or reintroduces `.communicationError = -5` fails the suite.
- `RigctldResponseRPRTTests.errorResponsesEmitRPRTWithNonZeroCode`
  updated: `.notSupported` now `RPRT -11\n`, not `RPRT -12\n`.
- **58 new tests** in
  `Tests/RigControlTests/UnitTests/IcomCIVAddressHamlibParityTests.swift`
  lock every `IcomRadioModel` case's `defaultCIVAddress`
  against Hamlib's authoritative source: 43 against the
  `icom_addr_list[]` table (`icom.c:518-595`), 14 against the
  per-model `priv_caps` defaults in each `<model>.c` file, and
  1 completeness check that fails if a new `IcomRadioModel`
  case is added without a corresponding parity entry.  Catches
  the class of bug that produced the IC-7300 mk2 and IC-7760
  address mismatches.  Cross-checked against Hamlib watermark
  7bbde194b4c8.

Test count 759 → 782, zero regressions.

## [1.2.14] - 2026-08-14

### Fixed

- **`ClientSession.receiveLine()` no longer drops bytes across
  TCP receive boundaries.**  The prior implementation had two
  latent bugs the v1.2.12/1.2.13 fixes brought within reach of
  Direwolf's rapid PTT-toggle pattern during MacWinlink Packet
  sessions (macwinlink-releases#54 second followup, MBA beta38
  Air testing).  Complete Winlink Packet sessions succeeded on
  IC-7100 (SABM → UA → I-frames → RR → DISC through both
  VE3AVP-10 and VE3SMF-10, full B2F login to CMS), but every
  single PTT toggle logged a Hamlib error:

      *1:rig_set_ptt returning(-9) Command rejected by the rig     (T VFOA 0)
      *1:rig_set_ptt returning(-10) Command performed, but arg truncated  (T VFOA 1)

  The radio keyed correctly every time and Hamlib's `-9` /
  `-10` are warnings, so sessions functioned — but the log
  noise was distracting and any strict Hamlib client would
  abort.

  Root cause: `receiveLine()` handled two TCP realities wrong:

  1. **Coalescing**: when TCP delivered `T VFOA 1\nT VFOA 0\n`
     (18 bytes) in a single `NWConnection.receive()`, the code
     extracted the first line and *discarded* everything after
     the newline.  The next `receive()` returned bytes from a
     completely different command from the client, but our
     state machine thought they were part of the first
     unfinished-line hole it had opened.
  2. **Fragmentation**: when TCP delivered `T VFOA` in one
     chunk and ` 1\n` in the next, the first chunk was
     dropped entirely (`receiveLine` returned `""` and threw
     away the 6 partial bytes).  The second chunk was then
     parsed alone as ` 1` → parser rejection → `RPRT -1\n`
     (8 bytes) on the wire, which is exactly what Direwolf's
     Hamlib mapped to `-9 Command rejected`.  The `T VFOA 1`
     case produced the `-10 arg truncated` variant through a
     symmetric fragmentation timing.

  Fix introduces a `LineBuffer` value type that holds
  unconsumed bytes across `receive()` calls.  `receiveLine()`
  now: (1) checks the buffer for a complete `\n`-terminated
  line first, returning immediately if found; (2) if not,
  reads one chunk off the socket, appends to the buffer,
  loops.  Pipelined commands are consumed in order without
  loss; fragmented commands reassemble across arbitrarily many
  chunks (worst case: one byte at a time still works).

  Zero API change — `LineBuffer` is module-internal, exposed
  only for test visibility.  `receiveLine()`'s public shape
  (an `async throws` returning `String`) is identical to
  v1.2.13.

### Tests

- 9 new tests in
  `Tests/RigControlTests/UnitTests/LineBufferTests.swift` lock
  the buffer invariants: coalesced input emits lines in order,
  trailing partial lines stay buffered, fragmented lines
  reassemble across two-many-appends including a worst-case
  one-byte-at-a-time reassembly, empty inputs are no-ops, and
  a "Direwolf PTT storm" combined case exercises three
  toggles coalesced into one chunk followed by two toggles
  each fragmented mid-VFO and mid-argument.
- 10 new tests in
  `Tests/RigControlTests/ProtocolTests/RigctldSetPTTWireBytesTests.swift`
  independently confirm the handler + formatter pipeline
  produces exactly `RPRT 0\n` (7 bytes) for `T 0`, `T 1`,
  `T VFOA 0`, `T VFOA 1`, `F ...`, `F VFOA ...`, `M ...`,
  `M VFOA ...`, `S ...`, `S VFOA ...` — pinning the handler
  side so any future regression is unambiguously the transport
  layer, not the response formatter.

Test count 740 → 759, zero regressions.

## [1.2.13] - 2026-08-14

### Fixed

- **`RigctldCommandParser` now accepts the extended
  `<cmd> <vfo> <args...>` syntax** that netrigctl clients emit
  when `vfo_opt=1`.  Hamlib's netrigctl backend auto-enables
  `vfo_opt` when the server's `\dump_state` payload advertises
  more than one VFO — which v1.2.12 does for every
  `hasVFOB: true` radio, so any dual-VFO radio (IC-7100, IC-7300,
  IC-7610, IC-9700, etc.) tripped over this on the very next
  command after the handshake.  Direwolf's `PTT RIG 2` path (added
  by MacWinlink 1.0.0-beta37 for ARSFI#343) was the specific
  caller flagged: it sent `T VFOA 1\n`, our parser tried
  `Int("VFOA")` at the PTT arg position, threw `.invalidParameter`
  → `RPRT -1`, and Direwolf logged
  `rig_set_ptt returning(-1) Invalid parameter` and gave up on
  PTT for the session (macwinlink-releases#54 followup).

  Fix adds a `stripLeadingVFO(_:)` helper keyed on Hamlib's
  canonical VFO name table (`src/misc.c:616`) — `VFOA`, `VFOB`,
  `VFOC`, `currVFO`, `VFO`, `MEM`, `Main`/`MainA`/`MainB`/`MainC`,
  `Sub`/`SubA`/`SubB`/`SubC`, `TX`, `RX`, `None`, `otherVFO`,
  `AllVFOs`, case-sensitive.  Called at the top of every parser
  case whose Hamlib command-table entry does not carry
  `ARG_NOVFO` (F/f, M/m, I/i, X/x, S/s, L/l, U/u, T/t, Y/y and
  their `\set_*`/`\get_*` long forms).  `V`/`v` (`set_vfo`,
  `get_vfo`) are exempt — VFO is the semantic argument there.
  `G` (`vfo_op`), `g` (`scan`), `b` (`send_morse`), and the
  dump/probe families are `ARG_NOVFO` and unchanged.

  Deliberately excludes the `"1"` gpredict alias from Hamlib's
  vfo_str table.  That alias exists only for `set_vfo 1` (a `V`
  command, exempt from stripping); including it here would
  mis-classify the `1` in bare `T 1` / `S 1` as a VFO prefix and
  break every non-vfo-opt client.  Real Hamlib rigctld filters
  non-alpha VFO tokens out earlier
  (`tests/rigctl_parse.c:1442`), so declining `"1"` here matches
  real rigctld's effective behavior on the affected commands.

  The stripped VFO is discarded — SwiftRigControl's `RigController`
  operates on a single active VFO — but the wire syntax is now
  accepted.  A future v1.3 could plumb the VFO through as an
  optional field on the affected `RigctldCommand` cases.

### Tests

- 27 new tests in
  `Tests/RigControlTests/UnitTests/RigctldParserVFOPrefixTests.swift`
  lock the extended syntax matrix: bare + VFO-prefixed forms of
  `T`, `F`, `M`, `S`, `L`, `U`, `f`, `t`, plus the long-form
  `\set_ptt VFOA 1` / `\set_freq VFOB 7100000` /
  `\set_mode VFOA USB 2400` variants.  Regression coverage for
  `G VFOA` (must reach `.vfoOp` — `vfo_op` is `ARG_NOVFO`) and
  `V VFOA` (must reach `.setVFO` — the VFO *is* the argument).
  Case-sensitivity guarded by `T Main 1` (accepted, mixed case
  per Hamlib) and `T main 1` (rejected — lowercase not in
  canonical table).  Test count 713 → 740, zero regressions.

## [1.2.12] - 2026-08-14

### Fixed

- **`RigctldCommandHandler.dumpState()` now emits the full canonical
  Hamlib `\dump_state` payload** so third-party clients using
  Hamlib's netrigctl backend (`-m 2`) can complete
  `netrigctl_open()` without a `-8 Protocol error`.  Direwolf's
  `PTT RIG 2` path (added by MacWinlink 1.0.0-beta37 for ARSFI#343)
  points netrigctl at MacWinlink's embedded `RigControlServer`
  instead of the Helper's separately-spawned `rigctld` process;
  our previous 6-line output (protocol version, model, ITU region,
  one frequency range, one 7-zero terminator, VFO list) bailed
  netrigctl's positional `num_sscanf` parser on the very next
  read.  Fix expands the payload to the full sequence Hamlib
  `tests/rigctl_parse.c:4685` emits: RX ranges + terminator, TX
  ranges + terminator (respecting `DetailedFrequencyRange.canTransmit`
  when set, falling through to RX ranges otherwise), tuning-step
  list + terminator, filter-width list + terminator, four scalar
  limits (`max_rit` / `max_xit` / `max_ifshift` / `announces`),
  preamp + attenuator lists, the six `has_get/set_func/level/parm`
  bitmask lines, and the protocol-1 `setting=value` extension
  block closed by a `done\n` line.  Where our capability model
  doesn't carry the per-radio detail Hamlib's `rig_state` struct
  does (per-mode filters, per-mode tuning steps, RIT/XIT lever
  limits), the payload emits conservative all-modes defaults that
  netrigctl accepts without asserting capabilities we don't have.
  Reported from MacWinlink beta37 field testing
  ([jjones9527/macwinlink-releases#54](https://github.com/jjones9527/macwinlink-releases/issues/54)).
- **`RigctldResponse.formatDefault()` gains a `suppressRPRTTrailer`
  path** so `\dump_state` (and `\dump_caps`) can omit the trailing
  `RPRT 0\n` line without regressing the v1.2.9 fix for every other
  command.  Real Hamlib rigctld gates the RPRT trailer on
  `!(cmd_entry->flags & ARG_OUT)` (`rigctl_parse.c:1921`); both
  `dump_state` (0x8f) and `dump_caps` ('1') carry `ARG_OUT`, so
  real rigctld does not emit RPRT after either.  Emitting RPRT
  after `\dump_state` orphans a line in the socket buffer that
  becomes the response to the very next command — subtly worse
  than the `-8` failure that first surfaced the bug.

### Tests

- Thirteen new tests in
  `Tests/RigControlTests/ProtocolTests/RigctldDumpStateTests.swift`
  lock the netrigctl-parseable wire format: preamble ordering,
  presence of both range terminators, TS/filter terminators,
  seven-field range lines, two-field TS/filter lines, six
  bitmask lines, `done` sentinel, and a full round-trip that
  drives our output through the same field-by-field consumption
  loop netrigctl_open uses.  Also verifies
  `DetailedFrequencyRange.canTransmit=false` bands are filtered
  out of TX ranges (RX-above-30-MHz HF radios) and that the
  formatted wire bytes start with `1\n2\n0\n` and end with
  `done\n` — no leftover `RPRT 0\n` trailer.  Test count 700 →
  713.

## [1.2.11] - 2026-08-13

### Fixed

- **`YaesuPortableCAT` now flushes the serial input buffer before
  every command write** (`setFrequency`, `setMode`, `setPTT`,
  `sendStatusCommand`).  The FT-817-family binary CAT has no
  framing, no checksum, and no way to distinguish a delayed byte
  from a valid response.  If a previous set-command's `ACK` byte
  arrived after our `responseTimeout` (say the OS scheduler stalled
  ~1.1s and we gave up at 1.0s), the late byte stayed queued in the
  OS serial input buffer.  The next `readExact` on the following
  command read that stale byte first, off-by-one-decoded the
  response, and threw `.invalidResponse` — the *"Command Failed:
  Received invalid response from radio"* symptom that surfaced as
  [macwinlink-releases#49](https://github.com/jjones9527/macwinlink-releases/issues/49)
  (FT-857 on beta32/33 with same hardware working reliably via
  rigctld).  Matches Hamlib's `rig_flush(rp)` pattern in
  `rigs/yaesu/ft817.c` lines 793 and 1422.  Affects all radios
  routed through `YaesuPortableCAT`: FT-817 / FT-818 / FT-857 /
  FT-857D / FT-897 / FT-897D / FT-100 / FT-920.  Regression tests
  in `YaesuPortableCATTests` lock the flush-before-every-write
  invariant per operation, plus a consecutive-command test that
  guards against future refactors reverting the fix.
  `MockTransport` gains a `recordedOperations` log so tests can
  assert wire-level ordering (`.flush` vs `.write(data)`).

## [1.2.10] - 2026-08-12

### Fixed

- **`IcomCIVProtocol.getPowerState()` now dispatches through
  `getFrequency(vfo: .a)` rather than sending a bare `0x03 0xFD`
  frame.** Previously the power-state probe skipped the
  per-radio VFO-selection dance, which meant that on
  `.currentOnly` and `.mainSub*` radios that set
  `requiresVFOSelection: true` (IC-9700, IC-7600, IC-7610,
  IC-7100, IC-705, IC-7300) the probe could silently mis-fire
  before the radio was in the expected VFO state.  Fix routes
  the probe through the full `getFrequency` code path so the
  same VFO-selection logic that governs every other read
  applies to the power-state check as well — matching Hamlib
  `icom_get_powerstat` (`icom.c:8271`) which invokes
  `rig_get_freq(rig, RIG_VFO_A, &freq)`.  Reported from
  MacWinlink beta35-rc1 Air testing where `\get_powerstat`
  against an IC-9700 was returning `RPRT -1`
  (jjones9527/SwiftRigControl#14).

### Tests

- Six new tests in
  `Tests/RigControlTests/ProtocolTests/RigctldPowerStatTests.swift`
  lock the `\get_powerstat` / `\set_powerstat` end-to-end
  dispatch through `RigctldCommandHandler` on an IC-9700 built
  against `MockSerialTransport`.  Covers: successful
  frequency-probe response returning `"1\nRPRT 0\n"`, timeout
  returning `"0\nRPRT 0\n"`, `\set_powerstat 0` /
  `\set_powerstat 1` emitting the correct CI-V `0x18 0x00` /
  `0x18 0x01` frame, and parser routing for the
  backslash-prefixed long forms.

Test count 689 → 695.  Zero regressions.

## [1.2.9] - 2026-08-12

### Fixed

- **`RigctldResponse.formatDefault()` now always emits the
  `RPRT <n>\n` trailer.**  Previously the default protocol
  omitted the trailer for successful responses, returning just
  the data (or a bare `\n` for `set_*` commands with no data
  payload).  Real Hamlib `rigctld` always terminates
  default-protocol responses with `RPRT <n>\n`; the missing
  trailer caused Hamlib's client-side `netrigctl` parser to
  report `-5 Communication timed out` after Direwolf 1.8.1's
  `PTT RIG 2` mode issued `T 0` / `T 1` PTT commands
  (jjones9527/SwiftRigControl#15). The radio still keyed
  correctly (SwiftRigControl executes `setPTT` before
  formatting the response), but every PTT event added ~1 s of
  stall and cluttered Direwolf's log with false failures.
  Fixed wire matrix: `T 0 → RPRT 0\n`, `T 1 → RPRT 0\n`,
  `F <hz> → RPRT 0\n`, `M USB 2400 → RPRT 0\n`,
  `f → <hz>\nRPRT 0\n`, `m → USB\n2400\nRPRT 0\n`,
  `t → 0\nRPRT 0\n`.  Discovered during MacWinlink beta35-rc4
  Air testing (Part G RF baseline).

### Tests

- 10 new tests in
  `Tests/RigControlTests/ProtocolTests/RigctldResponseRPRTTests.swift`
  lock the wire format for the full default-protocol response
  matrix.  One existing test in `RigctldHandlerTests` updated
  for the added trailer token count on the `get_antenna`
  default-format check.

Test count 679 → 689.  Zero regressions.

## [1.2.8] - 2026-08-01

### Fixed

- **`YaesuPortableCAT` mode-selector: DATA-FM now maps to the
  PKT selector.** Prior to this release `modeSelector(for:)` in
  `Sources/RigControl/Protocols/Yaesu/YaesuPortableCAT.swift`
  extended only `.dataUSB` and `.dataLSB` to selector `0x0C`
  (PKT); `.dataFM` fell into the switch's `default` branch and
  threw `RigError.unsupportedOperation`. Reported from a
  MacWinlink beta31 field trial on an FT-857 attempting to
  connect to a VARA-FM gateway
  (jjones9527/macwinlink-releases#27): the gateway-connect
  path failed with "Radio tuning failed: Command failed:
  Operation 'Mode DATA-FM not supported by FT-817-family
  CAT' is not supported by this radio."

  Per Hamlib `rigs/yaesu/ft817.c:1624-1625`, `RIG_MODE_PKTFM`
  routes through `FT817_NATIVE_CAT_SET_MODE_PKT` — the same
  selector byte (`0x0C`) as `PKTUSB` / `PKTLSB` at
  `ft817.c:1547-1548`. The FT-817 family's CAT protocol has
  exactly one PKT selector; the radio's current RF band +
  data-jack routing (front-panel menu) determines whether PKT
  means data-over-USB, data-over-LSB, or data-over-FM. Fix:
  extend the existing `.dataUSB, .dataLSB` case to
  `.dataUSB, .dataLSB, .dataFM`.

  Scope: `YaesuPortableCAT` drives the FT-817, FT-818, FT-857,
  FT-857D, FT-897, FT-897D, FT-100, FT-920, and mcHF QRP. All
  of these ship with the same one-byte PKT selector semantics
  per Hamlib; the fix applies uniformly across the family. The
  inverse `mode(fromSelector:narrow:)` still collapses `0x0C`
  back to `.dataUSB` — the round-trip is lossy in that
  direction, a pre-existing property intentionally not
  changed in this release; the docstring now flags it.

### Tests

- `modeSelectorMapsDataFMToPKT` — asserts
  `modeSelector(for: .dataFM)` returns `0x0C`.
- `modeSelectorMapsAllThreeDataModesToPKT` — parameterised over
  `.dataUSB`, `.dataLSB`, `.dataFM`; asserts all three return
  `0x0C`. Regression net against any future accidental split-
  out of one mode.

Test count 681 → 683. Zero regressions.

## [1.2.7] - 2026-08-01

### Changed

- **Category D `.targetable` → `.currentOnly` reclassification.**
  Six `StandardIcomCommandSet` variants (IC-R8600, IC-R75,
  IC-R9500, IC-R20, IC-92AD, ID-1) were shipped as
  `.targetable` in v1.2.6 and earlier but are non-targetable
  in Hamlib (`.targetable_vfo = 0` on each backend). Corrected
  to `.currentOnly` in this release. **This is Hamlib-parity
  hygiene, not a user-visible bug fix** — the code paths that
  actually diverge between `.targetable` and `.currentOnly`
  (`supportsTargetableMode` → `0x26` DATA-mode opcode) are
  unreachable on these radios because none of them supports
  the `PKTUSB` / `PKTLSB` modes SwiftRigControl models as
  `.dataUSB` / `.dataLSB`. VFO-select wire bytes remain
  identical.

  Real benefit of the change: `supportsTargetableMode` and
  `requiresDataModeSubCommand` computed properties now
  correctly return `false` for these six variants — matching
  Hamlib and eliminating a stale claim that these radios
  understood the `0x26` opcode.

### Documentation

- **VFO audit — IC-7610 / IC-7600 / IC-7800 / IC-7851 item
  closed.** Deep-dive against the IC-7600 CI-V manual and
  Hamlib `icom.c:10034` / `icom.c:3078-3097` established that
  the initial audit's "Category B mismatch" label for these
  four flagships was a misdiagnosis. The IC-7600 CI-V command
  `07` (Select VFO mode) has no `07 00` / `07 01` payload —
  these radios do not have "VFO A" / "VFO B" as a wire concept;
  the VFO domain per Hamlib is Main/Sub only. Our shipped
  `.mainSub` model is wire-correct, and its `.a` → Main /
  `.b` → Sub fallback matches exactly what Hamlib's own
  `icom_set_vfo` sends. Contest apps (WSJT-X, N1MM, DXLog)
  driving these radios via rigctld already rely on this
  convention. `Documentation/VFO_MODEL_AUDIT.md` updated
  with the manual + Hamlib source evidence; category legend
  and per-radio table rows re-categorized as Category A.
  **No code change required.**
- A future `0x25`/`0x26` targetable-frequency optimization is
  worth pursuing for these four radios but is a **feature**,
  not a fix. It needs a hardware validator run against a real
  IC-7610 or IC-7600 before shipping because Hamlib itself
  special-cases IC-7800 for firmware inconsistency
  (`icom.c:2667`). Tracked as a v1.3.0-or-later item.
- **VFO audit — Category D item closed.** All six affected
  variants (IC-R8600, IC-R75, IC-R9500, IC-R20, IC-92AD,
  ID-1) reclassified in this release. Audit doc footnote ³
  captures the Hamlib-parity rationale and the "cosmetic, not
  bug" honesty about impact. Every affected factory now carries
  a Hamlib citation inline citing the `.targetable_vfo = 0`
  field in the corresponding backend.

### Tests

- Three new drift tests in `StandardIcomCommandSetVariantsTests`
  locking the Category D reclassification against Hamlib:
  - `categoryDVariantsShipAsCurrentOnly` — asserts the six
    variants all ship `.currentOnly`.
  - `categoryDVariantsDoNotClaimTargetableMode` — asserts
    `supportsTargetableMode == false` on each; catches any
    future accidental flip back to `.targetable`.
  - `categoryDVariantsStillEmitStandardVFOSelect` — asserts
    the VFO-select wire (`0x07 [0x00|0x01]`) is unchanged
    from the pre-fix behavior, documenting the "cosmetic, no
    user-visible impact" claim.

Test count 678 → 681. Zero regressions.

## [1.2.6] - 2026-08-01

### Fixed

- **IC-7000 wire-format triple fix.** Prior releases shipped the
  `StandardIcomCommandSet.ic7000` factory as `.targetable` with
  the default `requiresModeFilter: true`. A byte-level Hamlib
  audit of `rigs/icom/ic7000.c` and `rigs/icom/icom.c:2199`
  surfaced three separate wire-format issues, all of which broke
  every `setMode` call on the IC-7000:
  - **Wrong VFO model.** Hamlib sets `.targetable_vfo = 0`; the
    IC-7000 does not implement the `0x25` / `0x26` per-VFO
    opcodes. Should be `.currentOnly`.
  - **Mode filter byte forbidden.** Hamlib `icom.c:2199-2201`
    explicitly forces `icmode_ext = -1` for the IC-7000,
    grouping it with the IC-375 / IC-731 / IC-726 / IC-735 /
    IC-910 / IC-746 / IC-756 family as "don't support passband
    data." Setting `requiresModeFilter: false` emits the
    correct `0x06 [mode]` wire (one byte of data) instead of
    the rejected `0x06 [mode, 0x01]`.
  - **DATA-mode dispatch entirely skipped.** Hamlib does not
    set `.data_mode_supported = 1` on the IC-7000, so it takes
    the `icom_set_mode_without_data` path at `icom.c:2434-2452`
    and skips the `0x1A 0x06 [data_flag, filter]` follow-up.
    Our code previously emitted the `0x26` opcode for DATA
    modes (via `supportsTargetableMode`); the fix routes
    through a new `supportsDataMode` flag so IC-7000 emits the
    base mode frame alone.

  All three fixed at once. IC-7000 users can now `setMode`
  (voice and DATA) for the first time.

### Added

- **`IcomRadioCommandSet.supportsDataMode: Bool`** — new
  protocol requirement (default `true` via extension) modelling
  Hamlib's per-radio `.data_mode_supported` flag. When `false`,
  `requiresDataModeSubCommand` returns `false` and
  `IcomCIVProtocol.setMode` skips the `0x1A 0x06` follow-up.
  Source-compatible: every existing conformer inherits the
  default.
- **`StandardIcomCommandSet.init` gains a `supportsDataMode`
  parameter** (default `true`) so factory variants can opt out.
  Only the IC-7000 factory currently sets `false`.

### Changed

- `StandardIcomCommandSet.ic7000` rewritten:
  `vfoModel: .currentOnly`, `requiresModeFilter: false`,
  `supportsDataMode: false`. Every Hamlib citation captured
  inline on the factory.
- `VFOOperationModel.targetable` and `.currentOnly` docstring
  radio lists updated to reflect the reclassification.
- `IcomRadioCommandSet.supportsTargetableMode` and
  `requiresDataModeSubCommand` docstrings updated to describe
  the new `supportsDataMode` gate.
- `Documentation/VFO_MODEL_AUDIT.md` — IC-7000 item marked
  fixed; sequence status updated.

### Tests

- Four new IC-7000 unit tests in `CIVCommandSetTests`:
  - `ic7000Properties` — locks address, echo flag,
    `requiresModeFilter`, `supportsDataMode`,
    `supportsTargetableMode`, `requiresDataModeSubCommand`.
  - `ic7000SetModeCommandEmitsNoFilterByte` — asserts wire is
    `0x06 [mode]` with no `0x01` filter byte.
  - `ic7000SetDataModeCommandFallsBackToBaseModeFrame` —
    asserts DATA-mode dispatch returns the plain base-mode
    frame.
  - `ic7000VFOCommand` — locks the standard `0x07 [0x00|0x01]`
    VFO A/B wire.

### Documentation

Bundled from the [Unreleased] entry that landed on `main` on
2026-07-31 before the v1.2.6 fix work:

- **VFO-model doc reconciliation.** Following the v1.2.5
  catalog-drift buildout, the VFO / `VFOOperationModel`
  docstrings were audited against the shipped catalog and
  found to contain multiple contradictions with the actual
  code behavior — e.g. `VFO.a` docstring claimed IC-7600 was
  single-receiver but the code ships IC-7600 as `.mainSub`;
  `.targetable` example list included IC-7610 and IC-7800
  which actually ship as `.mainSub`; `supportsTargetableMode`
  comment claimed IC-7610/7800/7851 use the `0x26` opcode when
  they take the legacy `0x1A 0x06` path.
- Rewrote the affected docstrings (`VFO`, `VFOOperationModel`,
  `IcomRadioCommandSet.selectVFOCommand` /
  `supportsTargetableMode` / `setDataModeCommand`) to describe
  what the code does today, honestly, with per-radio example
  lists that match the shipped catalog.
- Added `Documentation/VFO_MODEL_AUDIT.md` capturing the
  Hamlib cross-reference table for every named
  `StandardIcomCommandSet` variant, the categorized mismatches,
  and the deferred architecture questions. The audit doc
  itself surfaced the IC-7000 investigation that produced
  this release's wire-format fix.

Test count 674 → 678. Zero regressions.

## [1.2.5] - 2026-07-31

### Added

Two new catalog-drift test suites plugging coverage gaps that
would otherwise let silent regressions ship:

- **`StandardIcomCommandSetVariantsTests`** — 7 tests covering
  all 30 named `StandardIcomCommandSet` factory variants
  (`.ic7300`, `.ic7610`, `.ic7000`, `.icR8600`, `.id52`, etc.).
  Each variant's `civAddress` and `echoesCommands` flag was
  hand-audited against the corresponding `~/Developer/hamlib/
  rigs/icom/*.c` file and captured in an `IcomVariantSpec`
  table. If someone mistypes a CI-V byte or accidentally flips
  the echo flag, the drift test fails. Also verifies universal
  properties — every variant round-trips frequency through
  5-byte BCD, emits the standard `0x1C 0x00` PTT frame, and
  uses percentage power units. **Full audit found zero
  mismatches** in the shipped catalog — the tests are a
  regression net for future edits, not a bug fix.
- **`YaesuQuirksPresetsTests`** — 12 tests locking every field
  of every named `YaesuCATProtocol.Quirks` preset (`.classic`,
  `.newcatNoST`, `.ft2000Family`, `.newcatWithSTDX`,
  `.ftdx10Family`, `.ftdx101Family`, `.ft710`, `.ft450`,
  `.ft891`, `.ftx1`). Each expected value is traceable to a
  Hamlib citation in `YaesuCATProtocol+Quirks.swift`. Also
  covers the `withTargetableMode(_:)` copy-with-override
  helper — verifies it preserves every other field and both
  the true/false override paths. The FTX-1 preset test
  additionally spot-checks the custom mode-code table for the
  CW / CW-R distinction (codes 3 = CW-USB, 7 = CW-LSB) that
  differs from the shared newcat table.

### Deferred

- **VFO-model parity audit** for `StandardIcomCommandSet` variants
  — the question of whether IC-7610 (dual-receiver, but supports
  per-VFO targeting per Hamlib `RIG_TARGETABLE_FREQ |
  RIG_TARGETABLE_MODE`) should ship as `.targetable` or
  `.mainSub` is deeper than a drift test can answer. Locking
  either the current or the flipped choice prematurely would
  freeze a possible bug. Left for a future architecture review
  release.

Test count 655 → 674. Zero regressions.

## [1.2.4] - 2026-07-31

### Fixed

- **THFamilyCAT step field computed from frequency, not
  snapshotted.** `setFrequency` on TH-F6A / TH-F7E emits
  `FQ <freq>,<step>\r`. Prior releases snapshotted the step
  from the last successful `getFrequency` and reused it on
  every subsequent set (defaulting to `0` if no get had run
  yet). Per Hamlib `rigs/kenwood/th.c:209-241` the step is
  **computed from the frequency on every set** — not a
  persistent user setting — and the get-side response's step
  field is discarded. Symptoms of the old bug:
  - A fresh actor's first `setFrequency(902_125_000, ...)`
    emitted step `0` (5-kHz grid) which the radio rejects
    above 470 MHz — the UHF band needs step `4` (10-kHz grid).
  - Front-panel step changes on the radio silently overwritten
    the moment the app called `setFrequency` again — the app's
    cached snapshot of an earlier get won the race.
  Fix: replace the `currentStepIndex` field + snapshot with a
  pure `computeStepAndRoundedFreq(hz:)` static that reproduces
  Hamlib's algorithm byte-for-byte (5-kHz vs 6.25-kHz grid
  pick, override to 10-kHz + step `4` above 470 MHz, C-style
  half-up rounding). `getFrequency` no longer stores anything
  locally.

### Refactor

Structural cleanup with **zero behavior change** — the four
largest source files split under the 500-line CLAUDE.md soft
cap:

- `RadioCapabilitiesDatabase+Icom.swift` 1049 → 544 lines,
  with two new sibling files:
  - `RadioCapabilitiesDatabase+IcomV11.swift` (IC-7760,
    IC-7300MK2, D-STAR handhelds — 320 lines)
  - `RadioCapabilitiesDatabase+IcomV12.swift` (v1.2.0
    receivers + specialty — 204 lines)
- `YaesuCATProtocol.swift` 977 → 663 lines, extracting the
  `Quirks` struct and its per-family presets to
  `YaesuCATProtocol+Quirks.swift` (314 lines). The Quirks
  block grew ~130 → ~320 lines through the v1.2.0-v1.2.3
  wire-format audits — moving it out means further Quirks
  additions won't grow the main actor file.
- `RigctldCommandHandler.swift` 900 → 548 lines, extracting
  the level-control set/get dispatch (~355 lines) to
  `RigctldCommandHandler+LevelControl.swift`.
- `RadioCapabilitiesDatabase+Kenwood.swift` 874 → 426 lines,
  with legacy HF + TM/TH mobile/handheld families moved to
  `RadioCapabilitiesDatabase+KenwoodLegacy.swift` (461 lines).

`RigctldCommandHandler.rigController` visibility widened from
`private` to internal so the level-control extension file can
reach it. Not part of the public API surface — the actor's
public methods are unchanged.

### Tests

- Updated `thFamilyGetFrequencyRoundTripsStep` (renamed to
  `thFamilyGetFrequencyDiscardsStepFieldFromResponse`) to
  reflect Hamlib-parity: a get response's step is ignored on
  the subsequent set.
- Updated `thFamilySetFrequencyEmitsFQWith11DigitsPlusHexStep`
  expected wire — 146 MHz now emits step `1` (Hamlib's
  strict-less-than tie-breaker between the 5-kHz and 6.25-kHz
  grids falls through to step `1`).
- Four new tests: `computeStepAndRoundedFreq` for the 5-kHz
  grid, 6.25-kHz grid, and above-470-MHz UHF branch; plus an
  integration test for the UHF branch through `setFrequency`.

Test count 651 → 655. Zero regressions.

## [1.2.3] - 2026-07-30

### Fixed

- **Yaesu newcat `MD` (mode) command emits the qualifier byte.**
  Every Yaesu newcat radio in Hamlib emits `MD0<char>;` (VFO A
  / non-targetable radios) or `MD1<char>;` (VFO B on radios with
  `RIG_TARGETABLE_MODE`) per `newcat.c:1785, 1797-1800`. Prior
  SwiftRigControl releases emitted `MD<char>;` — no qualifier
  byte at all. Real newcat radios accept the short form
  opportunistically but the correct wire has always included the
  qualifier.

  Additionally, on the 8 shipped radios with
  `RIG_TARGETABLE_MODE` (FT-2000, FTDX-5000, FTDX-9000, FTDX-10,
  FT-710, FTDX-101D/MP, FTX-1), `setMode(mode, vfo: .b)` now
  correctly addresses VFO B via `MD1<char>;` instead of silently
  landing on VFO A. Same for `getMode(vfo: .b)`.

  On non-targetable radios (FT-950, FT-991/A, FTDX-3000,
  FTDX-1200, FT-450(D), FT-891) the qualifier is always `0` and
  the `vfo` argument is ignored on the wire — front-panel VFO
  selection dictates which VFO the mode change lands on.
  Matches Hamlib.

### Added

- **`YaesuCATProtocol.Quirks.hasTargetableMode`** — new Bool
  field (default `false`) driving the MD qualifier dispatch.
  Each preset annotated with its Hamlib citation.
- **`YaesuCATProtocol.Quirks.withTargetableMode(_:)`** — copy-
  with-override helper for factory sites where a shared preset
  needs per-radio targetable-mode gating (e.g. `.ft2000Family`
  is shared by FT-2000 (targetable) and FTDX-3000 (not);
  `.newcatNoST` is shared by FT-950 / FT-991 (not) and
  FTDX-5000 / FTDX-9000 (targetable)).

### Changed

- **`.ftdx10Family`, `.ftdx101Family`, `.ft710`, `.ftx1` presets
  now default to `hasTargetableMode: true`.**
- **Factory updates in `YaesuModels.swift`:** FT-2000 →
  `.ft2000Family.withTargetableMode()`; FTDX-5000, FTDX-9000 →
  `.newcatNoST.withTargetableMode()`. All other factories
  unchanged.
- **`getMode` response parser** now reads the mode character at
  index 3 (post-qualifier), matching the `MD<q><char>;` wire
  format Hamlib emits.

### Tests

- Three updated tests (`setMode`, `getMode`, `modeMappings`,
  `completeWorkflow`, `ftx1SetModeMapsCWToCode3`,
  `ftx1SetModeMapsCWReverseToCode7`) to lock the new correct
  wire.
- Four new regression tests:
  `setModeEmitsQualifierByteOnNonTargetableRadio`,
  `setModeEmitsVFOBQualifierOnTargetableMode`,
  `getModeQueryEmitsVFOBQualifierOnTargetableMode`,
  `setModeIgnoresVFOArgumentOnNonTargetableRadio`.

Test count 647 → 651. Zero regressions.

## [1.2.2] - 2026-07-30

### Fixed

- **Yaesu newcat SH (IF filter / bandwidth) command dispatched
  per-family.** Prior to this release every Yaesu newcat radio
  emitted the same `SH0%02d;` wire format. Per Hamlib
  `rigs/yaesu/newcat.c:9202-9220` there are actually **four
  incompatible SH variants** across the family:
  - `SH%c%02d;` — FT-950, FT-991(A), FTDX-5000, FTDX-1200,
    FTDX-9000, FT-450(D)
  - `SH0%02d;` — FT-2000, FTDX-3000
  - `SH00%02d;` — FTDX-10, FT-710, FTX-1
  - `SH%c%d%02d;` — FTDX-101D/MP (real narrow flag),
    FT-891 (flag always `1`)

  Radios in the double-zero and vfo-plus-narrow families
  silently rejected the old form. FTDX-10, FT-710, FTX-1,
  FTDX-101D/MP, and FT-891 (6 radios in the shipped catalog)
  are affected. Fix: introduce
  `YaesuCATProtocol.Quirks.SHCommandStyle` and route
  `setIFFilter` / `getIFFilter` through it. The `get` response
  parser also learned to handle both the 6-char `SHXnn;` and
  7-char `SHXYnn;` reply widths (FTDX-101 emits the wider form
  with the narrow flag echoed back).

### Added

- **`YaesuCATProtocol.Quirks.SHCommandStyle`** enum with four
  cases (`.qualifierOnly`, `.zeroWithoutQualifier`, `.doubleZero`,
  `.vfoAndNarrow(narrowAlwaysOn:)`), each citing the Hamlib line
  where the format is emitted.
- **`filterCommandStyle`** field on `Quirks` (defaults to
  `.qualifierOnly` for source compatibility).
- Three new named `Quirks` presets:
  - `.ftdx10Family` — ST-DX split + `.doubleZero` SH (FTDX-10)
  - `.ftdx101Family` — ST-DX split + `.vfoAndNarrow` SH
    (FTDX-101D/MP)
  - `.ft2000Family` — no-ST split + `.zeroWithoutQualifier` SH
    (FT-2000, FTDX-3000)

  Existing `.ftx1`, `.ft710`, `.ft891` presets updated to their
  correct `filterCommandStyle`.

### Changed

- **Factory updates in `YaesuModels.swift`:** FTDX-10 →
  `.ftdx10Family`; FTDX-101D/MP → `.ftdx101Family`; FT-2000,
  FTDX-3000 → `.ft2000Family`. `.newcatWithSTDX` and
  `.newcatNoST` presets retained for source compatibility but
  no longer used by any built-in factory.

### Tests

- Six new `SH` per-family assertions in
  `YaesuCATProtocolTests`: double-zero for FTDX-10/FT-710/FTX-1,
  vfo-and-narrow for FTDX-101/FT-891, zero-without-qualifier
  for FT-2000, plus a `getIFFilter` regression that parses the
  7-char FTDX-101 response format.

Test count 640 → 647. Zero regressions.

## [1.2.1] - 2026-07-29

### Fixed

- **Low-baud-rate framing for Yaesu binary CAT (FT-857 report,
  MacWinlink beta30 field report).** `YaesuPortableCAT` and
  `YaesuFT847CAT` read fixed-length status frames — 5-byte
  frequency/mode responses and 1-byte TX/RX status. The old code
  called `transport.read(timeout:)` once and treated any shorter
  response as `RigError.invalidResponse`. At 4800 baud (FT-857 /
  FT-897 factory default) each byte takes ~2 ms, so a single
  `Darwin.read` typically returns 1–3 bytes of a 5-byte frame and
  the caller saw a spurious "Received invalid response from
  radio." flrig on the same hardware worked because it accumulates.
  Fix: introduce `SerialTransport.readExact(count:timeout:)`, the
  fixed-length counterpart to `readUntil(terminator:timeout:)`,
  and route every Yaesu binary status/ACK path through it. Frames
  now accumulate across multiple OS reads until the full expected
  length arrives or the timeout budget expires.

### Added

- **`SerialTransport.readExact(count:timeout:)`** protocol
  requirement plus a source-compatible default extension that
  loops `read(timeout:)` and accumulates. `IOKitSerialPort`
  overrides with a tighter `Darwin.read` loop that inherits the
  remaining budget on each iteration to avoid double-timing.
  `MockSerialTransport` and the test-scoped `MockTransport`
  gain a `setChunkedResponse(_:)` helper for scripting
  multi-chunk arrival patterns in tests.

### Tests

- `ReadExactTests` — verifies zero-count, accumulation across
  chunks, over-read trimming, and `.timeout` (not
  `.invalidResponse`) on a silent wire.
- `YaesuPortableCATTests.getFrequencyReassemblesChunkedResponseAtLowBaudRate`
  — regression for the FT-857 4800-baud report; scripts a 1 + 2 +
  2 byte arrival pattern and confirms `getFrequency` decodes
  correctly.

Test count 635 → 640. Zero regressions.

## [1.2.0] - 2026-07-25

### v1.2.0 highlights

v1.2.0 is the largest single release in SwiftRigControl history.
Catalog grew **103 → 126 radios** (23 additions across the
Icom, Yaesu, Kenwood, Flex, and Ten-Tec families), plus **25
latent protocol bugs fixed** that were quietly shipping in
prior releases against radios that had never been hardware-
verified.

The release started as a radio-catalog expansion (see
`Documentation/RADIO_PARITY_v1.2.md`) but expanded to include
substantial protocol-correctness work as latent bugs surfaced
during the byte-level Hamlib audit that gated the ship
decision. Every latent-broken definition in the catalog now
either (a) uses the correct protocol adapter for the first
time or (b) is explicitly flagged for follow-up in v1.2.1.

**Catalog additions (23):**
- 6 Icom receivers + specialty (IC-R6, IC-R20, IC-R7100,
  IC-F8101, IC ID-1, IC-RX7)
- 2 Flex family (SDR-Console, PiHPSDR)
- 5 Kenwood legacy HF (TS-450S, TS-690S, TS-940S, TS-950S,
  TS-950SDX)
- 4 Yaesu classic (FT-847UNI, mcHF QRP, FT-1000MP MARK-V,
  FT-1000MP MARK-V Field)
- 1 Yaesu new flagship (FTX-1, 2025)
- 1 Ten-Tec receiver (RX-320)
- 4 Kenwood TH/TM family (TM-D710(G), TM-V71(A), TH-F6A,
  TH-F7E)

**New protocol adapters (5):**
- `YaesuPortableCAT` — pre-newcat 5-byte binary for FT-817
  family (fixes 8 broken definitions)
- `YaesuFT847CAT` — pre-newcat with satellite mode
- `YaesuFT1000MPCAT` — pre-newcat with little-endian BCD
- `TMFamilyCAT` — 13-field CSV FO command
- `THFamilyCAT` — FQ + MD discrete commands
Plus a `Family` enum extension on the existing `THD72Protocol`
to correctly drive TH-D74 and TH-D75 (fixes 2 broken
definitions).

**Latent bugs fixed (25):**
- FT-817-family shipping wrong protocol adapter (8 radios,
  YaesuPortableCAT batch)
- FT-847, FT-1000MP wrong adapter (YaesuFT847CAT + FT1000MP
  batch)
- 15 modern Yaesu newcat radios shipping 11-digit FA/FB
  frequency format (correct wire is 9-digit; FTX-1 batch)
- TH-D74, TH-D75 wired to KenwoodProtocol instead of the
  CR-terminated THD72Protocol (Group E batch)
- Kenwood mode codes 8 and 9 swapped, affecting every Kenwood
  HF radio + Elecraft K-series + Lab599 TX-500 + Flex family
  (audit-fix batch, 27 radios)
- FT-847 getPTT bit polarity inverted (3 radios)
- Yaesu newcat GT (AGC) command completely wrong format (24
  radios)
- Yaesu newcat RG (RF gain) missing VFO qualifier (24 radios)
- Yaesu newcat SH (IF filter) missing VFO qualifier (24
  radios)
- Yaesu newcat RU/RD (RIT/XIT) signed vs unsigned + missing
  `RC;` prelude (24 radios)

**New infrastructure:**
- `Vendor.allRadios` static arrays + `withCivAddress(_:)`
  helper — downstream apps can now enumerate radios instead
  of hand-maintaining parallel picker lists.
- `HostRequirement` enum — flags 4 Flex definitions that
  require a Windows/Linux companion machine (PowerSDR,
  Thetis, SDR-Console, PiHPSDR).
- Weekly Hamlib upstream-watch GitHub Action — surfaces new
  Hamlib radios, security advisories, and fix-vs-refactor
  bucketed commits touching files SwiftRigControl mirrors.
- `Documentation/RADIO_PARITY_v1.2.md` — audit table plus
  release-batch planning.
- 6 new `Manufacturer` enum cases (Guohetec, Anytone, Elad,
  CommRadio, Alinco, AOR) — additive scaffolding for future
  vendor adapters. Radios in these vendors deferred to
  v1.3.0+ per the parity plan.

**Test coverage:** 542 → 635 tests. Every fix has regression
coverage. Zero regressions across the release.

**Known follow-ups deferred to v1.2.1 patch:** 11 items — Yaesu
MD VFO qualifier for `RIG_TARGETABLE_MODE` radios, SH
per-family variants (FTX-1/FT-DX10/FT-710 want `SH00%02d;`),
Kenwood AG/SQ format variants (TS-450S/TS-690S / TS-890S
dual-RX), TH-D72 power quantization API contract, THFamilyCAT
step persistence, Ten-Tec Orion II bandwidth follow-up, Orion
split command shape, legacy S-meter parsing, plus per-radio
test coverage expansion. See individual entries below.

### Detailed changes below

#### Plumbing

- Extend `RadioDefinition.Manufacturer` with 6 new cases:
  `.guohetec`, `.anytone`, `.elad`, `.commradio`, `.alinco`,
  `.aor`. Additive but requires downstream consumers with
  exhaustive switches to add a `default:` arm.
- Add 6 empty vendor namespaces
  (`RadioDefinition.Guohetec/Anytone/Elad/CommRadio/Alinco/AOR`),
  each with an `allRadios: [RadioDefinition] = []` array to be
  populated by follow-up adapter PRs.
- Extend `allSupportedRadios`, `allRadios(for:)`,
  `RadioIdentifyProbe`, and `RadioCatalogDriftTests` for the 6
  new vendors.
- Extend `HAMLIB_WATCH.md` with per-vendor sections listing the
  upstream Hamlib source paths each adapter will mirror. Extend
  `Scripts/hamlib-diff.sh` `vendor_dirs` list and
  `hamlib_to_swift()` case arms.

#### Group D — Icom receivers + specialty (6 radios)

Definition-only additions to the Icom catalog, all reusing the
existing `IcomCIVProtocol` + `StandardIcomCommandSet`:

- **IC-R6** (2009) — compact handheld wideband receiver, 100 kHz
  – 1.31 GHz, AM/FM/WFM. Per Hamlib `icr6.c` the CAT interface
  does not expose the memory-channel list.
- **IC-R20** (2004) — dual-VFO handheld wideband receiver, 150
  kHz – 3.305 GHz, AM/CW/SSB/FM/WFM, ~1250 CAT-accessible memory
  channels. Marketed as "Dual receive."
- **IC-R7100** (1993) — VHF/UHF communications receiver, 25 MHz
  – 2 GHz, AM/SSB/FM/WFM. Notoriously slow serial link — 1200
  baud maximum per Hamlib `icr7000.c`.
- **IC-F8101** (2010) — HF SSB transceiver, 1.6–30 MHz, 100 W.
  Commercial-adjacent land-mobile HF radio; serial link tops
  out at 38400 baud per Hamlib `icf8101.c`.
- **IC ID-1** (2004) — first-generation 1.2 GHz D-STAR mobile,
  10 W TX. Industry's first D-STAR transceiver. Default CI-V
  address 0x01 shared with IC-92AD — set a custom address if
  both are on one bus. Model string is `IC ID-1` (with space)
  matching Hamlib's `id1.c` `model_name`.
- **IC-RX7** (2007) — compact handheld wideband receiver, 150
  kHz – 1.3 GHz, AM/FM/WFM. Predecessor to the IC-R6. Per
  Hamlib `icrx7.c` the CAT interface does not expose the
  memory-channel list.

All six use the existing `IcomCIVProtocol` and add matching
entries to `IcomRadioModel`, `RadioCapabilitiesDatabase.Icom`,
`StandardIcomCommandSet`, `Icom.allRadios`, and the drift-test
`expectedModels` set. Total Icom count: 45 → 51.

#### Group I — Flex-family TS-2000-emulation SDR clients (2 radios)

- **SDR-Console** (Simon Brown / SDR Radio) — Windows-first SDR
  client that drives external SDR hardware via a TS-2000-style
  Kenwood CAT emulation, typically bridged through a virtual
  serial port. Registered in Hamlib as `RIG_MODEL_SDRCONSOLE` in
  `rigs/kenwood/ts2000.c`.
- **PiHPSDR** (OpenHPSDR) — open-source SDR client for HPSDR /
  ANAN hardware, running on Raspberry Pi or desktop Linux.
  Registered in Hamlib as `RIG_MODEL_HPSDR` in
  `rigs/kenwood/pihpsdr.c` (dedicated file, TS-2000-derived per
  the file header).

Both use the existing `KenwoodProtocol` (no new protocol code)
and land as static factories on the existing `RadioDefinition.Flex`
namespace alongside `flex6000`, `powerSDR`, `thetis`. Total Flex
count: 3 → 5.

**Correction from earlier plan.** The v1.2.0 plan's Group I also
listed "Elecraft F6K" as a separate radio; on reading
`rigs/kenwood/flex6xxx.c` I confirmed `RIG_MODEL_F6K` is the
Flex 6000-series that SwiftRigControl already ships as
`Flex.flex6000` (model string `"6000-series"`). Not a gap; not
included.

#### Group G — Kenwood legacy HF (5 radios)

Definition-only additions to the Kenwood catalog covering 1980s
and early-1990s flagship HF transceivers that remain common on
the air:

- **TS-450S** (1991) — HF 100 W, no 6m. Optional AT-450 internal
  ATU. Cross-checked against Hamlib `ts450s.c`.
- **TS-690S** (1992) — TS-450S with 6m added. Cross-checked
  against Hamlib `ts690.c`.
- **TS-940S** (1985) — Kenwood's mid-1980s flagship HF, 100 W.
  Cross-checked against Hamlib `ts940.c`. Note the model name is
  "TS-940S" (with S suffix) even though the RIG_MODEL enum drops
  it.
- **TS-950S** (1988) — 150 W HF flagship. Unusual serial
  framing — 8-N-2 with **no** flow control, requiring the new
  `SerialDefaults.kenwoodLegacyNoHandshake` profile added in
  this release.
- **TS-950SDX** (1991) — DSP-equipped variant of TS-950S. Same
  CAT surface and serial framing.

All five use the existing `KenwoodProtocol` (`;`-terminated).
Four of the five reuse the existing `SerialDefaults.kenwoodLegacy`
profile (8-N-2, hardware handshake — same as the already-shipped
TS-850S); TS-950S/SDX get the new `.kenwoodLegacyNoHandshake`
profile.

Doc drift correction: the `kenwoodLegacy` `SerialDefaults` docs
previously listed only TS-850S as an example. Updated to note
TS-450S / TS-690S / TS-940S all use the same profile per Hamlib.

Total Kenwood count: 15 → 20.

### v1.2.0 catalog totals so far

Icom 45 → 51 (Group D); Flex 3 → 5 (Group I); Kenwood 15 → 20
(Group G). SwiftRigControl total: 103 → 116 across three
reuse-existing batches. Groups A, B, C, E, H, K, L (new-protocol
adapters) and FTX-1 still pending.

#### HostRequirement — flag radios that need a companion machine

Adds a new `RadioDefinition.HostRequirement` enum plus a
`hostRequirement: HostRequirement` field on `RadioDefinition`
that flags whether a radio can be driven from a Mac by itself or
requires a companion Windows / Linux host running the SDR
application whose CAT bridge SwiftRigControl connects to.

Cases:

- `.standalone` (default) — physical CAT over USB serial, or
  TCP-native software radio like the Flex 6000-series SmartSDR
  TCP bridge. Works with only a Mac. This is what every radio
  in the catalog defaults to.
- `.windowsCompanion(app: String)` — the CAT interface is a
  virtual serial port exposed by a Windows-only SDR app. A Mac
  can connect via serial-over-network tunnel (e.g. `socat`,
  `com2tcp`), but a Mac alone cannot drive it.
- `.linuxCompanion(app: String)` — same story for a Linux /
  Raspberry Pi host.

Four existing Flex-namespace definitions are flagged
appropriately as of this release:

- `Flex.powerSDR` → `.windowsCompanion(app: "PowerSDR")`
- `Flex.thetis` → `.windowsCompanion(app: "Thetis")`
- `Flex.sdrConsole` → `.windowsCompanion(app: "SDR-Console")`
- `Flex.pihpsdr` → `.linuxCompanion(app: "PiHPSDR")`

Their DocC comments gain a `> Note:` block explaining the
companion-host requirement so anyone reading the API (or a
picker UI) sees the constraint upfront, not after failing to
connect. `Flex.flex6000` stays `.standalone` — SmartSDR exposes
CAT on a TCP socket the Mac can connect to directly.

Additive, non-breaking: existing callers that don't touch
`hostRequirement` see zero source impact. Adding the field with
a default value means every not-explicitly-flagged radio
correctly defaults to `.standalone`. `HostRequirement` conforms
to `Sendable` and `Equatable` for switch dispatch and picker-UI
filtering.

Drift-test coverage: `RadioCatalogDriftTests` gains seven new
assertions covering the flagged four, `Flex.flex6000` as
standalone, an invariant that every non-flagged radio in
`allSupportedRadios` is `.standalone` (so a future non-Flex
adapter that needs `windowsCompanion` won't silently ship
mis-flagged), and a display-name check.

#### YaesuPortableCAT — fixes 8 previously-broken Yaesu definitions

Adds a new `YaesuPortableCAT` actor implementing the pre-newcat
5-byte binary CAT protocol used by the FT-817 family of portable
and mobile Yaesu transceivers. Rewires 8 existing radio
definitions from the incorrect `YaesuCATProtocol` (the modern
newcat driver) to the new `YaesuPortableCAT`:

- FT-817, FT-818 (portables)
- FT-857, FT-857D (mobiles)
- FT-897, FT-897D (mobile/portable base)
- FT-100 (mobile)
- FT-920 (base with DSP)

**Prior to this release these 8 definitions shipped with a
protocol adapter that didn't drive them.** `YaesuCATProtocol`
was designed for the modern semicolon-terminated newcat radios
(FT-950 / FT-991 / FTdx / FT-710) and its inline documentation
already noted "this shared newcat implementation does not drive
[the FT-817 family] anyway." Any Mac app that shipped a
picker containing one of these 8 radios and let an operator
connect would fail silently (no bytes emitted, no responses
parseable). This release closes that gap.

Frame layout: 5-byte fixed `[P1, P2, P3, P4, Opcode]` frames,
no checksum, no terminator. Set commands read a 1-byte ACK
(`ft817_read_ack()` in Hamlib). Status commands (opcode `0x03`
for freq+mode, `0xF7` for TX status) return fixed-length
payloads without ACK. Frequency is 8-digit **big-endian** BCD
in 10-Hz units. Mode selectors: LSB=0x00, USB=0x01, CW=0x02,
CW-R=0x03, AM=0x04, FM=0x08, FM-N=0x88, DIG=0x0A, PKT=0x0C
(both DATA-USB and DATA-LSB collapse to PKT, matching hardware).

Every byte fixture in the 23-test protocol suite is derived
directly from Hamlib `rigs/yaesu/ft817.c`. That's the closest
we can get to hardware verification without owning one of
these radios, but downstream operators should treat FT-817
family support as "definition-only against the reference
implementation" until a hardware validator lands.

**Two other Yaesu radios kept using YaesuCATProtocol** but
gained explicit `> Warning:` doc blocks flagging the same
class of bug pending a follow-up port:

- `Yaesu.ft847` — FT-847 uses a distinct pre-newcat CAT with
  satellite-mode VFO opcodes (0x03/0x13/0x23 per Hamlib
  `rigs/yaesu/ft847.c`). Needs `YaesuFT847Protocol`.
- `Yaesu.ft1000MP` — FT-1000MP uses pre-newcat CAT with
  dual-VFO opcodes (0x0A/0x8A) and **little-endian** BCD (per
  Hamlib `rigs/yaesu/ft1000mp.c`) — opposite endian to the
  FT-817 family. Needs `YaesuFT1000MPProtocol`.

Both are lower-usage than the FT-817 family; their fixes are
tracked for a follow-up release.

Test count 555 → 578 (23 new); zero regressions. Clean build
under Swift 6 strict concurrency.

#### YaesuFT847CAT + YaesuFT1000MPCAT — finish the Yaesu binary CAT port

Adds two new pre-newcat Yaesu binary CAT actors and 4 new radios,
finishing the Yaesu classic-family port started in the previous
release. Fixes the two remaining "warning-flagged" definitions
(`Yaesu.ft847`, `Yaesu.ft1000MP`) that were still shipping the
wrong protocol adapter, and adds the previously-deferred Group F
variants.

**`YaesuFT847CAT`** — covers the FT-847 family:

- Big-endian BCD frequency encoding (like the FT-817 family)
- Mode selector in byte 0 (P1)
- **Fire-and-forget** set commands — no ACK read (contrast with
  FT-817 which reads a 1-byte ACK). Attempting to read a
  nonexistent ACK would time out and mask real errors.
- **Satellite mode** support via `setSatelliteMode(_:)` — toggles
  the radio between main-VFO (opcode 0x03/0x07/0x01) and
  sat-VFO (opcodes 0x13/0x23 for SAT RX / SAT TX freq queries;
  0x11/0x21 for SAT RX / SAT TX freq sets)
- **Unidirectional variant** flag `isUnidirectional: Bool` —
  when true (FT-847UNI, FT-650), getters throw
  `.unsupportedOperation`; setters continue to write

**`YaesuFT1000MPCAT`** — covers the FT-1000MP family:

- **Little-endian** BCD frequency encoding (opposite endian to
  the FT-817/847 families). See
  `YaesuBinaryFrame.encodeBCDLittleEndian8(_:)`.
- Mode selector in byte 3 (P4). High bit of P4 tags VFO A vs
  VFO B: 0x00-0x0B for A, 0x80-0x8B for B.
- Dual-VFO frequency opcodes: 0x0A for VFO A, 0x8A for VFO B.
- Fire-and-forget set commands.
- Getters (`getFrequency`, `getMode`, `getPTT`) throw
  `.unsupportedOperation` in this release — the FT-1000MP's
  16-byte status-update-block response uses a distinct
  non-BCD encoding (raw big-endian binary × 10/16, per the
  radio's 1.5625 Hz PLL step) that deserves a dedicated
  hardware-verified implementation.

Both new actors share a new `YaesuBinaryFrame` enum with static
BCD encode/decode helpers for both endiannesses. The
`YaesuPortableCAT` big-endian helpers were refactored into this
shared location — no behavior change, but callers reading
`YaesuPortableCAT.encodeBCDBigEndian8(_:)` should now read
`YaesuBinaryFrame.encodeBCDBigEndian8(_:)`. The `internal`
visibility means downstream consumers were not affected.

**Rewired factories:**

- `Yaesu.ft847` — no longer uses `YaesuCATProtocol`. Now uses
  `YaesuFT847CAT`.
- `Yaesu.ft1000MP` — no longer uses `YaesuCATProtocol`. Now
  uses `YaesuFT1000MPCAT`.

Both had `> Warning:` doc blocks in the previous release
flagging them as broken; those warnings are removed.

**New radios (4):**

- `Yaesu.ft847UNI` — FT-847 with the unidirectional CAT mod.
  Same wire protocol; unidirectional flag on.
- `Yaesu.mchfQRP` — mcHF QRP open-source kit. Wire protocol
  identical to FT-847 per Hamlib.
- `Yaesu.ft1000MPMkV` — 200W upgrade of the FT-1000MP (2000).
  Hamlib documents these as "identical" wire protocol; only
  maxPower differs, which we currently don't model per-variant
  (both share `RadioCapabilitiesDatabase.Yaesu.ft1000MP`).
- `Yaesu.ft1000MPMkVField` — 100W field-portable MkV (2001).
  Same wire protocol.

Cross-referenced against Hamlib `rigs/yaesu/ft847.c` ncmd table
(lines 236-318) and `rigs/yaesu/ft1000mp.c` ncmd table (lines
168-217). Every byte fixture in the 28-test suite maps to a
specific Hamlib table entry with line-number citations in the
test comments.

Test count 578 → 606 (28 new); zero regressions. Clean build.

Yaesu catalog: 25 → 29. Total: 116 → 120.

#### FTX-1 + Yaesu newcat frequency-format bug fix

Adds `Yaesu.ftx1` for Yaesu's 2025 flagship portable, and fixes a
**latent bug affecting every newcat Yaesu radio in the catalog**
that was uncovered while porting FTX-1.

**The bug.** Since v1.0.0 our `YaesuCATProtocol.setFrequency` has
emitted an 11-digit format (`FA00014230000;`) that no real Yaesu
radio accepts. Hamlib's newcat uses either **9 digits**
(`FA014230000;` — modern radios: FT-DX10, FT-DX101(D/MP), FT-991,
FT-991A, FT-710, FT-891, FTX-1) or **8 digits** (older newcat
radios that respond to `IF` with a 27- or 30-byte payload) — see
`rigs/yaesu/newcat.c` `newcat_set_freq` and the variable-width
dispatch driven by the `IF` response length. `getFrequency` had
the same 11-digit parser assumption. Neither would match real
hardware.

Because none of these radios have been hardware-verified in
SwiftRigControl (the current 5-radio verified tier is Icom
IC-7100/7600/9700, Elecraft K2, Kenwood TH-D72A — no Yaesu),
the bug went undetected. It affects: FT-950, FT-991, FT-991A,
FT-2000, FT-450, FT-450D, FT-710, FT-891, FT-DX10,
FT-DX101D/MP, FT-DX1200/3000/5000, FT-9000, and the new FTX-1
— 15 currently-shipping definitions.

**The fix.** `YaesuCATProtocol.Quirks` gains a
`frequencyDigits: Int` field with a default of 9 (correct for
every modern newcat radio). Both `setFrequency` and
`getFrequency` now use it. A specific older radio needing 8
digits can override via a new Quirks case in a follow-up
release. The existing `YaesuCATProtocolTests` were updated to
assert the correct 9-digit wire format; two new regression tests
guard against the bug returning.

**Also added:** `Quirks.modeCodeTable: [Mode: Character]?` for
per-radio mode-selector table overrides, and
`Quirks.requiresMemoryModeEscape: Bool` for the FTX-1's
`SV0;` prelude requirement. Both default to inactive; only the
new `Quirks.ftx1` static uses them.

**FTX-1 specifics** (from `rigs/yaesu/ftx1/`, added to Hamlib in
2025):

- Same semicolon-terminated newcat protocol as FT-DX10 / FT-710,
  with 9-digit frequency format.
- Mode codes diverge from the shared newcat table on codes 3
  and 7: FTX-1 uses `3` = CW-USB (shared table: CW) and `7` =
  CW-LSB (shared: CW-R). Swift `.cw` maps to `3` and `.cwR` to
  `7` on FTX-1. C4FM and PSK codes exist in Hamlib but have no
  Swift `Mode` equivalent and are omitted from the table.
- Memory-mode escape prelude: FTX-1 silently treats `MD` / `FA` /
  `FB` sets as transient overlays while Main is in Memory mode.
  Hamlib's `ftx1_ensure_vfo_mode()` sends `SV0;` before each set;
  `Quirks.requiresMemoryModeEscape = true` mirrors that behavior.

New radio `Yaesu.ftx1` shares the FTdx10 capabilities (same HF+6m,
100 W coverage). Registered in `Yaesu.allRadios` and the drift
test.

**HAMLIB_WATCH.md** gains a row for `rigs/yaesu/ftx1/*.c`.
`Scripts/hamlib-diff.sh` `hamlib_to_swift()` gets an explicit
case mapping the FTX-1 subdirectory to `YaesuCATProtocol.swift`
(Quirks.ftx1) + `YaesuModels.swift`.

**Not in scope for this fix**, and tracked as follow-up:
- `RG`, `GT`, `SH` commands emitted without the VFO qualifier
  byte Hamlib uses (`RG0%03d` vs our `RG%03d`, etc.). These are
  the same class of bug and affect the same 15 radios; audit
  visible in the commit message trail.
- `RU` / `RD` clarifier commands use `%+05d` (5-char with sign)
  where Hamlib uses `%04ld` (4-digit unsigned, direction encoded
  in command letter).

Test count 606 → 612 (6 new); zero regressions. Clean build.

Yaesu catalog: 29 → 30. Total: 120 → 121. Yaesu amateur-2000+
coverage: 100% (FTX-1 was the last remaining hole).

#### Group J narrower fix — RX-320 (Ten-Tec)

Adds `TenTec.rx320` — Ten-Tec RX-320 PC-controlled HF general-
coverage receiver (1998). 100 kHz – 30 MHz, AM/CW/SSB, no
transmitter.

Uses the existing `TenTecLegacyProtocol` — the RX-320 shares the
`tentec_*` command family with the Jupiter (TT-538) and Pegasus
(TT-550) per Hamlib `rigs/tentec/rx320.c`. `TenTecLegacyProtocol`
already throws `.unsupportedOperation` on `setPTT`, which is
correct behavior for a receiver.

**Correction from earlier plan.** The v1.2.0 plan's Group J
originally listed three radios (RX-320, RX-340, RX-350). On
reading the Hamlib sources, only RX-320 reuses an existing
protocol:
- RX-320: shared `tentec_*` (matches our TenTecLegacyProtocol).
- RX-340: distinct per-radio `rx340_*` (~590 LOC in Hamlib).
- RX-350: `tentec2_*` — a separate Argonaut-V-family protocol
  (~600 LOC combined in tentec2.c + rx350.c).

RX-340 and RX-350 each need their own protocol adapter and are
deferred to a follow-up "Ten-Tec receivers" adapter PR alongside
the other new-vendor adapters.

Test count 612 unchanged (RX-320 rides the drift test); Ten-Tec
catalog 5 → 6. Total 121 → 122.

#### Group E — Kenwood TH/TM CR-terminated CAT (4 new + 2 fixed)

Adds two new protocol adapters and 4 new radios, plus fixes a
latent bug affecting the existing `Kenwood.thd74` /
`Kenwood.thd75` factories.

**The latent bug (2 fixed).** `Kenwood.thd74` and
`Kenwood.thd75` were shipping wired to `KenwoodProtocol`
(semicolon-terminated), but Hamlib documents both radios'
`.cmdtrm = EOM_TH` (CR-terminated) with an `FO`-string protocol
like the TH-D72. Same class of bug as the FT-817 family and
Yaesu newcat freq-format bugs fixed earlier in this release —
hidden because neither TH-D74 nor TH-D75 was hardware-verified.

Fix: `THD72Protocol` gains a `Family` enum with `.thd72`
(existing behavior, default) and `.thd74` (TH-D74 + TH-D75).
Family carries per-variant field offsets — TH-D72's FO response
is 53 bytes with mode at char 51; TH-D74's is 72 bytes with mode
at char 31. TH-D75 uses the TH-D74 family case per Kenwood's
service documentation (TH-D75 is not yet in Hamlib but is
documented as TH-D74-compatible). Both factories rewired to use
`THD72Protocol` with `family: .thd74`.

**Two new protocol adapters.**

`TMFamilyCAT` — covers TM-D710(G) and TM-V71(A) dual-band FM
mobiles. Different from `THD72Protocol` despite the family
resemblance: the FO command uses **13 comma-separated fields**
instead of a fixed-position ASCII string, and VFO is embedded in
FO field 0 rather than selected with a separate `BC` command.
Cross-checked against Hamlib `rigs/kenwood/tmd710.c`
`tmd710_push_fo()` (line ~1008) — one file covers both radios.

`THFamilyCAT` — covers TH-F6A and TH-F7E. Distinct again: no
omnibus FO command; frequency comes off the wire via `FQ` (11-
digit Hz + hex tuning step) and mode via a separate `MD`
command. Cross-checked against Hamlib `rigs/kenwood/th.c` shared
helpers (used by both `thf6a.c` and `thf7.c`).

Three focused actors — one per family — matches Hamlib's own
file layout. Unifying would produce a `switch family` explosion
where the three protocols diverge on almost every command.

**Four new radios:**

- **TM-D710(G)** (2007+) — dual-band FM mobile, 2m (50 W) +
  70cm (35 W), wideband RX 118-524 MHz. Uses `TMFamilyCAT`.
- **TM-V71(A)** (2005+) — TM-D710 minus D-STAR / TNC hardware.
  Same wire protocol.
- **TH-F6A** — tri-band FM/SSB handheld (2m + 1.25m + 70cm,
  5 W FM). Broadband RX 100 kHz – 1.3 GHz in FM/WFM/AM/LSB/USB/CW.
  Uses `THFamilyCAT`.
- **TH-F7E** — European TH-F6A variant (2m + 70cm TX, no 1.25m
  allocation in Region 1). Same wire protocol.

Verification: 13 new protocol tests covering all three actors
(THD72Protocol .thd72 baseline + .thd74 variant, TMFamilyCAT
FO round-trip + VFO routing + PTT + mode mapping, THFamilyCAT
FQ format + MD command + step round-trip). Every fixture cites
the specific Hamlib source line.

Test count 612 → 625. Zero regressions. Clean build.

Kenwood catalog: 20 → 24. Total: 122 → 126. Kenwood
amateur-2000+ coverage now covers every Hamlib RIG_MODEL_TMD710
/ RIG_MODEL_TMV71 / RIG_MODEL_THF6A / RIG_MODEL_THF7E entry.

#### Audit-fix batch — 6 critical bugs found by protocol audit

Before cutting v1.2.0 we ran a byte-level protocol audit across
every one of the 126 catalog radios, spread across 6 parallel
sub-agent reports. The Icom CI-V family (51 radios) passed with
100% Hamlib match. The other 5 families surfaced 6 critical bugs
plus a handful of medium / low issues. This batch fixes the 6
criticals with regression tests for each.

**Fix 1: Kenwood mode codes 8 and 9 swapped.** Prior code mapped
`.rttyR` → `MD8;` and `.dataLSB` → `MD9;`. Per Hamlib
`rigs/kenwood/kenwood.c` `kenwood_mode_table` (lines 141-167),
mode 8 is `RIG_MODE_NONE` (TUNE on most radios) and mode 9 is
`RIG_MODE_RTTYR` (FSK-R). Sending `MD8;` for reverse RTTY put
the radio into TUNE mode silently. Also adds `.dataUSB` → `MD13;`
(PKT-USB) which wasn't previously mapped; `.dataLSB` now correctly
maps to `MD12;` (PKT-LSB). Affects every Kenwood HF radio,
Elecraft K-series, Lab599 TX-500, and Flex-family radios using
`KenwoodProtocol` — 27 radios total.

**Fix 2: FT-847 getPTT bit polarity inverted.** Per Hamlib
`ft847.c:1673`:

```c
*ptt = (p->tx_status & 0x80) ? RIG_PTT_OFF : RIG_PTT_ON;
```

Bit 7 SET means PTT OFF, bit 7 CLEAR means PTT ON. Swift had
this inverted — `getPTT()` returned `false` while the radio was
transmitting and `true` while idle. Affects FT-847, FT-847UNI,
mcHF QRP.

**Fix 3: Yaesu newcat GT (AGC) command format completely wrong.**
Prior code emitted 3-digit codes (`GT000`, `GT001`, `GT002`,
`GT003`) with mapping Fast=0, Medium=1, Slow=2, Auto=3. Per
Hamlib `newcat.c:4142-4158`, the correct wire is 2-digit codes
with mapping OFF=00, FAST=01, MEDIUM=02, SLOW=03, AUTO=04. Real
newcat radios reject both the width and the mapping. Affects all
24 modern Yaesu radios (FT-DX10 / FT-DX101(D/MP) / FT-DX1200 /
FT-DX3000 / FT-DX5000 / FT-9000 / FT-450(D) / FT-710 / FT-891 /
FT-950 / FT-991(A) / FT-2000 / FTX-1).

**Fix 4: Yaesu newcat RG (RF gain) missing VFO qualifier.** Prior
code emitted `RG%03d;`. Per Hamlib `newcat.c:4477`:

```c
SNPRINTF(..., "RG%c%03d%c", main_sub_vfo, fpf, cat_term);
```

Correct wire is `RG0%03d;` (main receiver) or `RG1%03d;` (sub).
Query is `RG0;` not `RG;`. Response is `RG0nnn;` with VFO byte
between prefix and value. Affects all 24 modern Yaesu radios.

**Fix 5: Yaesu newcat SH (IF filter / bandwidth) missing VFO
qualifier.** Prior code emitted `SH%02d;`. Per Hamlib
`newcat.c:9205-9218` the format varies per radio family
(`SH00%02d;` for FTX-1/FT-DX10/FT-710, `SH0%02d;` for FT-2000
family, `SH%c%d%02d;` for FT-DX101 with narrow-flag). This fix
emits `SH0%02d;` — the common single-VFO-qualifier form that
works on the broadest set of modern newcat radios. **Shipped in
v1.2.2** as `Quirks.SHCommandStyle` / `filterCommandStyle`,
routing FTDX-10/FT-710/FTX-1 → `SH00`, FTDX-101D/MP/FT-891 →
narrow-flag form, FT-2000/FTDX-3000 → zero-without-qualifier.

**Fix 6: Yaesu newcat RU/RD (RIT/XIT clarifier) format.** Prior
code emitted `RU%+05d;` (signed 5-digit with `+` sign character).
Per Hamlib `newcat.c:2930-2936`:

```c
SNPRINTF(..., "RC%cRU%04ld%c", cat_term, labs(rit), cat_term);
```

Correct wire is:
1. `RC;` clarifier-clear prelude
2. `RU<4-digit-unsigned>;` for positive offsets (direction in
   command letter)
3. `RD<4-digit-unsigned>;` for negative offsets
4. `RT1;` / `RT0;` to enable/disable

Real newcat radios reject the signed form with the `+` sign
character. Affects all 24 modern Yaesu radios that support
RIT/XIT.

**Note on Fix 2 as originally scoped.** The audit report also
flagged Elecraft K2 signal strength (SM vs SM0) as critical. On
inspection, `ElecraftProtocol.getSignalStrength` already handles
this correctly via `isK2 ? "SM" : "SM0"`. The K2 test at
`ElecraftProtocolTests.swift:21` was already passing. Not a bug;
skipped.

**Regression tests added:** 10 new tests in
`YaesuCATProtocolTests` (GT/RG/SH/RU/RD formats) and
`YaesuLegacyCATTests` (FT-847 getPTT polarity) plus updates to
existing `KenwoodProtocolTests.modeMappings` and
`Tier1SafetyFixesTests.kenwoodModeCode9RoundTripsToRTTYR`. Prior
to these regression tests, the buggy behaviors had zero test
coverage — which is why they persisted through the earlier v1.1.2
safety audit.

**Deferred to a future patch release** (medium / low severity;
non-blocking — rolled forward past v1.2.1 (Yaesu binary-CAT
framing fix), v1.2.2 (Yaesu newcat SH per-family dispatch),
v1.2.3 (Yaesu newcat MD qualifier byte), and v1.2.4
(THFamilyCAT step + structural refactor):

- Yaesu newcat MD qualifier byte — **shipped in v1.2.3.**
- Yaesu newcat SH per-family variants — **shipped in v1.2.2.**
- THFamilyCAT step persistence — **shipped in v1.2.4.**
- Kenwood AF gain format variants — TS-450S/TS-690S do not
  expose AF gain via CAT at all per Hamlib (`RIG_LEVEL_AF` not
  in `LEVEL_ALL`). Real fix is a level-capability audit across
  the catalog rather than a wire-format change; deferred to
  v1.3.0 alongside per-level capability flags.
- Kenwood squelch VFO-aware — TS-890S dual-RX needs `SQ1nnn;`
  for sub-receiver.
- TH-D72 power-level API contract (integer watts vs normalized
  0.0-1.0 float).
- THFamilyCAT step persistence (front-panel step changes get
  overwritten by cached snapshot).
- Ten-Tec Orion II setMode missing bandwidth command follow-up.
- Ten-Tec Orion split command shape (`*E` vs Hamlib's `*KV`).
- Ten-Tec legacy S-meter reads 1 byte instead of Hamlib's 3.
- Icom test coverage — 21 StandardIcomCommandSet radios have no
  model-specific tests.
- Yaesu newcat test coverage — RG/GT/SH/RU/RD/AG/etc. now have
  fix-regression tests but not full behavioral coverage.

**Verification:** clean build; **635 tests pass** (was 625;
+10 new). Zero regressions.

## [1.1.3] - 2026-07-24

Additive catalog release. Downstream Swift apps that build radio
pickers or model-name matchers currently hand-maintain parallel
lists of every SwiftRigControl radio, and drift between the app
and the library has caused user-visible bugs (a picker offering a
radio the matcher couldn't find). This release makes
SwiftRigControl the single source of truth for the catalog so
downstream apps can iterate `Vendor.allRadios` instead of
hard-coding arrays.

No behavior changes for connected radios; no removals; no
signature changes.

### Added

- `RadioDefinition.<Vendor>.allRadios` — a `[RadioDefinition]`
  static on each vendor namespace (`Icom`, `Yaesu`, `Kenwood`,
  `Elecraft`, `Xiegu`, `Flex`, `TenTec`, `Lab599`), sorted
  alphabetically by model. Enumerates every shipped radio for that
  vendor. Icom entries are built with each factory's default CI-V
  address; use `withCivAddress(_:)` to override at connect time.

- `RadioDefinition.allSupportedRadios` — top-level `[RadioDefinition]`
  aggregate that concatenates every vendor's `allRadios`. The
  generic in-memory `dummy(name:capabilities:)` factory is
  intentionally excluded (it takes user-supplied name and
  capabilities and has no canonical entry).

- `RadioDefinition.allRadios(for: Manufacturer)` — returns the
  matching vendor's array, or `[]` for `.dummy`.

- `RadioDefinition.withCivAddress(_:)` — returns a copy of an
  Icom definition rebuilt through the same factory with the given
  CI-V bus address. Non-Icom definitions return `self`. Passing
  `nil` restores the model's factory default. Every Icom factory
  populates an internal rebuilder hook that `withCivAddress`
  dispatches to, so both `RadioDefinition.civAddress` **and** the
  underlying `protocolFactory` closure honour the new address —
  a plain struct copy would not (the closure captures the
  address at construction time).

- `RadioDefinition.init` gains an optional
  `civAddressRebuilder:` parameter (default `nil`) that the Icom
  factories use to wire the rebuilder hook. Non-Icom callers can
  ignore it.

### Migration (downstream consumers)

Apps that hand-maintain radio catalogs can now replace:

```swift
// Before
let icomRadios: [RadioDefinition] = [
    .Icom.ic7300(), .Icom.ic7300MK2(), .Icom.ic7600(), /* ... */
]

func matchIcom(_ model: String, civAddress: UInt8?) -> RadioDefinition? {
    if model.contains("7300") { return .Icom.ic7300(civAddress: civAddress) }
    // ...
}
```

with:

```swift
// After
let icomRadios = RadioDefinition.Icom.allRadios

func match(_ model: String, civAddress: UInt8?) -> RadioDefinition? {
    RadioDefinition.allSupportedRadios
        .first { $0.model == model }?
        .withCivAddress(civAddress)  // no-op for non-Icom
}
```

Every future radio added here becomes zero-touch for consumers
that shifted to `allRadios`.

### Tests

- `RadioCatalogDriftTests` — hand-maintained expected model-name
  sets per vendor assert `Set` equality with
  `Vendor.allRadios.map(\.model)`. When someone adds a new radio
  to a vendor's Models file but forgets to register it in
  `RadioDefinition+Catalog.swift`, the test fails until both
  lists agree. Also covers alphabetical sort order, manufacturer
  tagging, `allSupportedRadios` aggregation, `allRadios(for:)`
  dispatch, and the `withCivAddress(_:)` contract (override,
  restore-to-default, non-Icom no-op, and that every Icom
  factory populates its rebuilder).

## [1.1.2] - 2026-07-15

Safety-focused patch release. Started as a fix for the Yaesu HF
serial-framing bug reported downstream (issue #12) and expanded
into a full seven-vendor Hamlib parity audit after several
additional latent bugs were uncovered — including one Kenwood
PTT bug that could key the transmitter on every `setPTT(false)`
call and one that keyed on every `getPTT()` poll. Every finding
in this release is traceable to a Hamlib source-file citation.

### Fixed — safety-critical (PTT / TX-VFO)

- **Kenwood `setPTT(false)` no longer keys the transmitter.**
  Pre-fix code sent `TX0;` for PTT-off, but on Kenwood `TX0;`
  actually means "PTT on via mic port" — the *opposite* of
  releasing PTT. Every call to `setPTT(false)` was keying the
  radio. `setPTT(true)` also sent `TX1;` ("PTT on via data
  port"), which does key but is not the canonical form.
  `setPTT(_:)` now uses bare `TX;` / `RX;` per Hamlib
  `kenwood_set_ptt` (rigs/kenwood/kenwood.c).

- **Kenwood `getPTT()` no longer keys the transmitter on every
  poll.** Pre-fix code sent the `TX;` *set* command to query PTT
  state, then parsed the (nonexistent) response. Every PTT poll
  keyed the radio. `getPTT()` now sends `IF;` and reads byte 28
  of the response per Hamlib `kenwood_get_ptt`.

- **Yaesu `setSplit()` no longer risks TXing on the wrong VFO.**
  Pre-fix code sent `FT0;`/`FT1;` — but on modern Yaesu radios
  `FT` is the *TX-VFO selection* command, not split. Sending
  `FT1;` for "enable split" would silently reassign which VFO the
  radio transmits from. Now uses `ST0;`/`ST1;` per Hamlib
  `newcat_set_split` (newcat.c:8317). On radios that don't
  support `ST` (FT-950/891/991/2000/DX3000/DX5000/DX1200/DX9000),
  the method throws `unsupportedOperation` with a message telling
  callers to use `selectVFO()` instead of silently doing the
  wrong thing.

- **Yaesu `selectVFO()` uses the correct FT encoding per radio.**
  On FT-950 / FT-2000 / FT-DX3000/5000/1200 / FT-991(A) / FT-DX10
  / FT-DX101(D/MP), `FT2;` selects VFO A and `FT3;` selects VFO B
  (`FT0;`/`FT1;` reserved for toggling the TX function). On
  FT-710 / FT-450, the classic `FT0;`/`FT1;` encoding applies.
  On FT-891, the `FT` command doesn't exist at all — the method
  throws. Matches Hamlib `newcat_set_tx_vfo` (newcat.c:8164).

- **Yaesu `getPTT()` recognises `TX2;` and `TX3;` as
  transmitting.** Pre-fix code checked only for `TX1;`, so on
  radios that report PTT-via-data (`TX2`) or PTT-via-CAT (`TX3`)
  the driver misreported the state as RX. A UI that polled PTT
  would show the radio idle while it was actually keyed —
  tempting the operator to hit PTT again. Matches Hamlib
  `newcat_get_ptt` (newcat.c:2282-2295).

### Fixed — per-radio serial framing

- **Per-radio stop bits and hardware handshake now propagate
  through `RigController` into `SerialConfiguration`.** Pre-fix
  code let `SerialConfiguration.init` defaults win (8-N-1, no
  flow control). Correct for Icom CI-V, wrong for every modern
  Yaesu HF radio except FT-710 (needs 8-N-2) and desktop Kenwood
  TS-590/990S/2000/TS-570 (needs RTS/CTS).

- **Serial framing corrected for five additional Kenwood radios**
  the initial fix missed: TS-570D, TS-570S, TH-D72, TH-D72A
  (→ `.kenwoodDesktop`, 8-N-1 + HW), and TS-850S (→ new
  `.kenwoodLegacy`, 8-N-2 + HW). Per Hamlib rigs/kenwood/*.c.

- **Elecraft K2** switched to 8-N-2 per Hamlib `k2.c`. The K2 is
  hardware-verified — its ATmega UART is tolerant of variable
  stop-bit counts, which is why the pre-fix 8-N-1 defaults
  worked. Aligning to Hamlib is safer for sustained rapid-fire
  command sequences. **Hardware-verified status should be
  re-confirmed at 8-N-2 before v1.1.3.**

- **Lab599 TX-500** baud rate corrected from 115200 → 9600.
  Hamlib `tx500.c` locks baud to 9600; the TX-500 firmware
  rejects any other rate, so the pre-fix code left the radio
  completely unresponsive.

- **Yaesu FT-891 `hasSplit` capability corrected to `false`.**
  Per Hamlib newcat.c:516,578 the FT-891 supports neither `ST`
  nor `FT` — there is no CAT path to establish split. The pre-fix
  capability advertised split as available and callers would
  silently fail (or, before the split fix above, mis-key TX-VFO).

### Fixed — protocol correctness

- **Kenwood mode-code table completed.** Mode code `8` (FSK-R /
  RTTY-R) is now mapped to `Mode.rttyR` in both directions —
  pre-fix `kenwoodCodeToMode` treated `8` as an invalid response
  and `modeToKenwoodCode` had no encoder for `.rttyR`. Matches
  Hamlib `rigs/kenwood/ts990s.c:92`.

- **Elecraft K2 post-write delay** increased from 50ms to 100ms
  per Hamlib `k2.c:137` (`post_write_delay = 100`). The pre-fix
  value could drop bytes on the K2's UART under sustained
  command sequences.

- **Ten-Tec Legacy protocol (Jupiter, Pegasus) frequency
  encoding rewritten.** Pre-fix code sent a 6-byte zero-padded
  decimal ASCII string; the Jupiter/Pegasus firmware doesn't
  understand that format and ignored every frequency set. The
  radios use three 16-bit binary tuning factors computed from
  frequency, mode, filter width, PBT, and (for CW) BFO offset.
  Ported directly from Hamlib `tentec_tuning_factor_calc`
  (rigs/tentec/tentec.c:181). Unit-tested against hand-computed
  reference values for USB/LSB/CW/AM. Note: the Ten-Tec Legacy
  protocol is not currently exposed as a public
  `RadioDefinition.TenTec.*` factory, so no consumer was
  affected by the pre-fix bug.

- **Ten-Tec Jupiter/Pegasus baud rate** corrected from 38400 to
  57600 per Hamlib jupiter.c:139 and pegasus.c:75.

### Added

- **`RadioDefinition.SerialDefaults`** — new value type carrying
  termios settings that `defaultBaudRate` does not cover: stop
  bits, parity, and hardware/software flow control. Named
  profiles:
  - `.standard` — 8-N-1, no flow control. Icom, Elecraft K3+,
    TS-480/890S, FT-710, FlexRadio, Xiegu.
  - `.yaesuHFDesktop` — 8-N-2 + RTS/CTS. FT-DX10, FT-DX101(D/MP),
    FT-991(A), FT-891, FT-950, FT-2000, FT-DX1200/3000/5000/9000,
    FT-450(D).
  - `.yaesuHFPortable` — 8-N-2, no handshake. FT-817(D), FT-818,
    FT-857(D), FT-897(D), FT-847, FT-920, FT-100, FT-1000MP.
  - `.kenwoodDesktop` — 8-N-1 + RTS/CTS. TS-590(S/SG), TS-990S,
    TS-2000, TS-570(D/S), TH-D72(A).
  - `.kenwoodLegacy` — 8-N-2 + RTS/CTS. TS-850S.
  - `.elecraftK2` — 8-N-2, no handshake. K2.

- **`RadioDefinition.init(serialDefaults:)`** — new optional
  parameter defaulting to `.standard` for source compatibility.

- **`YaesuCATProtocol.Quirks`** — per-model behavioural quirks
  the shared newcat command set can't express uniformly.
  Captures ST-split support and FT-encoding variants sourced
  from Hamlib newcat.c's `valid_commands` table and
  `newcat_set_tx_vfo` / `newcat_set_split_vfo`. Named profiles:
  `.classic`, `.newcatNoST`, `.newcatWithSTDX`, `.ft710`,
  `.ft450`, `.ft891`. `YaesuCATProtocol.init` gains an optional
  `quirks:` parameter defaulting to `.classic` for source
  compatibility.

- **Ten-Tec radio factories now public.** The
  `TenTecOrionProtocol` and `TenTecLegacyProtocol`
  implementations existed but had no `RadioDefinition.TenTec.*`
  factories, making them unreachable from consumer code. Added:
  `.orion` (TT-565), `.orionII` (TT-599), `.eagle`, `.jupiter`
  (TT-538), `.pegasus` (TT-550). All marked
  `verificationStatus: .definition` — the wire protocols match
  Hamlib byte-for-byte but no radio has been driven against real
  hardware since the v1.1.2 fixes landed.

- **`SerialDefaults.tentecModern`** — 8-N-1 with RTS/CTS
  handshake per Hamlib `rigs/tentec/*.c` (jupiter.c:139-143,
  pegasus.c:75-79, omnivii.c, orion.h:224-229 and :443-448).
  Applied to all newly-exposed Ten-Tec factories.

- **Elecraft K2 response timeout bumped to 2s** (from 1s) per
  Hamlib `k2.c:139` — the K2 can take up to 500ms to complete a
  band-change frequency set, and the previous 1s ceiling risked
  spurious timeouts. K3 and later stay at 1s. `responseTimeout`
  is now per-instance, resolved from `isK2` in
  `ElecraftProtocol.init`.

### Deferred to v1.2.0 (feature release)

- Elecraft K2 extended-power probing (`K22;`) — adds
  higher-resolution power reads on QRO K2s.
- Baud-rate range support on `RadioDefinition` (radios with a
  Hamlib-declared range currently hard-code a single default).

### Audit provenance

This release closes findings from a seven-agent Hamlib parity
audit (Icom, Yaesu, Kenwood + THD72, Elecraft, Xiegu/Lab599/Flex,
Ten-Tec, cross-vendor connect-path safety). Icom, connect-path,
and Ten-Tec Orion vendors passed cleanly. Every fix here is
traceable to a Hamlib source-file citation in code comments.

Tier 2 findings deferred to v1.1.3 (K2 hardware re-verification
at 8-N-2, potential PTT-command variants for specific Kenwood
models, capability-flag audits for definition-only radios).

Tier 3 findings (Ten-Tec Legacy protocol not yet reachable via a
public factory, per-radio baud-rate ranges, additional K3
extended-command probing) are tracked in ROADMAP.md.

## [1.1.1] - 2026-07-10

Patch release fixing a safety-critical bug that keyed Yaesu radios
into transmit on connect.

### Fixed

- **`IOKitSerialPort.open()` now de-asserts DTR and RTS** after
  configuring termios. macOS opens serial ttys with DTR asserted
  by default, and CP210x / FTDI drivers leave RTS in its power-on
  state. Yaesu HF radios (FT-DX10, FT-DX101, FT-991A, FT-891,
  FT-450D, FT-950, FT-2000, FT-DX3000/5000, and many earlier
  models) drive hardware PTT off one of these lines on their CAT
  USB port — so simply opening the port keyed the radio into TX
  and held it there until the USB cable was physically unplugged.
  Clearing `CRTSCTS` in termios only disables *flow-control use*
  of the pins; the fix uses `ioctl(TIOCMBIC, TIOCM_DTR |
  TIOCM_RTS)` to actually drive them low. Reported in issue #11
  after a downstream MacWinlink FT-DX10 report. Safety and
  regulatory concern under FCC §97.213 and equivalent regimes
  worldwide — a CAT library that keys on connect is not fit to
  ship. RTS is preserved when `hardwareFlowControl` is `true`.

### Added

- **`SerialTransport.setDTR(_:)` / `setRTS(_:)`** — public API to
  drive the DTR and RTS modem control lines from the transport
  layer. Since `open()` now de-asserts both lines, callers whose
  device legitimately needs DTR or RTS asserted (some GPS pucks,
  Kenwood TS-590 with DTR-as-PTT configured, external TNCs) can
  opt in explicitly. `IOKitSerialPort` implements via
  `TIOCMBIS` / `TIOCMBIC`; `TCPSerialTransport` is a documented
  no-op; `MockSerialTransport` records calls as `recordedDTR` /
  `recordedRTS` for test assertions.

## [1.1.0] - 2026-05-29

First feature release after the v1.0.6 baseline. Highlights:
vendor-namespace refactor (breaking), TCP transport, FlexRadio
family, targeted serial-port auto-detection. Migration guide
lives at `Documentation/MIGRATION_v1.1.md`.

### Removed (BREAKING)

- **`RadioDefinition.Kenwood.tmd710`** (TM-D710 / TM-D710GA) and
  **`RadioDefinition.Kenwood.tmv71`** (TM-V71 / TM-V71A) — and
  their corresponding `RadioCapabilitiesDatabase.Kenwood.tmd710`
  / `tmv71` caps. Real-hardware testing on 2026-05-29 confirmed
  that `KenwoodProtocol` is wire-incompatible with these radios.
  Both use CR (`\r`) terminator, 9600-baud default, and a
  different command vocabulary (`FO`/`BC`/`MR`/`MS`/`TY` per
  Hamlib `rigs/kenwood/tmd710.c`) — none of which
  `KenwoodProtocol` produces. The previous shipped definitions
  wired both radios to `KenwoodProtocol` and **could never have
  worked**: discovery couldn't find them, and any frequency /
  mode / PTT call would have thrown. Removed rather than ship a
  stub that lies about catalog coverage. A proper
  `TMD710Protocol` is on the v1.2 roadmap; see ROADMAP.md for
  the implementation plan and captured wire bytes. Migration:
  there is no drop-in replacement — pin to v1.0.6 if you
  depend on either radio.

### Fixed (from real-hardware validation, 2026-05-29)

Five radios were re-validated on real hardware as the v1.1.0
release pass: IC-7100, IC-7600, IC-9700, K2, and TH-D72A.
Several pre-existing protocol bugs surfaced during this work
and are fixed in this release.

**Icom CI-V (affects every dual-receiver Icom — IC-7600,
IC-9700, IC-9100, IC-7800, IC-7850/51, IC-910H, …):**

- **`selectVFO(.a)` was sending VFO A code (`0x07 0x00`) on
  dual-receiver radios with `.mainSub` VFO model**, which they
  reject. The Main bank code is `0x07 0xD0`. Fixed by
  delegating to `commandSet.selectVFOCommand(vfo)` — the
  single source of truth that already encodes the correct
  mapping for every `VFOOperationModel`. This unblocked all
  IC-7600 operations (every getFrequency / setFrequency /
  setMode call had been throwing). Regression test:
  `ic7600SelectVFOAUsesMainBankCode`,
  `ic7600SelectVFOBUsesSubBankCode`.

- **Data-mode exit follow-up was using the wrong filter byte.**
  Per Hamlib `icom_set_mode` (icom.c:2637) — "the only good
  combo possible according to manual" — both bytes of the
  `0x1A 0x06` follow-up must be 0 when the data flag is 0.
  The previous impl held the filter at FIL1 (`0x02`); the
  IC-7600 NAKs that. Now sends `[data_flag, data_flag == 0 ?
  0x00 : FIL1]`. Regression test:
  `ic7600ExitDataModeSendsDataFlagOff` extended to pin
  `data[7] == 0x00`.

- **IC-7600 squelch-condition parser was rejecting valid
  replies.** The captured `FE FE E0 7A 15 01 01 FD` parses as
  `command=[0x15, 0x01], data=[0x01]` (per the existing
  hasSubCommand rule for 0x15) — but `getSquelchConditionIC7600`
  required `data.count >= 2`. Relaxed to `>= 1`. Regression
  tests in new file `IC7600ResponseParsingTests.swift`.

- **IC-7600 AGC time-constant reader assumed the wrong frame
  shape** — checked `command.count >= 2` but `CIVFrame.parse`
  doesn't treat 0x1A as a sub-command prefix (only 0x14/0x15/
  0x1C are in that list), so the actual split is
  `command=[0x1A], data=[sub, value]`. Fixed to match.

- **IC-7600 band-edge read marked as `.unsupportedOperation`.**
  Command `0x02` returns a multi-segment payload (per-segment
  IDs, 4-byte BCD freq fields) that doesn't match the
  previously-assumed "5+5 BCD" layout. Hamlib defines
  `C_RD_BAND` but doesn't call it from any rig handler.
  Marked as not-reliably-parseable pending a manual cross-check.

- **IC-9700 dualwatch was sending the wrong wire command.**
  Previous impl sent `0x07 0xC2/0xC3` (the S_DUAL_OFF/S_DUAL_ON
  form HF Icoms use). Per Hamlib `icom_set_func` (icom.c:7263),
  the IC-9100 / IC-9700 / ID-5100 family routes dualwatch
  through `C_CTL_FUNC (0x16) + S_MEM_DUALMODE (0x59)` instead.
  Real radio NAKed the old form. Also added the missing
  `getDualwatchIC9700` reader. Regression tests in new file
  `IC9700ResponseParsingTests.swift`.

- **IC-9700 digital-squelch and satellite-mode readers had
  the same parser-shape bug** as the AGC reader above. Fixed
  both to match `command=[0x16], data=[sub, value]`.

**Elecraft (affects K2 specifically; spot-checked K3/K3S/K4/
KX2/KX3 caps against Hamlib):**

- **K2 signal strength used `SM0;`, but the K2 actually uses
  `SM;` (no main/sub digit).** Per Hamlib `kenwood_get_level`
  (kenwood.c), only TS-590/480/2000 use `SM0` — every other
  Kenwood-derived radio including the K2 uses plain `SM`.
  Fixed; K3/K3S/K4 keep `SM0`. Regression tests:
  `k2SignalStrengthSendsSMNotSM0`, `k3SignalStrengthSendsSM0`.

- **K2 capabilities falsely claimed AM, FM, and RTTY
  support.** Per Hamlib K2_MODES the K2 is CW/CWR/SSB/PKTLSB/
  PKTUSB only — no AM, FM, or RTTY. Real radio silently keeps
  the previous mode on out-of-range requests. Narrowed
  `supportedModes` to match Hamlib + reality.

- **K3 / K3S spot-check found missing FM support** in
  `supportedModes`. K3_MODES (which K3/K3S/K4/KX2/KX3 all
  share per Hamlib k3.c) includes FM, and Elecraft's official
  spec confirms FM on 6m for repeater work. Added.

- **KX2 was missing `.dataLSB`.** Per K3_MODES which the KX2
  inherits. Added.

- **RTTY-R deferred** across the K-family. K3_MODES has both
  RTTY and RTTYR but `ElecraftProtocol.modeToElecraftCode`
  maps `.rtty` to `MD6` only. Per the K3 Programmer's
  Reference (and Hamlib `k3_set_mode`), proper K-series RTTY
  is a two-command sequence: `MD<n>;DT<n>;`. Documented as
  tracked-for-future; not exposed in supportedModes for now.

**Kenwood TH-D72 / TH-D72A (CR-terminated handheld):**

- **`THD72Protocol.getSignalStrength` returned bogus parsed
  data.** Real radio rejects `SM 0\r` with `?\r`. Per Hamlib
  `THD72_LEVEL_ALL` (RFPOWER / SQL / BALANCE / VOXGAIN /
  VOXDELAY only), the TH-D72 has no numeric S-meter via CAT.
  Now correctly throws `.unsupportedOperation` with a message
  pointing callers at the busy-flag query. Caps:
  `supportsSignalStrength: false` (was true).

- **New `THD72Protocol.getBusy(vfo:)`** — the radio's actual
  facility for "is the band squelch-open?". Wire command
  `BY <band>\r`, parses `BY n,m\r` (m=0/1). Tolerates leading
  APRS/NMEA buffer noise.

- **`RadioIdentifyProbe` gained a CR-terminated probe path**
  routed for TH-handheld family radios (TH-D72/D74/D75). The
  existing semicolon-`ID;` probe was structurally wrong for
  these radios — they use `\r` per Hamlib's `EOM_TH` and
  reply with an alphabetic model name (`ID TH-D72\r`) rather
  than the numeric `ID017;` of HF Kenwoods. Real radio
  validated end-to-end via the new `THD72Validator`.

- **Race-condition fix in `RadioDiscovery.defaultProbe`.** The
  previous `defer { Task { await port.close() } }` form
  spawned a detached close task that raced against the next
  probe iteration's `open()`, producing spurious EBUSY errors
  on Silicon Labs CP210x adapters. Closes synchronously now.

**Verified-radio promotions:**

- **TH-D72 / TH-D72A** marked `verificationStatus: .hardware`
  (was `.definition`) after the full validator run completed
  6/6 with PTT keyed into a dummy load.

**New hardware validators in Tools/SwiftRigControlTools:**

- `THD72Validator` — frequency, mode, VFO, power, PTT, busy
- Existing IC-7100 / IC-7600 / IC-9700 / K2 validators
  updated with corrected per-radio test data (the IC-9700
  attenuator/preamp ranges, K2 mode list, IC-7600 squelch
  test mode-restore, etc.).

### Added

- **Targeted auto-detection** — new `RadioDiscovery` actor under
  `Sources/RigControl/Discovery/` answers "which serial port is my
  radio on?" without scanning every vendor at every baud. Two
  entry points:
  - `RadioDiscovery.detect(_ radio:)` — single radio, returns
    the first port whose identify matches.
  - `RadioDiscovery.detect(_ radios:)` — multi-radio overload
    for apps that support several rigs at once. Probes are
    sequential; a port that already matched a previous radio is
    skipped for subsequent candidates.
  Each port is probed at the radio's `defaultBaudRate` with the
  appropriate vendor identify query — `0x19 0x00` to the radio's
  CI-V address for Icom; `ID;` for Kenwood / Yaesu / Elecraft /
  Xiegu / Lab599 / Flex. Returns `DetectedPort` with port path,
  baud rate, the matched radio definition, and the raw identity
  response. Ten-Tec is currently skipped (no standard identify);
  the dummy radio is also a no-op. The port enumerator and probe
  function are both injectable via `RadioDiscovery.init`, so
  apps and tests can drive discovery without touching `/dev/`.
- 9 new tests in `RadioDiscoveryTests` covering single + multi
  radio matching, wrong-radio rejection, port-exclusivity in the
  multi-radio path, USB-serial port ranking, and the
  Kenwood-family `ID###;` parser at every published model-ID
  shape.
- **TCP serial transport** — new `TCPSerialTransport` actor under
  `Sources/RigControl/Transport/`, conforming to `SerialTransport`.
  Backed by Network.framework's `NWConnection`; zero new
  third-party dependencies. The underlying `CATProtocol`
  implementations cannot tell whether their bytes come from a USB
  serial port or a TCP socket, so any text-based vendor protocol
  works unchanged.
- **`ConnectionType.tcp(host:port:)`** — pair any radio
  definition with a TCP endpoint instead of `/dev/cu.*`. Use for
  Flex 6000-series radios (SmartSDR on port 4992) and for
  bridging to a remote `rigctld` / `RigControlServer` (port
  4532). The `defaultBaudRate` field is ignored for TCP
  connections.
- **FlexRadio family** — three definition-only radios under a new
  `.Flex` namespace and `.flex` `Manufacturer` case, all driven
  by the existing `KenwoodProtocol`:
  - `.Flex.flex6000` — Flex 6000-series (6300/6400/6500/6600/6700)
    via SmartSDR's TCP CAT bridge. Cross-checked against Hamlib
    `kenwood/flex6xxx.c` (`RIG_MODEL_F6K`,
    `.port_type = RIG_PORT_NETWORK`). Pair with
    `ConnectionType.tcp(host: …, port: 4992)`.
  - `.Flex.powerSDR` — PowerSDR (FlexRadio Systems / Apache Labs)
    via virtual serial CAT. Superset of Flex 6000 caps: adds VOX,
    ANF, MUTE, TUNER function bits and RF-power / SWR meter
    support per Hamlib `POWERSDR_*` macros.
  - `.Flex.thetis` — Thetis (TAPR) open-source PowerSDR fork.
    Same CAT surface as PowerSDR.
  All three are **definition-only** — no field validation against
  real hardware. Issue reports welcome.
- 15 new tests across `TCPSerialTransportTests` (loopback
  echo server: connect, write/read round-trip, partial-frame
  buffering, read timeout, flush, refused / unroutable connect)
  and `FlexRadioDefinitionsTests` (caps shape, mock connect,
  manufacturer brand tag).

### Changed (BREAKING — flat names replaced by vendor namespaces)

- **Radio definitions and capability presets are now organized
  under vendor namespaces** on `RadioDefinition` and
  `RadioCapabilitiesDatabase`. The flat `icomXxx`, `yaesuXxx`,
  `kenwoodXxx`, `elecraftXxx`, `xieguXxx`, and `lab599Xxx`
  members were removed and replaced with namespaced forms
  (`.Icom.ic7300()`, `.Yaesu.ftdx10`, `.Kenwood.ts890S`,
  `.Elecraft.k3`, `.Xiegu.g90`, `.Lab599.tx500`). The radio
  identity is unchanged; only the spelling moves. Icom factories
  still accept an optional CI-V address
  (`.Icom.ic7600(civAddress: 0x7B)`).

  **Migration**: search-and-replace at call sites.
  ```swift
  // before
  let rig = try RigController(radio: .icomIC7300(), …)
  let caps = RadioCapabilitiesDatabase.yaesuFTDX10
  // after
  let rig = try RigController(radio: .Icom.ic7300(), …)
  let caps = RadioCapabilitiesDatabase.Yaesu.ftdx10
  ```

  The `IcomRadioModel` enum cases (e.g. `.ic7300`, `.ic9700`)
  are unchanged — those identify radios *inside* the Icom
  CI-V protocol implementation, not the public catalog. Function
  and VFO-operation preset sets (`.icomIC7600Funcs`,
  `.icomStandard`, `.yaesuStandard`, etc.) on `Set<RigFunction>`
  / `Set<VFOOperation>` are also unchanged.

### Removed (BREAKING for callers using these specific radios)

- **`RadioDefinition.icomIC9000()`** factory and supporting
  `IcomRadioModel.ic9000` enum case + cap struct. After
  verification with the manufacturer, the IC-9000 does not
  exist as an Icom amateur product — no manufacturer page, no
  Hamlib entry, and the SwiftRigControl definition's
  description had been copy-pasted from the IC-9100. The CI-V
  address was a duplicate of the IC-910H's. Callers using
  `.icomIC9000()` should switch to `.icomIC910H()` (the actual
  satellite transceiver at CI-V 0x60) or `.icomIC9100()` (the
  HF/VHF/UHF satellite transceiver at 0x7C), depending on
  which physical radio they own.

- **`RadioDefinition.icomIC2820H()`** factory and supporting
  `IcomRadioModel.ic2820h` enum case + cap struct. The
  IC-2820H is a real product (2007 dual-band FM mobile with
  D-STAR), but it does **not** expose a CAT control surface —
  its serial port is used only for cloning (via Icom's
  CS-2820 software) and as a packet-TNC interface. Hamlib
  also does not support it. SwiftRigControl shipping the
  definition implied capabilities that don't exist on the
  wire. Callers who wanted memory-bank programming should use
  Icom's CS-2820 cloning software directly.

### Changed

- **IC-7850 / IC-7851 documentation clarified.** The two enum
  cases are both retained because the model name on the front
  panel matters for UI display, but the IC-7850's doc comment
  now explicitly notes it is the 50th-anniversary limited
  edition (≈150 units worldwide, late 2014) with functionally
  identical internals to the IC-7851 production model. Both
  resolve to CI-V 0x8E and share the same command set. Hamlib
  uses one entry (`RIG_MODEL_IC785x`) for both.

- **TH-D75 documentation marked as reverse-engineered.** The
  TH-D75A is a real Kenwood product (announced Hamvention
  2024, shipping mid-2024), but Kenwood doesn't publish a PC
  command reference. SwiftRigControl's CAT surface for this
  radio is inferred from the TH-D74's community-derived
  command set; specific commands have not been
  hardware-verified. The doc comment now explicitly notes
  this and warns that the TH-D75 supports only USB-C virtual
  COM and Bluetooth SPP — RS-232 over a USB-serial adapter
  will not work.

### Fixed
- **IC-9700 / IC-705 noise blanker level was being encoded with
  reversed bytes and could emit invalid BCD.** The setter at
  `IcomCIVProtocol+NoiseControl.swift:143` inlined its own BCD
  math instead of calling the shared
  `BCDEncoding.encodePower(_:)` helper. The inlined math
  emitted bytes in little-endian order (`[tens-ones, hundreds]`
  instead of Icom's canonical big-endian `[hundreds, tens-ones]`)
  *and* produced invalid BCD digits for levels > 99 — e.g. a
  level of 128 emitted `[0xC8, 0x01]` where `0xC` is not a
  valid BCD digit. The reader had the matching inverse error,
  so round-trips via SwiftRigControl appeared self-consistent
  while the radio actually held a value off by a factor of
  10 or 100 from what the operator requested. The fix calls
  `BCDEncoding.encodePower` / `decodePower` — the same helpers
  IC-7100's NB level setter and the NR level setter already
  use (introduced in commit `b2f2ca4`). Four protocol-level
  tests in `IcomNoiseBlankerTests` lock in the wire bytes for
  levels 50, 128, and 255 to prevent regression.

- **IC-7600 (and IC-9100, IC-9700) DATA-USB / DATA-LSB / DATA-FM
  modes were not being engaged.** Previously these non-targetable
  radios received only the base mode set (`0x06 [mode, filter]`)
  with `filter=0x00` as a DATA marker — but the IC-7600 family
  does not interpret filter=0x00 as a DATA-mode signal. Per
  Hamlib `icom_set_mode` (rigs/icom/icom.c:2494), every Icom
  with `data_mode_supported = 1` that isn't covered by the
  targetable `0x26` command needs a separate `0x1A 0x06
  [data_flag, filter]` frame after the base mode set. That path
  was previously hardcoded to fire only on IC-7100/IC-705; it
  now fires on every non-targetable radio with data-mode
  support. Symptom: SwiftRigControl-backed apps (like
  MacWinlink) requesting `.dataUSB` on an IC-7600 ended up with
  the radio in plain USB instead.
- **Exiting DATA mode now clears the DATA sub-mode bit.**
  Going from DATA-USB back to plain USB previously left the
  radio stuck in DATA on the affected radios. The fix sends
  `0x1A 0x06 [0x00, filter]` to clear the bit, matching Hamlib.

### Added
- **Compound VFO operations** (Hamlib parity, item 1 of v1.1).
  New `RigController.performVFOOperation(_:)` exposes the
  one-tap operations every modern radio's front panel has:
  `.exchange` (A↔B swap), `.copyVFO` (A→B copy),
  `.vfoToMemory` / `.memoryToVFO`, `.memoryClear`, `.tune` (ATU
  cycle), and `.stepUp`/`.stepDown`/`.bandUp`/`.bandDown` for
  text-protocol radios. Mirrors Hamlib's `RIG_OP_*` bitfield.
  Per-radio capability gated by
  `RigCapabilities.supportedVFOOperations`. Wire commands
  cross-checked against `rigs/icom/icom.c::icom_vfo_op`,
  `rigs/kenwood/kenwood.c::kenwood_vfo_op`,
  `rigs/yaesu/newcat.c::newcat_vfo_op`.

- **Function toggles** (Hamlib parity, item 2 of v1.1). New
  `RigController.setFunction(_:enabled:)` /
  `getFunction(_:)` expose 21 on/off bits curated from
  Hamlib's `RIG_FUNC_*` universe: compressor, VOX, CTCSS
  tone/squelch, lock, ATU enable, auto/manual notch, satellite
  mode, monitor, AFC, beat cancel, NB2, APF, reverse split,
  dual watch, diversity, mute, scope, scan resume, voice
  squelch. Per-radio capability gated by
  `RigCapabilities.supportedFunctions`. Verified Icom radios
  (IC-7100, IC-7600, IC-7300, IC-7610, IC-705, IC-9700,
  IC-7760, IC-7300MK2) seeded from their respective Hamlib
  `IC*_FUNCS` masks.

- **Secondary level controls** (Hamlib parity, item 3 of
  v1.1). Six new per-trait protocols: `SupportsMicGain`,
  `SupportsCompressorLevel` (level, distinct from the on/off
  function toggle), `SupportsMonitorGain`, `SupportsVOXGain`,
  `SupportsVOXDelay`, `SupportsIFShift`. Per-vendor wire
  implementations for Icom CI-V (0x14 sub-cmd family), Kenwood
  text (MG/PL/ML/VG/VD/IS), and Yaesu newcat (MG/PL/ML0/VG/
  VD/IS0).

- **rigctld bridge: `vfo_op` command** (Hamlib `G` /
  `\vfo_op`). Maps all Hamlib VFO-op tokens (CPY, XCHG, FROM_VFO,
  TO_VFO, MCL, UP, DOWN, BAND_UP, BAND_DOWN, TUNE, TOGGLE) to
  `performVFOOperation()`. Tools like WSJT-X that send these
  tokens now work without further client changes.

- **rigctld bridge: 21 new `set_func`/`get_func` tokens**.
  COMP, VOX, TONE, TSQL, LOCK, TUNER, ANF, MN, SATMODE, MON,
  AFC, BC, NB2, APF, REV, DUAL_WATCH, DIVERSITY, MUTE, SCOPE,
  RESUME, VSC, on top of the existing SBKIN/FBKIN.

- **rigctld bridge: 6 new `set_level`/`get_level` tokens**.
  MICGAIN, COMP, MONITOR_GAIN, VOXGAIN, VOXDELAY, IF_SHIFT.
  (IF_SHIFT named distinctly to avoid collision with the
  pre-existing IF=IFFILTER token — vendor extension to
  Hamlib's `RIG_LEVEL_IF`.)

- **Seven new radio definitions** (Hamlib parity, item 4 of
  v1.1). Cross-checked against the corresponding Hamlib
  `rigs/icom/` and `rigs/kenwood/` source files:
  - **Icom ID-31A/E** (2012 single-band UHF D-STAR HT).
  - **Icom ID-51A/E** and ID-51A Plus2 (2012/2016 dual-band V/U
    D-STAR HT).
  - **Icom ID-52A/E** and ID-52A Plus2 (2020/2024 dual-band V/U
    D-STAR HT — successor to ID-51).
  - **Icom IC-92AD / IC-E92D** (2008 dual-band D-STAR HT —
    predecessor to ID-51).
  - **Icom IC-R30** (2018 wideband digital handheld receiver,
    100 kHz–3.3 GHz).
  - **Kenwood TH-D75A** (2023 tri-band D-STAR/APRS HT —
    successor to TH-D74).
  - **Lab599 TX-500** (modern portable HF transceiver — uses
    Kenwood-compatible CAT, introduces new manufacturer brand
    tag `RadioDefinition.Manufacturer.lab599`).

  All seven are definition-only (`VerificationStatus.definition`)
  — definitions match the manufacturer's CAT documentation and
  Hamlib precedent, but behavior is not field-validated. Each
  has a smoke test confirming it constructs and connects via
  the mock transport.

### Changed
- **`setPower` parameter renamed** from `watts` to `level` across
  `CATProtocol`, every conformer (`IcomCIVProtocol`,
  `YaesuCATProtocol`, `KenwoodProtocol`, `THD72Protocol`,
  `ElecraftProtocol`, `DummyCATProtocol`), and `RigController`.
  Reason: the parameter was misleadingly named — Icom radios
  accept a 0–255 percentage scale (`PowerUnits.percentage`), not
  watts. The new name is unit-neutral; callers should consult
  `RigCapabilities.powerUnits` to interpret. Most call sites use
  the unlabeled form (`rig.setPower(50)`) and are unaffected. The
  labeled form (`rig.setPower(watts: 50)`) is preserved by a
  `@available(*, deprecated, renamed:)` shim — callers see a
  warning, code keeps compiling.

### Changed
- **Typed `VendorExtensions` enum + `rawProtocol` rename (Phase 5.2).**
  New `RigController.vendorExtensions: VendorExtensions` returns
  a discriminated enum carrying the concrete protocol actor for
  the radio's vendor. Pattern-match instead of casting:

  ```swift
  // Before:
  if let icom = await rig.protocol as? IcomCIVProtocol {
      try await icom.setAttenuatorIC9700(.dB12)
  }

  // After:
  if case .icom(let icom) = await rig.vendorExtensions {
      try await icom.setAttenuatorIC9700(.dB12)
  }
  ```

  The discriminated enum gives the compiler switch-exhaustiveness
  — adding a new vendor case forces every call site to handle it
  (or explicitly opt out via `default:`).

  **`RigController.protocol` renamed to `RigController.rawProtocol`**
  (hard rename, no deprecation shim). The accessor still returns
  the type-erased protocol actor for cases the vendor-extensions
  enum doesn't cover (hardware validators that touch per-model
  methods, custom simulators), but is now explicitly documented
  as an unversioned escape hatch. Internal callers across Tests,
  Tools, Examples and the IFFilter doc-comment example all
  updated to the new name (50+ call sites).

  Curated per-vendor facades (e.g. an `IcomExtensions` wrapping
  only "common" methods) were considered and deliberately not
  shipped — they'd commit us to a forever subset we don't have
  data to design well yet. The whole concrete protocol actor is
  accessible through `vendorExtensions`, which is the same level
  of surface apps had before, now typed.

  6 new tests in `VendorExtensionsTests` cover enum-case
  dispatch per vendor, `rawProtocol` identity stability,
  agreement between the two access paths, and the switch-
  exhaustiveness compile-time guard.

- **`CATProtocol` split into capability traits (Phase 5.1).** The
  fat protocol that carried ~40 methods with default-throw
  extensions has been refactored into a narrow universal core
  (frequency, mode, PTT, VFO, connect/disconnect) plus 21
  focused trait protocols (one per feature group:
  `SupportsPower`, `SupportsSplit`, `SupportsAGC`,
  `SupportsTXMeters`, `SupportsCWKeyer`, `SupportsAntenna`,
  `SupportsScanning`, … — all `Supports<Feature>`-named under
  `Sources/RigControl/Core/CATProtocolTraits.swift`).

  Each concrete protocol now declares its supported features in
  its conformance list — `IcomCIVProtocol`'s line carries 21
  traits, `THD72Protocol`'s carries 3. Adding a new conformer
  no longer means inheriting a throwing default for every
  feature; the conformer opts in to exactly what it implements,
  and the compiler enforces that.

  `RigController` accessors now dispatch via
  `try requireTrait((any SupportsX).self, named: "…")`. The
  error message produced when a trait isn't conformed matches
  what the old default-throw extension produced, verbatim — so
  app code that catches `RigError.unsupportedOperation` and
  matches on the message string sees no behavior change. The
  150+ existing tests pass without modification.

  This is a one-time architectural refactor done while the
  library still has only one external user. The cost is paid
  here so third-party adopters never have to migrate later.

### Added
- **Rigctld bridge coverage (Phase 4.5).** The `rigctld`-compatible
  TCP server now speaks every Hamlib command that maps onto the
  Phase 4.1–4.4 features added above. Apps that drive
  SwiftRigControl-backed radios through `rigctl` (or via WSJT-X,
  fldigi, JS8Call, etc.) get the same surface they'd see talking
  to a real Hamlib build:

  - `get_level SWR / ALC / RFPOWER_METER / RFPOWER_METER_WATTS /
    COMP_METER / VD_METER / ID_METER` — TX-meter readings,
    each formatted per Hamlib's `RIG_LEVEL_*` float semantics.
  - `set_level / get_level KEYSPD` and `CWPITCH` — CW keyer.
  - `set_func / get_func SBKIN` and `FBKIN` — semi / full
    break-in. New `setFunc` / `getFunc` commands; other
    function bits return `.notImplemented`.
  - `set_ant / get_ant` — antenna selection. `get_ant` returns
    the four-field Hamlib format `AntCurr Option AntTx AntRx`.
  - `scan VFO/MEM/SLCT/PRIO/PROG/DELTA/STOP` — case-insensitive
    scan control; the per-channel arg is parsed and ignored
    (matches `CATProtocol.startScan`'s shape).
  - `send_morse <text>` and `stop_morse` — radio-generated CW.
    Multi-word messages survive the tokenizer.

  All wire formats cross-checked against Hamlib's
  `~/Developer/hamlib/src/misc.c` `rig_strlevel` table and
  `tests/rigctl_parse.c` short-command table.

  35 new tests across `RigctldParserTests` (13) and
  `RigctldHandlerTests` (22) — parser shape, handler routing,
  Hamlib format parity (SWR ratio, watts, dB, volts, amps),
  case insensitivity, error mapping for bogus scan kinds and
  unknown function names.

- **Antenna selection API (Phase 4.4).** Two new accessors on
  `CATProtocol` and `RigController`:
  - `selectAntenna(_ index: Int)` — choose ANT 1 / ANT 2 / etc.
  - `antenna()` — read the currently-selected antenna

  Indexing is 1-based to match operator and front-panel labels.
  New `RigCapabilities.antennaCount` carries both the
  "supports selection" bit and the upper bound on valid
  indices; default `1` (single fixed jack).

  Per-radio promotion cross-checked against Hamlib's
  per-radio `*_ANTS` macros:
  - IC-7100: 2 (HF jacks; VHF/UHF fixed)
  - IC-7600: 2
  - IC-9700: 1 (per-band hardware jacks; no SW selection)
  - K2: 2 (requires KAT-2 internal tuner or KAT100 external;
    radios without the tuner installed see `commandFailed` at
    runtime)

  Implementations:
  - `IcomCIVProtocol+Antenna.swift` uses `C_CTL_ANT` (`0x12`)
    with 0-based byte on the wire (matching Hamlib's
    `icom_set_ant`).
  - `ElecraftProtocol+Antenna.swift` uses the Kenwood-derived
    `AN<n>;` form for the K2. K2 SET commands don't echo, so
    the implementation skips the ACK wait on the K2 path
    (matches the existing `setPower` pattern).

  Band-stacking register read/write was scoped in but deferred —
  Hamlib only models band-select, and the richer per-band
  registers vary in poorly-documented ways. Tracked.

  12 new tests in `AntennaTests` cover dummy roundtrip,
  single-antenna unsupported, out-of-range invalid parameter,
  before-connect throws, antennaCount clamp, all four verified
  radios' capability promotion, and Icom protocol-level gating.

- **Scanning API (Phase 4.3).** Two new accessors on `CATProtocol`
  and `RigController`:
  - `startScan(_:)` — start a scan of the requested kind
  - `stopScan()` — abort any scan in progress

  New `ScanKind` enum covers all six Hamlib `RIG_SCAN_*` modes:
  `.vfo`, `.memory`, `.selectedMemory`, `.priority`, `.programmed`,
  `.deltaF`. The enum's doc comment carries a per-verified-radio
  support matrix.

  Six new capability flags on `RigCapabilities` (one per scan
  kind) mirror Hamlib's bitfield. Per-radio promotion for
  IC-7100 / IC-7600 / IC-9700 cross-checked against the matching
  `IC{model}_SCAN_OPS` macros in `rigs/icom/`.

  `IcomCIVProtocol` implementation uses CI-V `0x0E` (C_CTL_SCAN)
  with sub-commands `0x00`–`0x03` per `icom_defs.h`. Unlike
  Hamlib, does not silently change the radio's VFO/MEM mode under
  the user — callers must select the appropriate state first.

  `DummyCATProtocol` tracks active scan state with a new
  `activeScan` test helper.

  10 new tests in `ScanningTests` cover roundtrip, replacement
  semantics, idempotent stop, before-connect throws, per-kind
  capability gating, and the three Icom per-radio matrices.

- **CW keyer API (Phase 4.2).** Six new typed accessors on
  `CATProtocol` and `RigController`:
  - `setCWSpeed(_:)` / `cwSpeed()` — keyer WPM
  - `setCWPitch(_:)` / `cwPitch()` — sidetone Hz
  - `setBreakIn(_:)` / `breakIn()` — `BreakInMode.off`/`.semi`/`.full`
  - `sendCW(_ text:)` — text → Morse via the radio
  - `stopCW()` — abort transmission

  Three new typed value wrappers — `CWSpeed`, `CWPitch`,
  `BreakInMode` — replace raw `Int`/`Bool` arguments. `CWSpeed`
  and `CWPitch` clamp to the supported range (6–48 WPM, 300–900 Hz)
  on construction and accept integer literals
  (`rig.setCWSpeed(28)`).

  Two new capability flags on `RigCapabilities`:
  `supportsCWKeyer` (speed/pitch/break-in) and `supportsSendCW`
  (text→CW). All three hardware-verified Icoms opt in; per-radio
  promotion cross-checked against Hamlib's `IC{model}_LEVEL_ALL`
  macros and `send_morse` op.

  `IcomCIVProtocol` implementation uses byte-identical encoding
  to Hamlib's `rigs/icom/icom.c`:
  - WPM via the full 43-entry `cw_lookup` table.
  - Pitch via the linear formula
    `icom_byte = round((Hz − 300) × 255 / 600)`.
  - Break-in via `0x16 0x47` with payload `0x00`/`0x01`/`0x02`.
  - Send via `0x17` (ASCII, truncated to 30 chars).
  - Stop via `0x17` with payload `0xFF`.

  `DummyCATProtocol` holds CW state with sensible defaults
  (28 WPM, 600 Hz, semi break-in) plus `lastSentCW` and
  `isSendingCW` test/preview helpers.

  23 new tests cover value-wrapper clamping, full Hamlib
  `cw_lookup` parity at every breakpoint, pitch formula
  round-trips, dummy state roundtrip, ASCII truncation, non-ASCII
  stripping, capability gating, and before-connect throws.

- **Subscriber-registration race fix and documentation.**
  `RigController.events` registers new subscribers via a detached
  `Task` (so the accessor can be `nonisolated` and called from
  any context). Under parallel test load this can lag the first
  emission; the events doc comment now documents this caveat
  with the recommended subscribe-in-init pattern. The
  pre-existing `pttPolledChangesEmit` test that was sensitive to
  this race has been rewritten to follow the documented pattern.

- **TX-side metering API (Phase 4.1).** Six new typed accessors
  on `CATProtocol` and `RigController`:
  - `getRFPowerOut()` / `rfPowerOut()` — RF power output
  - `getSWR()` / `swr()` — SWR
  - `getALC()` / `alc()` — ALC
  - `getComp()` / `comp()` — speech compressor
  - `getVoltage()` / `voltage()` — supply voltage
  - `getCurrent()` / `current()` — supply current

  Each returns a new `MeterReading` value type with the raw byte
  the radio sent, a normalised 0..1+ representation suitable for
  UI bars, and a typed physical-unit accessor (`watts`,
  `swrRatio`, `volts`, `amps`, `dB`). Calibration curves are
  transcribed from Hamlib's `icom_default_*_cal` tables so
  Swift readings match Hamlib's exactly on Icom radios.

  Six new capability flags on `RigCapabilities`
  (`supportsRFPowerMeter`, `supportsSWRMeter`, `supportsALCMeter`,
  `supportsCompMeter`, `supportsVoltageMeter`,
  `supportsCurrentMeter`) — all default `false`. The three
  hardware-verified Icoms (IC-7100, IC-7600, IC-9700) opt into
  all six; per-radio promotion cross-checked against the
  matching Hamlib `IC{model}_LEVEL_ALL` macro. Calling an
  unsupported meter throws `RigError.unsupportedOperation`.

  `DummyCATProtocol` ships with sensible idle defaults (RF
  power 0, SWR 1:1, voltage ~13.8 V, current ~1 A) and a
  `simulateMeter(_:raw:)` test/preview helper so SwiftUI
  previews can render meaningful meter UI without hardware.

- **Hosted DocC site** at
  https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/
  — generated and published on every push to `main` by the
  existing CI workflow. PR builds and tag builds still compile
  docs (with `--warnings-as-errors`) but don't deploy. The DocC
  build now uses `--transform-for-static-hosting
  --hosting-base-path SwiftRigControl` so links work under the
  sub-path GitHub Pages serves us at. README gained a Docs badge
  and a paragraph at the top of the Documentation section.
- **SwiftDocCPlugin** (Apple, build-time only) declared as the
  package's first external dependency. Enables
  `swift package generate-documentation` for CI and local doc
  builds. Not linked into any product; downstream consumers pay
  one extra `git fetch` at resolve time and nothing else.
  CLAUDE.md's "no external dependencies" rule was updated to
  document the build-time-plugin exception.
- **CI doc gates.** `.github/workflows/ci.yml` now runs the
  inheritance-aware public-symbol audit
  (`Scripts/check-public-docs.py`) as the first gate and a
  `--warnings-as-errors` DocC build later in the pipeline. Doc
  regressions surface before the longer build/test steps.
- **`Package.resolved` is no longer tracked.** Library convention:
  consumers should resolve fresh against the package's version
  requirements. `docs-build/` (local DocC output) is also ignored
  now.
- **Symbol-level DocC sweep.** Every public declaration in
  `Sources/RigControl/` now has a doc comment, or inherits one
  from a `CATProtocol` / `SerialTransport` / `CIVCommandSet`
  requirement (DocC handles inheritance automatically). Net
  additions: `SerialConfiguration` parity/init,
  `RadioDefinition.Manufacturer`, the new Phase 2
  `PollingConfiguration` and `HealthMonitorConfiguration` /
  `RetryPolicy` fields, and a long tail of struct inits.
- **`Scripts/check-public-docs.py`** — inheritance-aware audit
  script that walks `Sources/RigControl/`, reports any public
  declaration without a `///` doc comment, and exits non-zero
  when issues remain. Ready for CI wiring in the next commit.
- **DocC catalog (`Sources/RigControl/RigControl.docc/`)** with a
  curated landing page (every top-level public symbol grouped by
  topic) plus five articles: Getting started without hardware,
  Reactive state and the events stream, Verification status,
  Adding a new radio, and Migrating from Hamlib. Xcode users get
  inline Quick Help and the Documentation Viewer immediately;
  GitHub Pages hosting lands in a follow-up commit.
- **Connection-health monitor (`startHealthMonitor` /
  `stopHealthMonitor`).** Periodic `getFrequency` heartbeat at the
  configured `heartbeatInterval` (default 5 s). After
  `degradeAfter` consecutive failures (default 3), transitions
  the connection to `.degraded(reason:)`; a subsequent successful
  probe transitions back to `.connected`. Optional `RetryPolicy`
  drives automatic reconnection with exponential backoff —
  `initialDelay × multiplier^(attempt-1)`, capped at `maxDelay`,
  bounded by `maxAttempts` (nil = retry forever). State
  transitions fan through the same `events` stream as setter and
  polling events. `disconnect()` stops the monitor automatically.
  New `isMonitoringHealth` accessor.
- **`RigController.HealthMonitorConfiguration` / `RetryPolicy`
  structs** for tuning. Auto-reconnect is opt-in (`retryPolicy`
  defaults to nil) — apps that want manual reconnect can subscribe
  to `.degraded` and call `connect()` themselves.
- **`DummyCATProtocol.simulateFailure(_:)` test helper** that flips
  the dummy into "always-throw" mode and back. Used by the
  health-monitor tests to exercise failure paths deterministically;
  also useful for app-side integration tests that need to simulate
  "the radio went away."
- **Polled state broadcaster (`startPolling` / `stopPolling`).**
  Read-only state the radio doesn't push (signal strength,
  front-panel-driven frequency/mode/PTT changes) can now be
  sampled on a configurable cadence and fanned through the same
  `events` stream as setter-driven changes. New
  `PollingConfiguration` struct exposes per-field intervals with
  sensible defaults (200 ms S-meter, 1 s frequency, 2 s mode,
  100 ms PTT) plus `.uniform(every:)` and `.disabled`
  convenience helpers. Emission policy: `signalStrength` emits
  every poll; `frequency` / `mode` / `ptt` emit only on actual
  change. `disconnect()` stops polling automatically. Transient
  per-cycle errors are swallowed so a single timeout doesn't
  kill the poller. New `isPolling` accessor.
- **Push-style event stream (`RigController.events`).** New
  `AsyncStream<RigStateEvent>` that fires whenever a `set*` call
  on `RigController` succeeds. SwiftUI apps can drive `@Observable`
  view models from the stream with no polling loop in user code.
  Multiple subscribers are supported (each `events` access returns
  a fresh stream; the controller fans events out). Per-subscriber
  `.bufferingNewest(64)` policy bounds memory; subscribers
  auto-deregister on cancellation. New subscribers see a replay of
  the current connection state so views that subscribe lazily get
  the right initial value.
- **`RigStateEvent` enum** with cases for frequency, mode, PTT,
  VFO, power, split, RIT/XIT, signal strength, AGC, NB, NR, IF
  filter, level controls (unified via a `LevelKind` discriminator),
  power state, and connection-state transitions. Equatable +
  Sendable.
- **`ConnectionState` enum** (`.disconnected`, `.connecting`,
  `.connected`, `.degraded(reason:)`, `.reconnecting(attempt:)`).
  Phase 2.1 emits the first three; `.degraded` and `.reconnecting`
  are populated by Phase 2.3's connection-health monitor.
- `Examples/BasicUsage/DummyRadioExample.swift` gained an inline
  `@Observable` SwiftUI view-model pattern showing the
  event-stream consumption idiom.

### Removed
The items below are source-breaking *in the strict sense*, but each
had carried a formal `@available(*, deprecated)` marker since
v1.0.x. Callers who heeded the deprecation warnings are already
migrated. The next release will stay in the **v1.0.x** line per
project policy: breaking changes are gated by a formal deprecation
period, not by a major-version bump.

- `IcomCIVProtocol.init(transport:civAddress:capabilities:)` — the
  legacy two-arg-plus-caps initializer deprecated since v1.0.x.
  **Migration:** pass an explicit command set.
  ```swift
  // Before
  let proto = IcomCIVProtocol(
      transport: transport,
      civAddress: 0xA2,
      capabilities: .full
  )
  // After
  let proto = IcomCIVProtocol(
      transport: transport,
      civAddress: 0xA2,
      radioModel: .ic9700,
      commandSet: StandardIcomCommandSet(civAddress: 0xA2),
      capabilities: .full
  )
  ```
  In most cases you should not be calling this initializer
  directly — use `RadioDefinition.icomIC9700()` (etc.) and let
  `RigController` build the protocol for you.
- Six deprecated `RadioDefinition` static properties:
  `.icomIC9700`, `.icomIC7300`, `.icomIC7600`, `.icomIC7100`,
  `.icomIC7610`, `.icomIC705`. **Migration:** add `()` —
  `.icomIC9700()`, `.icomIC7600()`, etc. Each now accepts an
  optional `civAddress:` parameter for non-default bus addresses.
  ```swift
  // Before
  let rig = RigController(radio: .icomIC9700, connection: …)
  // After
  let rig = try RigController(radio: .icomIC9700(), connection: …)
  // Or with a custom CI-V address:
  let rig = try RigController(radio: .icomIC9700(civAddress: 0xA3), connection: …)
  ```
- `CATProtocol.init(transport:)` requirement and the
  satisfying-only single-arg inits on every conformer
  (`IcomCIVProtocol`, `YaesuCATProtocol`, `KenwoodProtocol`,
  `THD72Protocol`, `ElecraftProtocol`, `TenTecOrionProtocol`,
  `TenTecLegacyProtocol`). The Icom variant called
  `preconditionFailure` at runtime; the others picked arbitrary
  default capabilities. None had real call sites.
  **Migration:** if you were constructing a protocol with the
  one-arg init (you almost certainly were not), pass an explicit
  capabilities value via the radio's `init(transport:capabilities:)`
  (or, for Icom and Ten-Tec Orion, the longer per-radio init).
  Construction is now exclusively the job of concrete-type inits
  and `RadioDefinition.protocolFactory`.

### Changed
- **BREAKING for tool users (not library consumers).** All 16
  developer-tool executables — hardware validators, interactive
  validators, and Elecraft debug tools — moved out of the main
  package into a separate SwiftPM project at
  `Tools/SwiftRigControlTools/`. Library consumers pulling
  SwiftRigControl via SPM now compile only `RigControl`,
  `RigControlXPC`, and `RigControlHelper` (3 products) instead of
  19. To run a validator or debug tool, `cd Tools/SwiftRigControlTools`
  first. No source code or radio support changed; this is purely a
  package layout change.
- `ConnectionType.mock` now constructs an in-memory transport
  instead of throwing `RigError.unsupportedOperation`. Existing
  code that catches the throw will no longer see it; existing
  code that avoided `.mock` because it threw can now use it.

### Added
- **Dummy radio (`RadioDefinition.dummy(name:capabilities:)`)** — the
  Swift analogue of Hamlib's Model 1 ("Dummy") rig. A new
  `DummyCATProtocol` actor holds frequency, mode, PTT, VFO, power,
  split, RIT/XIT, DSP, level-controls, and memory-channel state in
  memory and answers reads with what was written. Use it for
  SwiftUI previews, demo apps, tutorials, and integration tests of
  app code that should not require real hardware. New `.dummy` case
  on `RadioDefinition.Manufacturer`.
- **Public `MockSerialTransport`** — the test-fixture mock transport
  promoted to a stable public API. Scriptable byte-level transport
  for protocol-level testing in downstream projects. Lives at
  `Sources/RigControl/Transport/MockSerialTransport.swift`.
- `Examples/BasicUsage/DummyRadioExample.swift` reference file
  demonstrating the dummy radio pattern and a SwiftUI preview
  snippet.
- **Continuous integration** — `.github/workflows/ci.yml` runs
  `swift build` (library with warnings-as-errors, then all
  targets) and `swift test --parallel` on every push and pull
  request, using the latest-stable Xcode on `macos-15`. The Tools
  subproject is built in a follow-on step. README carries a CI
  status badge. CONTRIBUTING.md documents how to reproduce the CI
  gate locally.
- `RadioDefinition.VerificationStatus` enum (`.hardware` /
  `.definition`) capturing how thoroughly a radio definition has
  been validated. Defaults to `.definition` for backward
  compatibility — new radio additions are paper-only until
  promoted explicitly.
- `RadioDefinition.verificationStatus` property and convenience
  `RigController.verificationStatus` accessor so apps can show
  honest "Hardware verified" vs. "Definition only" badges in UI.
- IC-7100, IC-7600, IC-9700, and K2 are marked `.hardware`;
  every other shipping radio defaults to `.definition`.
- `VerificationStatusTests` suite (8 tests) guarding against
  accidental promotion or demotion.

### Fixed
- IC-7600: send Main/Sub selection before mode changes to ensure the
  command targets the intended receiver (commit `3931887`).

## [1.3.0] - 2026-04-28

### Added

#### Radio Support
- **11 new radio models** (9 from Hamlib comparison + 2 new):
  - **Icom:** IC-7760 (HF/6m flagship, 200W), IC-7300 MK2 (HF/6m SDR, 100W), IC-9000 (VHF/UHF all-mode, dual RX), IC-2820H (VHF/UHF FM/D-STAR)
  - **Yaesu Legacy:** FT-1000MP (HF, 200W, dual RX), FT-857 (HF/VHF/UHF, 100W), FT-897 (HF/VHF/UHF, 100W), FT-450 (HF/6m, 100W)
  - **Kenwood Legacy:** TS-850S (HF, 100W, ATU), TS-570D (HF/6m, 100W, ATU), TS-570S (HF, 100W)
- **Ten-Tec protocol family** — two new protocol implementations:
  - **TenTecOrionProtocol**: Full CAT for Orion (TT-565), Orion II (TT-599), Eagle — hybrid ASCII/binary `*`/`?`/`@` framing, 4-byte big-endian frequency, 7-mode support (USB/LSB/CW/CW-R/AM/FM/RTTY), PTT, split, S-meter
  - **TenTecLegacyProtocol**: ASCII set-only protocol for Jupiter (TT-538), Pegasus (TT-550) — `N<freq>`, `M<mode>`, CR-terminated; cached frequency/mode (no query commands)

#### Level Controls API
- **New `CATProtocol` methods** for hardware-level controls:
  - `setAFGain(_:)` / `getAFGain()` — AF gain (volume), 0–255 scale
  - `setRFGain(_:)` / `getRFGain()` — RF gain (receiver sensitivity), 0–255 scale
  - `setSquelch(_:)` / `getSquelch()` — Squelch level, 0–255 scale
  - `setPreamp(_:)` / `getPreamp()` — Preamplifier selection (0=off, 1=AMP1, 2=AMP2)
  - `setAttenuator(_:)` / `getAttenuator()` — Attenuator level in dB
  - `setPowerState(_:)` / `getPowerState()` — Remote power on/off (PS command)
- **New `RigController` convenience methods** wrapping the above with caching support:
  - `setAFGain(_:)` / `afGain(cached:)`
  - `setRFGain(_:)` / `rfGain(cached:)`
  - `setSquelch(_:)` / `squelch(cached:)`
  - `setPreamp(_:)` / `preamp(cached:)`
  - `setAttenuator(_:)` / `attenuator(cached:)`
  - `setPowerState(_:)` / `getPowerState()`

#### DSP Controls API
- **New `CATProtocol` methods** for DSP control:
  - `setAGC(_:)` / `getAGC()` — AGC mode (`.fast`, `.mid`, `.slow`, `.off`, `.auto`)
  - `setNoiseBlanker(_:)` / `getNoiseBlanker()` — Noise blanker on/off
  - `setNoiseReduction(_:level:)` / `getNoiseReduction()` — DSP noise reduction with level
  - `setIFFilter(_:)` / `getIFFilter()` — IF filter selection (`.filter1`–`.filter3`)
- **New types:**
  - `AGCMode` enum: `.off`, `.fast`, `.mid`, `.slow`, `.auto`
  - `IFFilter` enum: `.filter1` (wide), `.filter2` (mid), `.filter3` (narrow)
- **RigController DSP methods** with caching:
  - `setAGC(_:)` / `agc(cached:)`
  - `setNoiseBlanker(_:)` / `noiseBlanker(cached:)`
  - `setNoiseReduction(_:level:)` / `noiseReduction(cached:)`
  - `setIFFilter(_:)` / `ifFilter(cached:)`

#### Protocol Implementations

**Yaesu CAT Protocol** (`YaesuCATProtocol+LevelControls.swift`):
- AF gain: `AG0nnn` / `AG0` query
- RF gain: `RGnnn` / `RG` query
- Squelch: `SQ0nnn` / `SQ0` query
- Preamp: `PA0n` — 0=IPO (off), 1=AMP1, 2=AMP2
- Attenuator: `RAnn` — 0→00, 6→01, 12→02, 18→03
- AGC: `GTnnn` — 000=fast, 001=mid, 002=slow, 003=auto
- Noise blanker: `NB0` / `NB1`
- Noise reduction: `NR0` / `NR1` / `NR2`
- IF filter: `SHnn` — filter1→07, filter2→05, filter3→02
- Power state: `PS1` / `PS0`
- Memory: `MCnnn`

**Kenwood Protocol** (`KenwoodProtocol+LevelControls.swift`):
- Same command set as Yaesu with differences:
  - Preamp: `PA` (not `PA0`) — single stage, level>0 enables
  - AGC: 0=off, 1=fast, 2=mid, 3=slow

**Elecraft Protocol** (`ElecraftProtocol+LevelControls.swift`):
- K2/K3/K4-aware with full isK2 branching:
  - AF gain: `AGnnn` (no "0" suffix, unlike Yaesu/Kenwood)
  - Squelch: `SQnnn` (no "0" suffix)
  - Attenuator: K2 uses 10/20 dB steps; K3/K4 use 6 dB steps
  - AGC: K2 supports fast(0)/slow(1) only; K3/K4 add mid(1)
  - IF filter: K2 uses `FW` command (Hz); K3/K4 use `BW` command (10Hz units)
  - K2 SET commands do not echo — uses 50ms delay instead of `receiveResponse()`
  - Memory: `MC` with K2 10-channel limit vs 100 for K3/K4

### Changed

- `CATProtocol` extended from 12 to 31 methods; all new methods have default implementations throwing `.unsupportedOperation` for graceful degradation
- `YaesuCATProtocol.sendCommand` / `receiveResponse` changed from `private` to `internal` access to support extension files
- `KenwoodProtocol.sendCommand` / `receiveResponse` changed from `private` to `internal` access to support extension files

### Fixed

#### Hamlib/rigctld Compatibility Audit
- **AGC byte values corrected** to match Hamlib CI-V constants: OFF=0x00, FAST=0x02, SLOW=0x03, MID=0x05, AUTO=0x06 (was wrong sequential 1/2/3)
- **Attenuator steps expanded** to cover all models: 3/6/9/12 dB for IC-9700; 10/20 dB for IC-7300/7610; 30 dB added for IC-7800
- **RFPOWER minimum floor**: Both get and set now enforce 0.05 minimum (radios reject 0W, matching Hamlib behavior)
- **rigctld AGC numeric codes** aligned with Hamlib wire codes: FAST→2, SLOW→3, MID→5, AUTO→6
- **DATA mode command routing**: DATA-USB/LSB/FM now uses CI-V command 0x26 (`C_SEND_SEL_MODE`) with `data_flag=0x01` on targetable radios (IC-7300, IC-7610, IC-7760, IC-7300MK2), rather than using filter byte 0x00 on command 0x04. Non-targetable radios use 0x04 with filter byte as before.
- `IcomCIVProtocol+MemoryChannels.swift`: Non-exhaustive switch in `getMemoryChannelCount()` fixed by adding `case .ic7760, .ic7300mk2: return 99`

---

## [1.0.4] - 2026-01-14

### Added

#### License & Project Organization
- **LGPL v3.0 License** - Added GNU Lesser General Public License v3.0
  - Follows [Hamlib](https://hamlib.github.io/) licensing model
  - Allows commercial application integration
  - Requires library modifications be shared back to community
  - Clear documentation of license terms in README
  - Complete license text with SwiftRigControl copyright (2024-2025)

#### GitHub Integration
- **Issue Templates** for professional bug reporting and feature requests:
  - `.github/ISSUE_TEMPLATE/bug_report.md` - Structured bug reporting
  - `.github/ISSUE_TEMPLATE/feature_request.md` - Feature request template
  - `.github/ISSUE_TEMPLATE/radio_support.md` - New radio support requests
- **Pull Request Template** (`.github/PULL_REQUEST_TEMPLATE.md`):
  - Code review checklist
  - Testing requirements
  - Documentation updates
  - Breaking change guidelines

#### Debug Tools
- **Examples/Debugging/** directory for K2 troubleshooting tools:
  - `K2PTTDebug` - PTT control testing with 5-second observation windows
  - `K2PowerDebug` - QRP power control verification (0-15W)
  - `K2NewCommandsTest` - TQ, RC, RD, RU command testing
  - Complete README explaining tool usage

### Fixed

#### Elecraft K2 Implementation (Critical Fixes)
- **Power Control Format Issue** ([K2_POWER_FIX.md](Documentation/Development/K2/K2_POWER_FIX.md)):
  - **Problem:** Setting 5W read back as 2W, settings not persisting correctly
  - **Root Cause:** K2 uses direct watts (PC005 = 5W), K3/K4 use percentage (PC033 = 33%)
  - **Solution:** Auto-detect K2 by maxPower (≤15W) and use correct format
  - **Status:** ✅ FIXED - Power control now accurate across all Elecraft models

- **PTT Control Missing** ([K2_PTT_FIX.md](Documentation/Development/K2/K2_PTT_FIX.md)):
  - **Problem:** `getPTT()` threw "unsupported operation" error
  - **Root Cause:** PTT query not implemented for K2
  - **Solution:** Implement using TQ command (K2) and IF command (K3/K4)
  - **Status:** ✅ FIXED - PTT query fully functional

- **PTT Timing Issues** ([K2_PTT_TIMING_FIX.md](Documentation/Development/K2/K2_PTT_TIMING_FIX.md)):
  - **Problem:** TQ query returned RX (TQ0) even when radio transmitting
  - **Root Cause:** K2 TX/RX transition takes 50-100ms (relay switching, PA bias, RF muting)
  - **Solution:**
    - Increased `setPTT()` delay from 50ms to 100ms
    - Added 20ms pre-query delay in `getPTT()`
    - Total timing budget: ~120ms for verified state transition
  - **Status:** ✅ FIXED - Verified with external watt meter showing correct RF output

- **K2 Protocol Handling** in `ElecraftProtocol.swift`:
  - Added K2 detection logic (maxPower ≤ 15W)
  - Added 50ms command delay (k2CommandDelay) to prevent buffer overflow
  - Fixed non-echoing SET command handling (K2 only echoes QUERY commands)
  - Added busy state detection (?; response)

#### K2 New Commands Implemented
- **TQ (Transmit Query)** - GET only, returns TQ0 (RX) or TQ1 (TX)
  - Most efficient way to check TX/RX status on K2
  - Used by `getPTT()` for K2 radios
- **RC (RIT Clear)** - Clears RIT/XIT offset to zero
- **RD (RIT Down)** - Decreases RIT/XIT offset by 10 Hz
- **RU (RIT Up)** - Increases RIT/XIT offset by 10 Hz

### Changed

#### Project Structure Reorganization
- **Root Directory Cleanup:**
  - Moved 60+ markdown files from root to `Documentation/Development/`
  - Organized into subdirectories: K2/, Icom/, Research/, Testing/, Sprints/, General/
  - Root now contains only essential user-facing files

- **Documentation Structure:**
  ```
  Documentation/
  ├── Development/
  │   ├── K2/                  # 10 K2 implementation docs
  │   ├── Icom/                # 19 IC-7600/7100/9700 docs
  │   ├── Research/            # 6 Hamlib comparison docs
  │   ├── Testing/             # 8 test suite docs
  │   ├── Sprints/             # 5 sprint summaries
  │   └── General/             # 12 misc development docs
  └── (user-facing docs)
  ```

- **Enhanced .gitignore:**
  - Added `*.pdf` exclusion (copyrighted manufacturer manuals)
  - Added `*.sh` exclusion (test scripts)
  - Added editor directory exclusions (.vscode/, .idea/)
  - Organized with category comments

#### Package.swift Updates
- Removed 3 redundant K2 debug tools (K2Debug, K2RITDebug, K2IFDebug)
- Updated paths for debug tools moved to Examples/Debugging/
- Added clear section markers for debug tools
- Verified build succeeds with updated structure

#### Hardware Validation
- **K2Validator PTT Test Updated:**
  - Changed from USB mode to CW mode (SSB requires audio input for RF)
  - Extended TX hold time to 5 seconds for easy observation
  - Added detailed diagnostic prompts and watt meter instructions
  - Confirmed working with hardware validation

### Verified

#### Hardware Testing Complete
- ✅ **IC-7600** - All 13 comprehensive tests passing (commit 5a02fca)
- ✅ **IC-7100** - All 7 multi-band tests passing
- ✅ **IC-9700** - All 14 tests passing (4-state VFO architecture)
- ✅ **Elecraft K2** - All 11 tests passing with fixes applied
  - Frequency control (160m-10m including WARC bands)
  - Mode control (LSB/USB/CW/AM/FM)
  - QRP power control (1-15W)
  - PTT control (CW mode tested)
  - RIT/XIT control
  - Split operation

### Documentation

#### Comprehensive K2 Documentation (10 files, ~80 pages)
- [K2_IMPLEMENTATION_REVIEW.md](Documentation/Development/K2/K2_IMPLEMENTATION_REVIEW.md) - 17-page detailed analysis vs KIO2 spec
- [K2_REVIEW_SUMMARY.md](Documentation/Development/K2/K2_REVIEW_SUMMARY.md) - Executive summary (A- grade, 90% implementation)
- [K2_POWER_FIX.md](Documentation/Development/K2/K2_POWER_FIX.md) - Power format fix details
- [K2_PTT_FIX.md](Documentation/Development/K2/K2_PTT_FIX.md) - PTT implementation
- [K2_PTT_TIMING_FIX.md](Documentation/Development/K2/K2_PTT_TIMING_FIX.md) - TX/RX timing analysis
- [K2_PTT_TROUBLESHOOTING.md](Documentation/Development/K2/K2_PTT_TROUBLESHOOTING.md) - Troubleshooting guide
- [K2_PTT_SSB_AUDIO_REQUIREMENT.md](Documentation/Development/K2/K2_PTT_SSB_AUDIO_REQUIREMENT.md) - SSB audio requirement discovery
- [K2_PTT_CW_MODE_TEST.md](Documentation/Development/K2/K2_PTT_CW_MODE_TEST.md) - CW mode testing rationale
- [K2_PTT_5_SECOND_TEST.md](Documentation/Development/K2/K2_PTT_5_SECOND_TEST.md) - 5-second observation test guide
- [K2_PTT_INVESTIGATION.md](Documentation/Development/K2/K2_PTT_INVESTIGATION.md) - Initial investigation notes

### Removed

#### Cleanup
- 5 PDF files removed from tracking (~3MB copyrighted manuals):
  - IC-7100 CIV.pdf
  - IC-7600 CI-V.pdf
  - IC-9700 CI-V.pdf
  - KIO2 Pgmrs Ref rev E.pdf
  - Users should download from manufacturers
- test_ic7100_ptt.sh script removed
- main.swift.backup files removed
- 3 redundant K2 debug tools removed (K2Debug, K2IFDebug, K2RITDebug)

### Technical Details

#### K2 Protocol Characteristics Documented
- Does NOT echo SET commands (only echoes QUERY commands)
- Requires 50ms delay between commands (prevent buffer overflow)
- Returns ?; when busy (transmit, direct frequency entry, scanning)
- Uses direct watts for power control (000-015 for QRP)
- TX/RX transition: 50-100ms hardware delay for relay/PA
- Firmware requirement: 2.01+ (tested with 2.04)

#### Build Status
- ✅ Swift 6.2+ compatible
- ✅ Package builds successfully with new structure
- ✅ All hardware validators functional
- ✅ Zero compilation errors

#### License Alignment
- Follows Hamlib's LGPL model (industry standard for ham radio libraries)
- LGPL v3.0 (modern version) vs Hamlib's LGPL v2.1 (1999)
- Enables commercial integration while ensuring community benefits from improvements

### Migration Notes

**No breaking changes** - This is a bugfix and organizational release.

#### For K2 Users
If you were experiencing power control or PTT issues with K2, these are now fixed. No code changes required on your end - just update to v1.0.4.

#### For All Users
The project structure is cleaner but all public APIs remain unchanged. If you reference internal documentation files in your build scripts, note they've moved to `Documentation/Development/`.

### Release Significance

This release represents a major milestone:
1. ✅ **Production-Ready K2 Support** - All critical bugs fixed
2. ✅ **Four Radios Verified** - IC-7600, IC-7100, IC-9700, K2 with hardware
3. ✅ **Professional Structure** - Clean organization ready for contributors
4. ✅ **Proper Licensing** - LGPL v3.0 following industry standards
5. ✅ **GitHub Ready** - Issue templates, PR templates, proper .gitignore

SwiftRigControl is now ready for public release and third-party integration.

---

## [1.0.3] - 2024-12-23

### Added

#### Comprehensive Hardware Test Suite
- **IC-7600 Hardware Tests** - 13 comprehensive test methods covering:
  - Frequency control across all HF bands + 6m (160m-6m)
  - Dual VFO operation and independent control
  - Mode control (8 modes: LSB, USB, CW, CW-R, RTTY, RTTY-R, AM, FM)
  - Power control with ±5W tolerance (10-100W)
  - Split operation for DX work
  - RIT/XIT functionality (Receiver/Transmitter Incremental Tuning)
  - PTT control with safety confirmation dialogs
  - S-meter signal strength reading
  - Performance testing (50 rapid frequency changes with timing)
  - Frequency boundary testing (min/max validation)

- **IC-7100 Hardware Tests** - 7 multi-band test methods covering:
  - HF band testing (160m - 10m)
  - VHF/UHF band testing (6m, 2m VHF, 70cm UHF)
  - Mode control across all bands
  - PTT control with safety confirmation
  - Power control
  - Split operation
  - **Note:** Correctly documented - IC-7100 does NOT have satellite mode

- **IC-9700 Hardware Tests** - 14 comprehensive test methods covering:
  - VHF band testing (2m / 144 MHz)
  - UHF band testing (70cm / 430 MHz)
  - 1.2GHz band testing (23cm / 1.2 GHz)
  - Mode control (LSB, USB, CW, CW-R, FM, AM)
  - Dual independent receivers (Main + Sub)
  - Independent mode control for Main/Sub receivers
  - **Satellite mode operation** - Uplink/downlink configuration testing
  - Split operation
  - Power control (5-50W)
  - PTT control with safety confirmation
  - Signal strength reading
  - Rapid frequency changes (50 iterations with performance metrics)
  - Cross-band operation (2m/70cm, 2m/23cm, 70cm/23cm)
  - **Note:** Correctly documented - IC-9700 DOES have satellite mode

- **K2 Hardware Tests (Elecraft)** - 11 comprehensive test methods covering:
  - Frequency control across all HF bands (160m - 10m including WARC)
  - Fine frequency control with 10 Hz step testing
  - Mode control (LSB, USB, CW, CW-R, AM, FM)
  - QRP power control (1-15W with ±2W tolerance)
  - VFO A/B control
  - Split operation
  - RIT control (Receiver Incremental Tuning)
  - XIT control (Transmitter Incremental Tuning)
  - PTT control with safety confirmation
  - CW mode specialty testing (K2's strength)
  - Rapid frequency changes (30 iterations)
  - Band edge testing (low/high frequency limits for all bands)
  - Signal strength reading

#### Test Infrastructure
- **`HardwareTestHelpers.swift`** - Comprehensive test infrastructure providing:
  - Serial port enumeration (`listSerialPorts()`) for macOS /dev/cu.* devices
  - Interactive serial port selection (`promptForSerialPort()`)
  - Environment variable or interactive port selection (`getSerialPort()`)
  - PTT safety confirmation dialogs with detailed warnings
  - Radio state save/restore (`RadioState` struct)
  - Test result reporting (`TestReport` struct)
  - Frequency formatting utilities (`formatFrequency()`)

#### Documentation
- **`HARDWARE_TESTS_COMPLETE.md`** - 300+ line comprehensive documentation covering:
  - Test suite organization and structure
  - Individual test suite descriptions and features
  - Running instructions with environment variables
  - Test quality standards and safety features
  - Build status and coverage summary
  - Migration guide and fixes applied

- **`TEST_CLEANUP_PLAN.md`** - Test strategy and organization plan with:
  - Current test suite analysis
  - Phase-by-phase cleanup plan
  - Test execution strategy
  - Test quality standards
  - Success criteria

- **`Tests/RigControlTests/Archived/README.md`** - Documentation for archived tests explaining:
  - Directory structure
  - Legacy tests that were replaced
  - How to run current tests
  - Note about maintenance status

### Changed

#### Test Organization (Swift Best Practices)
- Reorganized entire test directory structure:
  - `Tests/RigControlTests/UnitTests/` - Unit tests for core functionality (4 files, 47 tests)
  - `Tests/RigControlTests/ProtocolTests/` - Protocol-level tests with mocks (4 files, 90+ tests)
  - `Tests/RigControlTests/HardwareTests/` - Comprehensive hardware test suites (4 files, 45 tests)
  - `Tests/RigControlTests/Support/` - Test infrastructure and helpers (2 files)
  - `Tests/RigControlTests/Archived/` - Legacy tests and debug tools (preserved for reference)

#### API Improvements
- **RigController initialization** now properly throws errors instead of using fatalError:
  ```swift
  // Before (v1.0.2):
  let rig = RigController(radio: .icomIC7600, connection: .serial(...))

  // After (v1.0.3):
  let rig = try RigController(radio: .icomIC7600, connection: .serial(...))
  ```

- **Power method simplified** - Removed deprecated `cached` parameter:
  ```swift
  // Before (v1.0.2):
  let power = try await rig.power(cached: false)

  // After (v1.0.3):
  let power = try await rig.power()
  ```

### Fixed

#### Actor Isolation Issues (Swift 6 Concurrency)
- **MockTransport** - Fixed actor isolation by adding proper async methods:
  - Added `setShouldThrowOnRead(_:)` method
  - Added `setShouldThrowOnWrite(_:)` method
  - Removed invalid `setProperty(\.keyPath, to:)` pattern

- **IcomProtocolTests** - Fixed actor isolation on line 163:
  - Changed from `setProperty(\.shouldThrowOnRead, to: true)`
  - Changed to `setShouldThrowOnRead(true)`

- **IcomIntegrationTests** - Fixed actor isolation in 5 locations:
  - All `rig.capabilities` access now properly awaited
  - All `rig?.radioName` access now properly awaited
  - Pattern: `let capabilities = await rig.capabilities`

#### Test Suite Issues
- Fixed `StandardIcomCommandSet` initializer calls - Removed non-existent `requiresVFOSelection` parameter
- Removed obsolete convenience initializer tests (`.ic705`, `.ic7300`, etc.)
- Updated all `power()` method calls to remove `cached` parameter
- Fixed `RigctldTest/main.swift` to properly handle throwing RigController init with do-catch

#### Documentation Corrections
- **Satellite Mode Clarification** (Critical accuracy fix):
  - ❌ **BEFORE:** IC-7100 has satellite mode, IC-9700 does not
  - ✅ **AFTER:** IC-7100 does NOT have satellite mode, IC-9700 DOES have satellite mode
  - Updated in: `TEST_CLEANUP_PLAN.md`, IC-7100 test suite, IC-9700 test suite

### Removed

#### Package.swift Cleanup
- Removed 15+ obsolete debug tool executable targets:
  - Removed `IcomInteractiveTest` target
  - Removed `IC7100VFODebug` target
  - Removed `IC7600ModeDebug` target
  - Removed `IC7600ComprehensiveTest` target (was commented out)
  - Removed `IC7100LiveTest` target
  - Removed `IC7100DiagnosticTest` target
  - Removed `IC7100RawTest` target
  - Removed `IC7100DebugTest` target
  - Removed `IC7100InteractiveTest` target
  - Removed `IC7100ModeDebug` target
  - Removed `IC7100PowerTest` target
  - Removed `IC7100PowerDebug` target
  - Removed `IC7100PTTTest` target
  - Removed `IC7100PTTDebug` target

- Added `exclude: ["Archived"]` to RigControlTests target configuration
- Cleaned up product definitions to only include RigctldTest

#### Archived (Not Deleted - Preserved for Reference)
- Moved `IcomIntegrationTests.swift` to `Archived/LegacyTests/`
- Moved all IC-7100 debug tools to `Archived/DebugTools/IC7100Tests/`
- Moved IC-7100 VFO debug to `Archived/DebugTools/IC7100VFODebug/`
- Moved IC-7600 comprehensive test to `Archived/DebugTools/IC7600ComprehensiveTest/`
- Moved IC-7600 mode debug to `Archived/DebugTools/IC7600ModeDebug/`
- Moved Icom interactive test to `Archived/DebugTools/IcomInteractiveTest/`
- All archived code preserved but excluded from build

### Technical Details

#### Build Status
- ✅ Swift 6.2+ compatible
- ✅ Zero compilation errors
- ✅ Build time: 1.75s
- ✅ 184 tests total
  - 137 active tests (all passing)
  - 47 hardware tests (skip gracefully without connected hardware)
- ✅ All tests following Swift concurrency best practices
- ✅ Clean actor isolation - no data races

#### Test Coverage Summary
| Category | Files | Methods | Status |
|----------|-------|---------|--------|
| Unit Tests | 4 | 47 | ✅ Passing |
| Protocol Tests | 4 | 90+ | ✅ Passing |
| Hardware Tests | 4 | 45 | ✅ Ready (skip without hardware) |
| **Total** | **12** | **180+** | **✅ Production Ready** |

#### Safety Features
- All PTT tests require explicit user confirmation
- Safety warnings displayed before keying transmitter:
  - Dummy load connection reminder
  - Power level recommendations (5-10W)
  - Antenna tuner check reminder
- Radio state preservation:
  - Frequency saved before tests
  - Mode saved before tests
  - Power level saved before tests
  - All settings restored after tests complete
- Conservative test power levels (5-10W default)

### Running Hardware Tests

Each radio's tests require setting an environment variable with the serial port:

```bash
# IC-7600 Tests
export IC7600_SERIAL_PORT="/dev/cu.IC7600"
swift test --filter IC7600HardwareTests

# IC-7100 Tests
export IC7100_SERIAL_PORT="/dev/cu.usbserial-2110"
swift test --filter IC7100HardwareTests

# IC-9700 Tests
export IC9700_SERIAL_PORT="/dev/cu.IC9700"
swift test --filter IC9700HardwareTests

# Elecraft K2 Tests
export K2_SERIAL_PORT="/dev/cu.usbserial-K2"
swift test --filter K2HardwareTests

# Run all hardware tests (with all environment variables set)
swift test --filter HardwareTests

# Run only unit tests
swift test --filter UnitTests

# Run only protocol tests
swift test --filter ProtocolTests
```

### Migration Notes

No breaking changes for existing users. The only API changes are:

1. **RigController init** now throws - wrap in `try`:
   ```swift
   let rig = try RigController(radio: .icomIC7600, connection: .serial(...))
   ```

2. **power() method** no longer takes `cached` parameter - simply remove it:
   ```swift
   let power = try await rig.power()  // cached parameter removed
   ```

Both changes are compile-time safe - your code will not compile until fixed.

---

## [1.2.0] - 2025-12-19

### Added

#### Memory Channel Operations
- **New `MemoryChannel` model** with universal memory channel structure
  - Core properties: channel number, frequency, mode, name
  - Optional manufacturer-specific features: split, CTCSS tones, duplex offset, data mode, filter selection, power level
  - Validation method `validate(for:)` checks configuration against radio capabilities
  - Convenience properties: `isSimplex`, `hasTone`, `description`
- **Memory channel protocol methods** in `CATProtocol`:
  - `setMemoryChannel(_:)` - Store configuration to memory
  - `getMemoryChannel(_:)` - Read channel configuration
  - `getMemoryChannelCount()` - Get total channel count
  - `clearMemoryChannel(_:)` - Erase a channel
- **RigController memory operations**:
  - `setMemoryChannel(_:)` - Store channel with cache invalidation
  - `getMemoryChannel(_:)` - Read channel from radio
  - `memoryChannelCount()` - Get radio's channel capacity
  - `clearMemoryChannel(_:)` - Clear channel with cache invalidation
  - `recallMemoryChannel(_:to:)` - Recall channel to VFO (convenience)
  - `storeCurrentToMemory(_:from:name:)` - Store current VFO to channel (convenience)
- **Icom CI-V memory implementation**:
  - Uses CI-V command 0x1A 0x00 (Advanced Settings - Memory Contents) for read/write
  - Uses CI-V command 0x0B (Memory Clear) for channel erase
  - BCD encoding for channel numbers, frequencies, duplex offsets
  - CTCSS tone encoding/decoding (67.0-254.1 Hz)
  - 10-character space-padded ASCII names
  - Model-specific channel counts (IC-7300: 99, IC-7600: 100, IC-7100/9700: 109)
  - Supports all Icom radio models (25 models)

#### Documentation
- **Comprehensive API reference** for memory channel operations
  - All memory methods with parameters, returns, errors
  - MemoryChannel model structure and usage examples
  - Manufacturer feature support matrix
  - Channel number ranges per radio model
- **Four detailed usage examples** in USAGE_EXAMPLES.md:
  - Basic memory channel management (store, recall, list)
  - Contest memory bank setup (CQ WW with quick band switching)
  - VHF/UHF repeater memory manager (CTCSS tones, duplex offsets)
  - DX memory bank with split operation
- **README update** listing memory channel feature

### Enhanced

#### Architecture
- **Universal memory model** works across all manufacturers (Icom, Yaesu, Kenwood, Elecraft)
- **No code duplication** - single MemoryChannel struct with optional properties
- **Manufacturer flexibility** - optional properties enable radio-specific features
- **Type safety** - full Swift type system with validation

#### Capabilities
- **Repeater programming** - CTCSS tones (67.0-254.1 Hz), duplex offsets, DCS codes
- **Split operation** - Store RX/TX frequencies for DX operation
- **Data mode support** - Filter selection and data mode flags
- **Channel names** - Up to 10 characters (Icom), varies by manufacturer
- **Validation** - Checks frequency range, mode support, tone values

### Technical Details
- **Thread-safe**: All operations actor-isolated
- **BCD encoding**: Efficient binary-coded decimal for Icom protocol
- **Error handling**: Detects empty channels (NAK response)
- **Caching**: Memory reads/writes invalidate appropriate cache entries
- **Extensible**: Easy to add manufacturer-specific features

## [1.0.2] - 2025-11-24

### Added

#### Frequency Validation System
- **New `DetailedFrequencyRange` structure** with mode and transmit capability information
- **Frequency validation methods** in `RigCapabilities`:
  - `isFrequencyValid(_:)` - Check if frequency is within radio capabilities
  - `canTransmit(on:)` - Verify transmit capability for frequency
  - `supportedModes(for:)` - Get modes available at specific frequency
  - `bandName(for:)` - Get amateur band name (e.g., "20m", "40m")
  - `frequencyRange(containing:)` - Retrieve detailed range information
- **ITU Regional Band Support** with three regional band types:
  - `Region2AmateurBand` (Americas - 50-54 MHz 6m, 7.0-7.3 MHz 40m)
  - `Region1AmateurBand` (Europe/Africa/Middle East - 50-52 MHz 6m, 7.0-7.2 MHz 40m)
  - `Region3AmateurBand` (Asia-Pacific - 50-54 MHz 6m, 7.0-7.3 MHz 40m)
  - All regions support 2200m through 23cm bands
  - Common modes per band based on regional band plans
  - Band name lookup by frequency for each region
- **Regional Validation in `RigCapabilities`**:
  - `region` property (defaults to Region 2 - Americas)
  - `isInAmateurBand(_:)` - Check if frequency is in amateur allocation for configured region
  - `amateurBandName(for:)` - Get amateur band name based on radio's region
  - `isValidAmateurFrequency(_:)` - Validates both radio capability and amateur band allocation
- **`RadioCapabilitiesDatabase`** with complete specifications for 24+ radios:
  - Icom: IC-9700, IC-7610, IC-7300, IC-7600, IC-7100, IC-705
  - Yaesu: FTDX-10, FT-991A, FT-710, FT-891, FT-817, FTDX-101D
  - Kenwood: TS-590SG, TS-890S, TS-990S, TM-D710, TS-480SAT, TS-2000
  - Elecraft: K3, K2, K3S, K4, KX2, KX3
  - Each radio includes: transmit/receive ranges, supported modes per range, band names, power specs, dual receiver support, ATU support
- **New `RigError` cases** for frequency validation:
  - `frequencyOutOfRange(_:model:)` - Frequency outside radio capabilities
  - `transmitNotAllowed(_:reason:)` - Transmit not allowed on frequency
  - `modeNotSupported(_:frequency:)` - Mode not supported at frequency
  - Includes recovery suggestions for all errors

#### Testing & Documentation
- **Comprehensive test suite** (`RadioCapabilitiesTests`) with 15+ test cases
- **Amateur band validation tests** for US allocations
- **Radio capability tests** for all supported models
- **Edge case testing** for band boundaries and receive-only ranges
- **Performance benchmarks** for validation operations
- **Updated README** with frequency validation examples and safety features
- **API documentation** for all new public types and methods

### Enhanced

#### Radio Models
- **Updated radio definitions** to use centralized `RadioCapabilitiesDatabase`
- **Eliminated capability duplication** across protocol factories
- **Consistent specifications** for all supported radios
- **Improved maintainability** with single source of truth for radio specs

#### Safety Features
- **Hardware protection** by preventing transmit outside radio capabilities
- **Global compliance** support with ITU regional band validation (Region 1, 2, and 3)
- **Regional frequency allocation** awareness for legal operation worldwide
- **Receive-only range identification** for general coverage receivers
- **Mode validation** per frequency range

### Technical Details
- **Thread-safe**: All validation methods work with Swift 6 concurrency
- **No breaking changes**: Fully backward compatible with v1.0.1
- **Zero performance impact**: Validation is opt-in
- **Comprehensive coverage**: Supports all major amateur bands HF through UHF
- **Conservative validation**: Better to reject valid frequency than allow invalid

## [1.1.0] - 2025-11-19

### Added

#### Signal Strength (S-Meter) Reading
- **New `SignalStrength` model** with S-units (0-9) and over-S9 dB representation
- **S-meter support across all 4 protocols**:
  - Icom CI-V: Command `0x15 0x02` (Read S-meter)
  - Elecraft: Command `SM0;` (Main receiver S-meter)
  - Yaesu CAT: Command `RM5;` (Main S-meter)
  - Kenwood: Command `SM0;` (Main receiver S-meter)
- **`signalStrength()` method** in `RigController` with caching support
- **Signal strength capabilities flag** (`supportsSignalStrength`) in `RadioCapabilities`
- **Helper properties**: `isStrongSignal`, `isWeakSignal`, `decibels` conversion
- **Comparable conformance** for signal strength comparisons

#### Performance Caching Layer
- **New `RadioStateCache` actor** for thread-safe state caching
- **10-20x performance improvement** for repeated queries
- **Configurable cache expiration** (default: 500ms)
- **`cached` parameter** added to `frequency()` and `mode()` methods
- **Automatic cache invalidation** on write operations and disconnect
- **Cache management methods**: `invalidateCache()`, `cacheStatistics()`
- **Cache statistics** for debugging and monitoring

#### RIT/XIT Support
- **New `RITXITState` model** representing RIT/XIT enabled state and frequency offset
- **RIT (Receiver Incremental Tuning) support across all 3 protocols**:
  - Icom CI-V: Command `0x21 0x00/0x01` (RIT offset and enable)
  - Yaesu CAT: Commands `RT1;`/`RT0;`, `RU;`/`RD;` (Kenwood-compatible)
  - Kenwood: Commands `RT1;`/`RT0;`, `RU;`/`RD;`, `RC;` (Native)
- **XIT (Transmitter Incremental Tuning) support** with graceful degradation:
  - Icom CI-V: Command `0x21 0x02/0x03` (XIT offset and enable)
  - Yaesu CAT: Commands `XT1;`/`XT0;` (limited support, many radios RIT-only)
  - Kenwood: Commands `XT1;`/`XT0;` (shares offset with RIT on most models)
- **RigController methods**: `setRIT(_:)`, `getRIT(cached:)`, `setXIT(_:)`, `getXIT(cached:)`
- **Capability flags**: `supportsRIT` and `supportsXIT` in `RigCapabilities`
- **BCD encoding/decoding** for Icom RIT/XIT offsets (±9999 Hz range)
- **Offset validation** with clear error messages for out-of-range values
- **State caching** with 500ms TTL for RIT/XIT queries
- **Radio-specific handling**: NAK detection for unsupported XIT, shared RIT/XIT offsets
- **Comprehensive documentation** with usage examples for CW, contest, and data mode operations

#### Batch Configuration API
- **New `configure()` method** for setting multiple parameters in one call
- **Optional parameters**: frequency, mode, VFO, power
- **Optimal execution order** (frequency → mode → power)
- **Simplified setup** for common scenarios (e.g., "set up for FT8 on 20m")

### Enhanced

#### RigController API
- **Caching support** for `frequency(cached:)` and `mode(cached:)`
- **Cache invalidation** integrated into all setter methods
- **Improved documentation** with caching behavior notes
- **Performance examples** in code documentation

#### Protocol Enhancements
- **Multi-byte command support** in Icom CI-V frame parser
- **New command constants** for S-meter reading in all protocols
- **Default implementation** for `getSignalStrength()` in `CATProtocol`

### Performance

- **Query latency**: <10ms for cached reads (vs ~50-100ms uncached)
- **Cache hit rate**: Near 100% for UI refresh scenarios
- **Serial port load reduction**: 90%+ reduction in repeated queries
- **Responsiveness**: Enables 60fps UI updates for monitoring applications

### Documentation

- **Updated README.md** with v1.1.0 features and examples
- **New batch configuration examples**
- **Performance caching usage guide**
- **S-meter reading examples**
- **Updated protocol command comparison table**

### Backward Compatibility

- ✅ **Zero breaking changes** - all new features are additive
- ✅ **Default parameter values** maintain v1.0.0 behavior
- ✅ **Existing code works unchanged** - caching is opt-in via defaults
- ✅ **RadioCapabilities** updated with default values for new fields

## [1.0.0] - 2025-11-19

### Added

#### Core Library
- Native Swift library for amateur radio transceiver control on macOS
- Modern async/await API for all radio operations
- Actor-based concurrency for thread-safe operations
- Protocol-oriented design with `CATProtocol` abstraction
- Type-safe enums for VFO, Mode, and error handling
- Automatic memory management with ARC

#### Radio Support (24 Radios)

**Icom CI-V Protocol (6 Radios)**
- IC-9700 (VHF/UHF/1.2GHz, 115200 baud, 100W)
- IC-7610 (HF/6m SDR, 115200 baud, 100W, Dual RX)
- IC-7300 (HF/6m, 115200 baud, 100W)
- IC-7600 (HF/6m, 19200 baud, 100W, Dual RX)
- IC-7100 (HF/VHF/UHF, 19200 baud, 100W)
- IC-705 (Portable, 19200 baud, 10W)

**Elecraft Protocol (6 Radios)**
- K4 (HF/6m SDR, 38400 baud, 100W, Dual RX)
- K3S (HF/6m Enhanced, 38400 baud, 100W, Dual RX)
- K3 (HF/6m, 38400 baud, 100W, Dual RX)
- KX3 (Portable HF/6m, 38400 baud, 15W)
- KX2 (Portable HF, 38400 baud, 12W)
- K2 (HF, 4800 baud, 15W)

**Yaesu CAT Protocol (6 Radios)**
- FTDX-101D (HF/6m, 38400 baud, 100W, Dual RX)
- FTDX-10 (HF/6m, 38400 baud, 100W)
- FT-991A (HF/VHF/UHF, 38400 baud, 100W)
- FT-710 (HF/6m, 38400 baud, 100W)
- FT-891 (HF/6m, 38400 baud, 100W)
- FT-817 (Portable QRP, 38400 baud, 5W)

**Kenwood Protocol (6 Radios)**
- TS-990S (Flagship HF/6m, 115200 baud, 200W, Dual RX)
- TS-890S (HF/6m, 115200 baud, 100W, Dual RX)
- TS-590SG (HF/6m, 115200 baud, 100W)
- TS-2000 (HF/VHF/UHF, 57600 baud, 100W)
- TS-480SAT (HF/6m, 57600 baud, 100W)
- TM-D710 (VHF/UHF, 57600 baud, 50W, Dual RX)

#### Protocol Implementations

**IcomCIVProtocol (Binary Protocol)**
- CI-V binary protocol with BCD frequency encoding
- Automatic ACK/NAK response handling
- Address-based radio communication
- Supports all Icom-specific features
- 42+ unit tests

**ElecraftProtocol (Text-Based)**
- ASCII text-based command protocol
- Echo-based acknowledgment
- Auto-info disable on connect
- 15 unit tests

**YaesuCATProtocol (Text-Based)**
- Kenwood-compatible CAT commands
- TX1/TX0 PTT control (Yaesu-specific)
- 9 mode mappings including DATA modes
- 15 unit tests

**KenwoodProtocol (Text-Based)**
- Native Kenwood command set
- FR0/FR1 VFO selection (Kenwood-specific)
- Supports up to 200W power control
- 17 unit tests including dual receiver tests

#### Operations

- Frequency control (set/get) for VFO A/B and Main/Sub
- Mode control (LSB, USB, CW, CW-R, FM, FM-N, AM, RTTY, DATA-LSB, DATA-USB)
- PTT (Push-To-Talk) control with enable/disable and status query
- VFO selection (A/B, Main/Sub with automatic mapping)
- Split operation (enable/disable/query)
- Power control in watts with automatic percentage conversion
- Radio capabilities query

#### Transport Layer

**IOKitSerialPort**
- Direct IOKit integration for serial communication
- No external dependencies
- Terminator-based frame reading
- Proper termios configuration for raw mode
- Automatic buffer flushing
- Timeout support

#### XPC Helper (Mac App Store Compatibility)

**XPCProtocol**
- Objective-C protocol for cross-process communication
- Complete operation coverage

**XPCClient**
- Actor-based client with async/await interface
- Singleton pattern for app-wide access
- Automatic reconnection support
- Type-safe Swift API wrapping XPC callbacks

**XPCServer**
- Bridges XPC calls to RigControl library
- String-based radio model lookup for all 24 radios
- Error translation to XPC-compatible types

**RigControlHelper**
- Standalone XPC service executable
- Mach service: com.swiftrigcontrol.helper
- SMJobBless compatible

#### Testing

**Unit Tests (89+ tests)**
- BCD encoding/decoding tests
- CI-V frame construction tests
- Protocol command generation tests
- Mock transport for hardware-free testing
- Error handling validation
- All protocol implementations tested

**Integration Tests (10 tests)**
- Real hardware testing support
- Auto-detection of radio model from port name
- Frequency control validation
- Mode switching verification
- PTT operation testing
- Split operation validation
- VFO control testing

#### Documentation (3,300+ lines)

**README.md**
- Quick start guide
- Installation instructions
- Supported radios list
- Architecture overview
- Quick reference tables (radio specs, protocol comparison, modes)
- Common use cases

**USAGE_EXAMPLES.md (615 lines)**
- Basic operations examples
- Digital mode applications (SSTV, FT8/FT4, PSK31)
- Split operation examples
- Power control patterns
- Multi-VFO operations
- Error handling patterns
- Mac App Store/XPC usage
- SwiftUI integration examples
- Logging and monitoring patterns

**TROUBLESHOOTING.md (580 lines)**
- Connection issue solutions
- Command failure diagnosis
- Serial port problem resolution
- XPC helper troubleshooting
- Radio-specific issues
- Performance optimization
- Build and integration issues
- Complete diagnostic checklist

**SERIAL_PORT_GUIDE.md (645 lines)**
- Finding serial ports on macOS
- Radio-specific configuration for all 24 radios
- USB driver installation guides
- Testing serial communication
- Advanced configuration
- Quick reference for all manufacturers

**HAMLIB_MIGRATION.md (570 lines)**
- Complete migration guide from Hamlib C library
- Architecture comparison
- Side-by-side code examples
- Error handling conversion
- Feature comparison matrix
- Complete migration example
- Common gotchas and solutions

**XPC_HELPER_GUIDE.md (580 lines)**
- SMJobBless setup and installation
- XPC client/server implementation
- Mac App Store sandboxing solutions
- Complete SwiftUI example application
- Troubleshooting XPC issues

**Week Completion Documents**
- WEEK1_COMPLETION.md - Foundation and Icom
- WEEK2_AND_3_COMPLETION.md - Elecraft and split operation
- WEEK4_AND_5_COMPLETION.md - XPC helper
- WEEK6_AND_7_COMPLETION.md - Yaesu and Kenwood
- RELEASE_NOTES_v1.0.0.md - v1.0.0 release details

#### Utilities

**BCDEncoding**
- Little-endian BCD encoding for Icom frequency representation
- 5-byte frequency encoding/decoding
- Error handling for invalid BCD values

**RadioDefinition**
- Type-safe radio model registry
- Protocol factory pattern
- Capabilities metadata
- Manufacturer enum

**RigCapabilities**
- Feature flags (VFO B, split, power control, etc.)
- Supported modes list
- Frequency range
- Maximum power
- Dual receiver indication
- ATU (Antenna Tuner) indication

**RigError**
- Typed error enum for all failure cases
- notConnected, timeout, commandFailed
- unsupportedOperation, invalidParameter
- invalidResponse

### Development Process

#### Week 1 - Foundation and Icom CI-V
- Project structure and module organization
- Core protocol definitions
- IOKit serial port implementation
- Type-safe models
- Icom CI-V protocol implementation
- BCD encoding utilities
- 6 Icom radio definitions
- RigController API
- 42+ unit tests

#### Week 2 & 3 - Split Operation and Elecraft
- Split operation support across all protocols
- Integration tests for real hardware
- ElecraftProtocol implementation
- 6 Elecraft radio definitions
- 15 Elecraft unit tests

#### Week 4 & 5 - XPC Helper
- XPC protocol definition
- XPCClient with async/await interface
- XPCServer bridging to RigControl
- RigControlHelper executable
- XPC helper documentation

#### Week 6 & 7 - Yaesu and Kenwood
- YaesuCATProtocol implementation
- 6 Yaesu radio definitions
- 15 Yaesu unit tests
- KenwoodProtocol implementation
- 6 Kenwood radio definitions
- 17 Kenwood unit tests
- XPC server support for all new radios

#### Week 8 - Documentation Refinement
- USAGE_EXAMPLES.md (615 lines)
- TROUBLESHOOTING.md (580 lines)
- SERIAL_PORT_GUIDE.md (645 lines)
- HAMLIB_MIGRATION.md (570 lines)
- README.md quick reference tables

#### Week 9 - v1.0.0 Release
- Release notes
- CHANGELOG.md
- CONTRIBUTING.md
- Final testing and verification
- Version tagging
- GitHub release

### Technical Details

**Requirements**
- macOS 13.0 or later
- Swift 5.9 or later
- Xcode 15.0 or later (for development)

**Architecture**
- Protocol-oriented design
- Actor-based concurrency
- Async/await throughout
- No external dependencies
- Direct IOKit integration

**Performance**
- Command latency: 10-80ms (varies by radio/operation)
- Memory footprint: 2-3 MB typical
- Zero memory leaks (ARC-managed)
- Thread-safe by design

**Code Metrics**
- Core library: ~3,500 lines
- Protocol implementations: ~2,800 lines
- XPC helper: ~800 lines
- Test suite: ~2,200 lines
- Documentation: ~3,300 lines
- Total: ~12,600 lines

## Version History

| Version | Date | Highlights |
|---------|------|------------|
| 1.3.0 | 2026-04-28 | Level/DSP controls, 11 new radios, Ten-Tec protocol, rigctld audit |
| 1.2.0 | 2025-12-19 | Memory channel operations |
| 1.1.0 | 2025-11-19 | Signal strength, RIT/XIT, caching |
| 1.0.4 | 2026-01-14 | K2 fixes, LGPL license, hardware tests |
| 1.0.2 | 2025-11-24 | Frequency validation, ITU regions |
| 1.0.0 | 2025-11-19 | Initial production release |

---

For detailed information about the v1.0.0 release, see [RELEASE_NOTES_v1.0.0.md](Documentation/Development/General/RELEASE_NOTES_v1.0.0.md).
