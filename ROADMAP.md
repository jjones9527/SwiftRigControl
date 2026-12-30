# SwiftRigControl — Roadmap

**Current version:** v1.7.0 (cut 2026-12-30 — backlog waves 1 to 6: memory channel sets (JSON and
CSV, IC-7100 banks, IC-9700 bands, cross tones), unsolicited updates, the spectrum scope, the
Doppler helper, `RigControlServer` events, IC-9700 / IC-9100 satellite-mode routing as Hamlib, and
catalog-wide rigctld bridge parity (levels, ranges, filters, modes, VFO routing). Benched
2026-12-25 on the IC-7100, IC-7600, IC-9700 (USB and LAN), K2, ID-51A Plus and TH-D72A, with
operator retests on 2026-12-30 on all but the K2
([results](Documentation/RADIO_VERIFICATION_STATUS.md)). Skipped: the IC-9700 LAN cable-pull
steps. See the [bench run sheet](Documentation/BENCH_RUN_SHEET_v1.7.0.md).)

Previous release **v1.6.0** (cut 2026-12-24 — the second Hamlib parity release: two upstream
digests, the rigctld out-of-range level refusal (a safety fix), Icom nearest-code levels, the Icom
select-then-restore fix found on the bench, QCX/QDX, rigctld `w`/`W` and `\get_modes`, per-model
`power2mW`, and the `RigControlDynamic` product. Benched 2026-12-24 on the IC-7100, IC-7600,
IC-9700 (USB and LAN), K2 and ID-51A Plus
([results](Documentation/RADIO_VERIFICATION_STATUS.md)); the TH-D72A was last benched on
2026-12-10. Skipped: the IC-9700 LAN cable-pull steps. See the
[bench run sheet](Documentation/BENCH_RUN_SHEET_v1.6.0.md).)

**In v1.6.0:** the Hamlib upstream digest `75706af`..`c615128f2`
(2026-12-14, branch `parity/hamlib-digest-2026-12-14`). It covers Icom single-`FE` CI-V
replies, K4 power scale, transverter and receiver-scope fixes, the QMX `qmx.c` alignment, FTX-1
exchange integrity, and two rigctld bridge framing fixes. All of it is mock-tested only. See
[PARITY_STATUS_2026-12-14](Documentation/PARITY_STATUS_2026-12-14.md). The release needs a
regression bench check on the IC-7100, IC-7600 and IC-9700; the steps are in
[BENCH_RUN_SHEET_v1.6.0](Documentation/BENCH_RUN_SHEET_v1.6.0.md). That bench was run on
2026-12-24 on the IC-7100, IC-7600, IC-9700 (USB and LAN), K2 and ID-51A Plus; it found and fixed
the Icom select-without-restore bug ([results](Documentation/RADIO_VERIFICATION_STATUS.md)).

Also in v1.6.0: the next digest, `c615128f2`..`814b01163` (2026-12-22, branch
`parity/hamlib-digest-2026-12-22`). It covers Icom nearest-code levels, the rigctld refusal of
out-of-range levels on every vendor (a safety fix: `L RFPOWER 50` used to ask for full power),
Icom LAN packets for another client, IC-7760 attenuator steps, Elecraft K3S dB attenuation,
`AI` restore, K3 `IC` squelch and the K4 noise blanker on the selected receiver. All of it is
mock-tested only. See [PARITY_STATUS_2026-12-22](Documentation/PARITY_STATUS_2026-12-22.md).

Also in v1.6.0: QRP Labs QCX/QDX added as a definition-only radio
(Hamlib model 2052 at `c615128f2`; catalog 138 → 139). Its `TM` clock and a QDX bench
check are still open.

Also in v1.6.0 (see CHANGELOG `[Unreleased]`): rigctld bridge `w`/`W` raw passthrough (off by
default; `allowsRawCommands: true` opts in), `\get_modes` / `\get_mode_bandwidths` and a 2 s
client send timeout ([BRIDGE_PARITY_2026-12-22](Documentation/BRIDGE_PARITY_2026-12-22.md));
per-model `power2mW` / `mW2power`; the IC-7600 and IC-7300MK2 `1A 00` memory layouts
(`IcomMemoryContentLayout`); the `RigControlDynamic` library product; and the
`hamlib-parity.yml`, `codeql.yml`, `lint.yml` and `rerun-on-runner-shortage.yml` workflows.
All mock- or harness-tested only.

Previous release **v1.5.0** (cut 2026-12-10 — the Hamlib parity release: Milestones 0–9, Icom LAN control, 39
operations ported from Hamlib source, PTT safety fixes, `listenAddress:` for
the rigctld server, and CAT transactions that no longer interleave. Benched
2026-12-09/10 on the IC-7100, IC-7600, IC-9700, K2, TH-D72A and ID-51A Plus
([results](Documentation/RADIO_VERIFICATION_STATUS.md)), including the IC-7600
tuned under a concurrent poll and commands after a cancelled one (fixed on the
bench). See
[PARITY_STATUS_2026-12-08](Documentation/PARITY_STATUS_2026-12-08.md)
and the [bench run sheet](Documentation/BENCH_RUN_SHEET_v1.5.0.md).)

Previous release **v1.4.1** (cut 2026-11-07 — CW input validation,
nonblocking Flex discovery, FTX-1 reply validation and head-specific
rigctld power scaling. Xcode: 1,346 passed, 57 hardware tests skipped.
Hardware verification and battery-specific scaling remain pending.)

Previous release **v1.4.0** (cut 2026-11-06 — Hamlib parity release:
differential audit and capability-coverage tooling, RF power units,
Yaesu newcat split without `ST`, CW keyer / CW text and Yaesu TX meters,
`Mode.dataAM`, FTX-1 Main/Sub clarifier, `FlexRadioDiscovery`, Icom VOX
delay and select-scan fixes, Elecraft VFO B modes; Hamlib reviews
through `9199f8a`.  Coverage 49% → 71.3%.  Mock-tested only.  Test
count 1001 → 1178.)
Previous release **v1.3.1** (cut 2026-10-22 — DATA-mode wire fixes
from a MacWinlink FT-710 field report: Yaesu newcat `.dataUSB` is `MD0C;`
(was `MD09;`, RTTY-U) and `getMode` reads `A`–`F`; Elecraft K3-family
DATA modes add `DT`; K2 DATA-USB / DATA-LSB were swapped.  Mock-tested
only.  Test count 985 → 1001.)
Previous release **v1.3.0** (cut 2026-10-21 — catalog 126 → 137:
native Flex SmartSDR slices A–H (`FlexSmartSDRProtocol`, port 4992),
QRP Labs QMX, Hamgeek uSDX, Icom ID-52A/E PLUS.  New `Mode` cases
`.amN` / `.dataFMN` / `.c4fm` / `.dstar` and
`RadioDefinition.preferredDataMode`.  Hamlib audit of every mapped radio
against `06335264`: G90 RIT, FTX-1 `CF` clarifier and full mode table,
FT-1000MP / MARK-V / FT-920 status, meters and RIT/XIT, FT-847 satellite
opcodes, TH-D74/D75 `MD band,mode`, Kenwood TM/TH serial settings.
Minor bump because public enums gained cases.  Mock-tested only.  Test
count 911 → 985.)
Previous release **v1.2.20** (cut 2026-10-19 — Elecraft `FT` / `TQ` /
`RT` / `XT` replies are validated instead of prefix-checked; Icom power
readback is clamped to 100% (G90 full-power `02 5F`); the rigctld server
caps lines at 4096 bytes; Yaesu newcat monitor gain uses `ML1` and
monitor on/off sends `ML0` + 3 digits.  CI runs the tests before the
Pages deploy; `IcomReleaseValidator` checks v1.2.16–v1.2.19 on real
radios.  Mock-tested only.  Test count 894 → 911.)
Previous release **v1.2.19** (cut 2026-10-08 — Icom DATA modes:
the IC-7300/MK2 `0x26` frame gained its VFO byte and carries every mode,
`getMode` reads the DATA flag on every Icom, the IC-7700 and ~20 radios
without DATA modes stop getting the wrong DATA commands, the MK2 has its
own command set and `1A 05` menu table.  Yaesu newcat and Elecraft
K3/K4/KX set commands are verified like Hamlib (`ID;`) instead of waiting
for echoes the radios never send; Yaesu `AC` tuner replies are drained and
`getRIT` no longer clears the clarifier.  IC-F8101 gets its own command
set; D-STAR radios drop fake DATA modes; Yaesu power on/off follows
Hamlib.  Mock-tested only.  Test count 851 → 894.)
Previous release **v1.2.18** (cut 2026-10-07 — P0/P1 items from
the 2026-10 Hamlib review.  Kenwood set commands are now verified with
`ID;` instead of waiting for a reply real radios never send, and DATA
modes use each radio's real command (`MD`+`DA` on TS-590S/SG,
`OM0<hex>` on TS-990S, `SF` on TS-890S, `MD6`/`MD9` on Flex,
`ZZMD` on PowerSDR / Thetis) instead of the invalid `MD12;`/`MD13;`.
FT-100 and FT-920 now use the legacy Yaesu CAT layout at 4800 baud
(they had been driven with the FT-817 protocol at 38400).  Serial
ports open with `TIOCEXCL`.  Mock-tested only.  Test count
817 → 851.)
Previous release **v1.2.17** (cut 2026-10-07 — Hamlib upstream
review `0839c031` → `7a556db`.  Four fixes: the rigctld bridge now
accepts the decimal frequencies Hamlib's own netrigctl client sends
(`F 14074000.000000`, previously `RPRT -1`) and can no longer be
crashed by `nan` / `inf` level values; FT-817 family DATA-USB/LSB
selects DIG `0x0A` instead of FM packet `0x0C`; Icom `setAGC` /
`getAGC` use each model's Hamlib `agc_levels` byte instead of
`RIG_AGC_*` enum values; Xiegu G90 default CI-V `0x88`.  Also
unblocked `main` CI, which had been red on every push since
v1.2.0 (2026-07-25) — the doc-coverage check failed first, so the
test suite never ran in CI for v1.2.0–v1.2.16.  Mock-tested only — no hardware verification;
shipped to gather field feedback.  Test count 793 → 817.)
Previous release **v1.2.16** (cut 2026-08-21 — final piece
of the macwinlink-releases#66 fix arc.  v1.2.15 realigned the
RPRT wire encoding, but field-test on IC-7100 with beta40 rc1
confirmed the underlying `.rejected` throw itself was
untouched.  Root cause: the IC-7100 (and any Icom in
transceive mode) sends unsolicited async broadcasts —
frequency change, mode change, spectrum-scope data — on the
same CI-V bus used for CAT command replies.  When one arrived
between our `sendFrame` and the ACK read, `receiveFrame`
returned it, `setPTT` saw `isAck == false` and threw
`.commandFailed` even though the CAT write itself succeeded
and the radio keyed correctly.  Hamlib solves this at
`rigs/icom/frame.c:158-165` (IC-7100 pre-transaction flush)
and `rigs/icom/frame.c:216-236` (async-frame skip in the
receive loop, calling `icom_is_async_frame` at
`icom.c:9253-9265`).  v1.2.16 mirrors both: adds a
`requiresPreTransactionFlush` opt-in on `CIVCommandSet`
(IC-7100 / IC-705 opt in), and loops `receiveFrame` past
echo + broadcast + spectrum-scope frames.  Silently fixes
the same class of race for setMode / setFreq / selectVFO
etc. — everything that shares the set-then-ACK CAT path.
12 new tests lock the async-skip and flush behaviors.  Test
count 782 → 793, zero regressions.)  Previous release
**v1.2.15** (cut 2026-08-20 — two-topic
patch release: (1) `RigctldProtocol.ReturnCode` raw values
aligned with Hamlib canonical `rig_errcode_e` (rig.h) —
third followup to macwinlink-releases#54, addressing
macwinlink-releases#66 (MacWinlink beta38 candidate field
report). Our pre-v1.2.15 enum had a SwiftRigControl-invented
`.communicationError = -5` wedged between `.notImplemented =
-4` and `.timeout`, shifting every subsequent value by one;
our `.rejected = -10` was being decoded by Hamlib as
`RIG_ETRUNC` "arg truncated" (the exact wording in
Direwolf's log), not `RIG_ERJCTED` "rejected". Fix
re-numbers seven cases to their Hamlib symbols, removes
`.communicationError`, adds `.argTruncated`, `.busError`,
`.busBusy` for wire-code coverage. (2) IC-7300 mk2 catalog
correctness — Icom shipped the mk2 with CI-V default
address `0xB6` (Hamlib `icom.c:585`), not `0x94` as
SwiftRigControl v1.1.3–v1.2.14 assumed. Enumeration would
silently fail on a factory-default mk2. Same-class bug found
in IC-7760 (SwiftRigControl `0xB0` vs Hamlib `0xB2` /
`ic7760.c:126`), both fixed. IC-7300 mk2 frequency coverage
also corrected from 30 kHz–54 MHz to 30 kHz–74.8 MHz with
4m TX band added (matches Hamlib `ic7300.c:1309-1322`).
20 return-code parity tests + 58 Icom CI-V address drift
tests locked. Test count 759 → 782, zero regressions.)
Previous release **v1.2.14** (cut 2026-08-14 —
`ClientSession.receiveLine()` no longer drops bytes across
TCP receive boundaries. Second followup to
macwinlink-releases#54: after v1.2.12 (dump_state handshake)
and v1.2.13 (vfo_opt parser) unblocked Direwolf PTT through
IC-7100 on MBA, every PTT toggle logged a Hamlib warning
(`-9 Command rejected` on unkey, `-10 arg truncated` on key)
even though the radio keyed correctly. Root cause: two
latent bugs in the receive-loop that Direwolf's rapid PTT
pattern exercised — TCP coalescing (`T VFOA 1\nT VFOA 0\n`
in one recv) had the tail discarded, and TCP fragmentation
(`T VFOA` then ` 1\n`) had the first chunk dropped entirely.
Fix introduces `LineBuffer` value type that holds unconsumed
bytes across `receive()` calls. Zero API change. 19 new
tests (9 LineBuffer + 10 setPTT wire byte-exact). Test
count 740 → 759, zero regressions.) Previous release
**v1.2.13** (cut 2026-08-14 — netrigctl
`vfo_opt=1` extended command syntax. Follow-on from v1.2.12:
after the `\dump_state` handshake succeeded, Direwolf sent
`T VFOA 1` (the extended "set PTT on this VFO" form netrigctl
uses when the server advertises >1 VFO) and our parser tried
`Int("VFOA")` → `RPRT -1` → Direwolf gave up on PTT
(macwinlink-releases#54 followup). Fix adds `stripLeadingVFO(_:)`
keyed on Hamlib `src/misc.c:616` canonical VFO table, wired
into every parser case whose Hamlib entry is not `ARG_NOVFO`
(F/f, M/m, I/i, X/x, S/s, L/l, U/u, T/t, Y/y + their `\set_*`
/ `\get_*` forms). Stripped VFO is discarded — `RigController`
is single-VFO — but the wire syntax is accepted. 27 new tests.
Test count 713 → 740, zero regressions.) Previous release
**v1.2.12** (cut 2026-08-14 — canonical
Hamlib `\dump_state` netrigctl handshake. Previous 6-line
payload bailed netrigctl's positional `num_sscanf` parser with
`-8 Protocol error`; MacWinlink beta37 shipped a Direwolf
`PTT RIG 2` path that targets our embedded `RigControlServer`
and surfaced the gap (jjones9527/macwinlink-releases#54). Fix
emits the full sequence from Hamlib `rigctl_parse.c:4685`: RX
and TX range slots + terminators, tuning-step + filter lists +
terminators, four scalar limits, preamp/attenuator lists, six
`has_get/set_func/level/parm` bitmasks, and a protocol-1
`setting=value` extension block closed by `done`.
`RigctldResponse.formatDefault()` gains a `suppressRPRTTrailer`
path so `\dump_state` and `\dump_caps` can omit the RPRT
trailer (matching Hamlib's `ARG_OUT` gating at
`rigctl_parse.c:1921`) without regressing v1.2.9's RPRT fix
for every other command. Thirteen new tests lock the wire
format including a full round-trip through the same parsing
loop `netrigctl_open` uses. Test count 700 → 713, zero
regressions.) Previous release **v1.2.11** (cut 2026-08-13 —
Yaesu portable
CAT `.dataFM` mode-selector fix. `modeSelector(for:)` in
`YaesuPortableCAT` previously covered `.dataUSB` and
`.dataLSB` but not `.dataFM`, which fell into the switch
default and threw `unsupportedOperation`. Broke VARA-FM
gateway connects on FT-857 (MacWinlink beta31 field report,
jjones9527/macwinlink-releases#27). Per Hamlib
`ft817.c:1624-1625`, `RIG_MODE_PKTFM` shares the same PKT
selector byte (`0x0C`) as `PKTUSB`/`PKTLSB` — the FT-817
family's CAT has a single PKT selector; band + data-jack
routing determines the sub-mode. Fix extends the existing
switch case. Scope covers FT-817/818/857/857D/897/897D/100/
920/mcHF QRP uniformly. Test count 681 → 683, zero
regressions.) Previous release **v1.2.7** (cut 2026-08-01 —
Category D
audit cleanup: six `StandardIcomCommandSet` variants
(IC-R8600, IC-R75, IC-R9500, IC-R20, IC-92AD, ID-1)
reclassified from `.targetable` to `.currentOnly` for Hamlib
parity. This is hygiene, not a user-visible bug fix — the
diverging code paths (0x26 DATA-mode opcode) are unreachable
on these radios because none supports the PKTUSB/PKTLSB modes
SwiftRigControl models as `.dataUSB`/`.dataLSB`. VFO-select
wire bytes remain identical. Also closes the audit item for
IC-7610/IC-7600/IC-7800/IC-7851 — deep-dive against the
IC-7600 CI-V manual and Hamlib icom.c:10034 established that
`.mainSub` is wire-correct on these flagships and the
initial "Category B mismatch" label was a misdiagnosis. Test
count 678 → 681, zero regressions.) Previous release
**v1.2.6** (cut 2026-08-01 — IC-7000
wire-format triple fix surfaced by the
`Documentation/VFO_MODEL_AUDIT.md` investigation. Prior
releases shipped `StandardIcomCommandSet.ic7000` as
`.targetable` with the default `requiresModeFilter: true`,
which broke every `setMode` call on the IC-7000 — Hamlib
audit revealed three separate issues: wrong VFO model (should
be `.currentOnly` per `.targetable_vfo = 0`), forbidden mode
filter byte (`icom.c:2199` explicitly excludes IC-7000 from
passband-data support), and missing `.data_mode_supported`
gate on the `0x1A 0x06` DATA-mode follow-up. Introduces a new
`supportsDataMode` protocol field (default `true`) modelling
Hamlib's per-radio flag. Also bundles the doc reconciliation
that surfaced the audit. Test count 674 → 678, zero
regressions.) Previous release **v1.2.5** (cut 2026-07-31 —
Catalog-drift
test coverage buildout. Two new suites: a 7-test
`StandardIcomCommandSetVariantsTests` locking every CI-V
address and echo-flag on all 30 named Icom factory variants
against Hamlib, plus a 12-test `YaesuQuirksPresetsTests`
locking every field of every named Yaesu `Quirks` preset and
verifying the `withTargetableMode(_:)` copy-with-override
helper. Full Hamlib audit found zero mismatches in the shipped
catalog — the tests are a regression net for future edits.
Also flags the VFO-model parity question on IC-7610 / IC-7600
/ IC-7000 as deferred pending an architecture review. Test
count 655 → 674, zero regressions.) Previous release **v1.2.4**
(cut 2026-07-31 — THFamilyCAT
(TH-F6A / TH-F7E) step field now computed from the frequency
per Hamlib `th.c:209-241` instead of snapshotted from the last
`getFrequency`. Fixes above-470-MHz UHF sets on a fresh actor
(previously defaulted to step `0` = 5-kHz grid; UHF needs step
`4` = 10-kHz grid) and eliminates the stale-cache race between
front-panel step changes and app-initiated sets. Also ships a
zero-behavior structural refactor: four largest files split
under the 500-line soft cap
(`RadioCapabilitiesDatabase+Icom.swift` 1049 → 544,
`YaesuCATProtocol.swift` 977 → 663,
`RigctldCommandHandler.swift` 900 → 548,
`RadioCapabilitiesDatabase+Kenwood.swift` 874 → 426) with
five new sibling extension files. Test count 651 → 655, zero
regressions.) Previous release **v1.2.3** (cut 2026-07-30 —
Yaesu newcat MD (mode) command qualifier byte. Prior releases
emitted `MD<char>;` — no qualifier byte at all. Hamlib emits
`MD0<char>;` universally, with `MD1<char>;` for VFO B on radios
with `RIG_TARGETABLE_MODE`. Real newcat radios accept the short
form opportunistically but the correct wire has always
included the qualifier, and on the 8 shipped targetable-mode
radios (FT-2000, FTDX-5000, FTDX-9000, FTDX-10, FT-710,
FTDX-101D/MP, FTX-1) `setMode(vfo: .b)` now correctly addresses
sub VFO instead of silently landing on main. Added
`Quirks.hasTargetableMode` field + `withTargetableMode(_:)`
copy-with-override helper. Test count 647 → 651.) Also
**v1.2.2** (cut 2026-07-30 —
Yaesu newcat SH (IF filter / bandwidth) per-family wire-format
dispatch. Prior releases shipped one universal `SH0%02d;`
form; per Hamlib `newcat.c:9202-9220` there are four
incompatible variants across the family. FTDX-10, FT-710,
FTX-1 (double-zero `SH00%02d;`), FTDX-101D/MP, FT-891 (VFO +
narrow flag), and FT-2000/FTDX-3000 (zero without qualifier)
silently rejected the old form. Fixed via a new
`Quirks.SHCommandStyle` enum and three named presets
(`.ftdx10Family`, `.ftdx101Family`, `.ft2000Family`). Test
count 640 → 647.) Also **v1.2.1** (cut 2026-07-29 — targeted safety
patch. Fixes low-baud-rate serial framing in `YaesuPortableCAT`
and `YaesuFT847CAT` that surfaced as "Received invalid response
from radio" on FT-857 at 4800 baud (MacWinlink beta30 field
report). Adds `SerialTransport.readExact(count:timeout:)` — the
fixed-length counterpart to `readUntil(terminator:timeout:)` —
with a source-compatible default extension and an
`IOKitSerialPort` `Darwin.read` override that inherits the
remaining time budget. Every Yaesu binary status/ACK path now
accumulates across multiple OS reads instead of rejecting
partial frames. Test count 635 → 640.)
Also **v1.2.0** (cut 2026-07-25 — largest release
in SwiftRigControl history. Catalog grew 103 → 126 radios (23
additions across Icom, Yaesu, Kenwood, Flex, Ten-Tec), 5 new
protocol adapters (`YaesuPortableCAT`, `YaesuFT847CAT`,
`YaesuFT1000MPCAT`, `TMFamilyCAT`, `THFamilyCAT`), plus 25
latent protocol bugs fixed via a Hamlib byte-level audit that
gated the ship decision. Test count 542 → 635. Additional
follow-up items for v1.2.2+ tracked at the end of CHANGELOG's
[1.2.0] section. Includes new `Vendor.allRadios` statics,
`withCivAddress(_:)`, `HostRequirement` flag, and a weekly
Hamlib upstream-watch GitHub Action. Full plan:
`Documentation/RADIO_PARITY_v1.2.md`.) Also **v1.1.3**
(cut 2026-07-24 — additive catalog release:
`Vendor.allRadios` static arrays, `allSupportedRadios` +
`allRadios(for:)` aggregate, `withCivAddress(_:)` helper +
weekly `hamlib-watch` GitHub Action digest workflow). Also
**v1.1.2** (cut 2026-07-15 — safety patch. Fixes Yaesu HF stop-bit
/ handshake mis-framing (issue #12), Kenwood setPTT / getPTT bugs
that keyed the transmitter, Yaesu split / selectVFO command
collision, plus per-radio serial-framing gaps and correctness
fixes across seven vendors. Grounded in a Hamlib parity audit —
see CHANGELOG.md for provenance. Follows v1.1.1 cut 2026-07-10
for Yaesu PTT-on-connect, issue #11.)
**Swift tools:** 6.2, language mode `.v6` (strict concurrency)
**Minimum platform:** macOS 14
**License:** LGPL v3.0

> The earlier `[1.1.0]`/`[1.2.0]`/`[1.3.0]` CHANGELOG headings
> describe work that shipped under the `v1.0.6` git tag — see the
> version-numbering note at the top of CHANGELOG.md. The *real*
> v1.1.0 is the heading dated 2026-05-29.

> This roadmap is a living document. Per `CLAUDE.md`, it is updated
> after every commit or coherent batch of work. If something here
> contradicts the code, the code wins — fix the roadmap.

---

## North star

Meet or exceed the practical capabilities of Hamlib / `rigctld` for
the radios SwiftRigControl supports, with a modern Swift 6
actor-based API that feels native to macOS developers building
amateur-radio applications.

Hamlib is the reference implementation. We are not trying to match
its 350+ radio count; we are trying to match its **depth** on the
radios we actually verify, while presenting a much better-typed,
safer, and more ergonomic API.

---

## Current state — honest assessment

> **Snapshot from May 2026, kept for the record.** Most gaps below have since closed (CI exists, a DocC catalog, mock transport and event stream shipped, the catalog has 138 entries in v1.5.0, and the ID-51A Plus joined the hardware-verified radios). The header of this file, `CHANGELOG.md` and `Documentation/RADIO_VERIFICATION_STATUS.md` are current.

### What exists and works

- Actor-based public facade (`RigController`) over the `CATProtocol`
  abstraction.
- Five vendor protocols implemented: Icom CI-V, Elecraft (text),
  Yaesu CAT, Kenwood (text), Ten-Tec (Orion + Legacy), plus
  CI-V-compatible Xiegu.
- ~80 radio definitions in `RadioCapabilitiesDatabase` (most are
  *definition-only*, see verification status below).
- Per-feature `RigController` extensions (Frequency, Mode, PTT,
  VFO, Power, Split, RIT/XIT, DSP, LevelControls, Memory,
  SignalStrength, Configuration, CacheManagement, Connection).
- `RadioStateCache` actor with TTL for query coalescing.
- `rigctld`-compatible TCP server (`Network/`) so existing tools
  (WSJT-X, fldigi, JS8Call) can drive a SwiftRigControl backend.
- XPC helper (`RigControlXPC` + `RigControlHelper`) for Mac App
  Store / sandboxed apps.
- 192 tests passing on Swift Testing framework (unit + protocol
  via `MockTransport` + hardware suites gated by env vars).
- Build is clean: zero warnings under Swift 6 strict concurrency.

### Hardware-verified radios

Only these are exercised against real hardware. All other
definitions are **paper-only** until proven otherwise.

| Radio             | Verifier target                                                   | Notes |
| ----------------- | ----------------------------------------------------------------- | ----- |
| Icom IC-7100      | `Tools/SwiftRigControlTools/HardwareValidation/IC7100Validator`   | HF/VHF/UHF, 100W |
| Icom IC-7600      | `Tools/SwiftRigControlTools/HardwareValidation/IC7600Validator`   | HF/6m dual receiver |
| Icom IC-9700      | `Tools/SwiftRigControlTools/HardwareValidation/IC9700Validator`   | VHF/UHF/1.2GHz |
| Elecraft K2       | `Tools/SwiftRigControlTools/HardwareValidation/K2Validator`       | HF QRP |
| Kenwood TH-D72(A) | `Tools/SwiftRigControlTools/HardwareValidation/THD72Validator`    | VHF/UHF dual-band handheld with APRS/GPS |

### Gaps measured against the north star

1. **No continuous integration.** `.github/workflows/` does not
   exist. There is no automated proof that `main` builds or tests
   pass on any commit other than locally.
2. **Executable target sprawl.** `Package.swift` declares 16
   debug/validator executables. Every library consumer compiles
   them transitively. This is the single biggest "modernization"
   miss.
3. **No simulator transport in the shipped library.**
   `ConnectionType.mock` exists but throws at runtime;
   `MockTransport` is buried in `Tests/`. App developers cannot
   build or demo against the library without real hardware.
4. **No reactive state observer.** Apps must poll. This is the
   single biggest API-design gap vs. a "modern" library —
   SwiftUI apps want `AsyncStream`, not a polling loop.
5. **No DocC catalog.** Public API discoverability depends on
   the README and one large API_REFERENCE markdown file.
6. **Deprecated APIs still present.** The legacy
   `IcomCIVProtocol.init(transport:civAddress:capabilities:)`
   carries a `@available(*, deprecated)` marker. Six static
   `RadioDefinition` properties are also marked for removal.
7. **Verification overclaim risk.** The README spec tables list
   many radios with no qualifier; readers may infer they are
   tested. They are not.
8. **Version drift (Phase 0 — reconciled 2026-05-22).** Latest git
   tag was `v1.0.6`; CHANGELOG headings advertised `[1.3.0]`. The
   work *was* released — under `v1.0.6` — but with stale version
   labels in CHANGELOG. A note at the top of CHANGELOG.md now makes
   this explicit. Going forward, CHANGELOG headings must match the
   git tag they ship under.
9. **Hamlib parity holes on verified radios.** No TX meters
   (PWR/SWR/ALC/COMP read), no CW keyer config, no scanning
   commands, no antenna selector, no spectrum scope.

---

## Phase 0 — Honesty pass

**Goal:** make every claim in the repo true before adding features.
This is blocking for all subsequent phases; it costs about a day.

- [x] **Reconcile version.** Confirmed actual current version is
      `v1.0.6` (git tag, released 2026-04-30). CHANGELOG and ROADMAP
      headers corrected; CHANGELOG carries an explanatory note about
      the legacy `[1.1.0]`/`[1.2.0]`/`[1.3.0]` headings. No retag
      needed; no source-code version constants existed.
- [x] **Update CHANGELOG `[Unreleased]` section.** Single uncommitted
      change (IC-7600 Main/Sub fix from commit `3931887`) now sits
      under `[Unreleased]`.
- [x] **Architecture diagram refresh.** Roadmap's current-state
      section now lists `TenTec/`, `Xiegu/`, `THD72Protocol`,
      `Network/`, `Cache/`.
- [x] **Audit README spec tables.** Rather than add a column per
      row (which would balloon noise on ~98 entries), the four
      hardware-verified radios are tagged inline with
      **[Hardware]**; the rest are implicitly Definition per the
      lead paragraph and the verification-status table.
- [x] **Update README's "Hardware-Verified" section** — the
      table at the top of the README already lists the four
      verified radios (IC-7100, IC-7600, IC-9700, K2) with their
      validator paths, and the Supported-Radios lead paragraph
      now references it explicitly.
- [x] **Add a `verificationStatus` field to `RadioDefinition`.**
      New `VerificationStatus` enum (`.hardware` / `.definition`).
      Defaults to `.definition`; IC-7100, IC-7600, IC-9700, K2
      promoted to `.hardware`. Surfaced via
      `RigController.verificationStatus`. Guarded by 8-test
      `VerificationStatusTests` suite.
- [x] **Sweep inline `(vX.Y.Z)` tags** — both
      `Documentation/API_REFERENCE.md` and `USAGE_EXAMPLES.md`
      carry a version-label note pointing readers to
      `CHANGELOG.md`'s reconciliation. The earlier API-style
      note describing the pre-namespace flat form has been
      updated to describe the vendor-namespaced surface.
- [x] **Commit Phase 0 work** with `docs:` prefix. No source code
      change in this phase.

**Exit criteria:** any new reader can trust the README's
verification claims, and the version number in every doc matches
the latest git tag.

---

## Phase 1 — Foundations

**Goal:** establish the engineering hygiene a library deserves.
None of these are user-visible features, but every subsequent
phase depends on them.

### 1.1 Continuous integration

- [x] Add `.github/workflows/ci.yml` running on push and PR:
  - [x] `swift build` on macOS runner (`macos-15`, latest-stable Xcode).
  - [x] `swift test --parallel` (hardware suites auto-skip via
        `.enabled(if:)` env-var gates).
  - [x] Library built with `-Xswiftc -warnings-as-errors`; other
        targets built without to allow transient warnings in
        debug-tool executables.
  - [x] Cache `.build` between runs keyed on `Package.resolved` +
        `Package.swift`.
- [x] Add status badge to README.
- [x] Document local-equivalent commands in CONTRIBUTING.md.

### 1.2 Executable target evacuation

Decision: move debug-tool executables out of the consumed package.

- [x] Inventory complete: 16 executables grouped as Hardware
      Validators (5), Interactive Validators (8, stdin-driven),
      and Elecraft Debug Tools (3). All retained — none archived.
- [x] Created `Tools/SwiftRigControlTools/Package.swift` as a
      separate SwiftPM project depending on the parent via
      `.package(path: "../..")`.
- [x] Moved all 16 executables + `ValidationHelpers` shared library
      under `Tools/SwiftRigControlTools/` with three subfolders
      (`HardwareValidation/`, `InteractiveValidators/`,
      `Debugging/`).
- [x] Removed 16 `.executable` products and `ValidationHelpers`
      target from the main `Package.swift`. Kept `RigControlHelper`
      (real shipping component).
- [x] Updated README, CLAUDE.md, ROADMAP, and the moved
      `HardwareValidation/README.md` to show new invocation
      (`cd Tools/SwiftRigControlTools && swift run <Tool>`).

**Acceptance met:** main package now declares 3 products
(`RigControl`, `RigControlXPC`, `RigControlHelper`). Downstream
consumers no longer transitively compile the 16 debug executables.
`swift build --target RigControl` completes in ~0.2s on a warm
cache vs. ~5s before.

### 1.3 Ship a real mock transport — and an in-memory dummy radio

Hamlib precedent: Model 1 ("Dummy") is a generic in-memory rig that
exercises the full `RIG` API without any serial protocol. Source:
`rigs/dummy/dummy.c`. App developers use it for development and CI.
SwiftRigControl ships the equivalent.

- [x] **Public `MockSerialTransport`** under
      `Sources/RigControl/Transport/MockSerialTransport.swift`.
      Scriptable byte-level transport for protocol-level testing.
      Roughly the existing test fixture's behavior, promoted to a
      stable public actor with full doc-comments.
- [x] **Public `DummyCATProtocol`** under
      `Sources/RigControl/Protocols/Dummy/DummyCATProtocol.swift`.
      Direct `CATProtocol` conformer holding frequency, mode, PTT,
      VFO, power, split, RIT/XIT, DSP, level controls, memory state
      as actor-isolated fields. The Swift analogue of Hamlib Model 1.
- [x] **`RadioDefinition.dummy(name:capabilities:)`** factory and
      a new `.dummy` Manufacturer case so dummy rigs are honest
      about what they are.
- [x] **`ConnectionType.mock` wired** to `MockSerialTransport`
      (instead of throwing). When paired with `.dummy()` the
      transport is ignored; when paired with a real radio it lets
      you script byte-level responses for protocol testing.
- [x] **`Examples/BasicUsage/DummyRadioExample.swift`** reference
      file plus a SwiftUI preview-pattern snippet in its trailing
      comments.
- [x] **Tests:** 22 new tests across `MockSerialTransportTests`
      (10) and `DummyCATProtocolTests` (12). Full suite now
      222/222 passing.

**Acceptance met:** a SwiftUI `#Preview` can construct a working
`RigController` via `RadioDefinition.dummy()` and `ConnectionType.mock`
with no serial port, no XPC helper, and no hardware.

### 1.4 Remove deprecated API surface

Source-breaking *in the strict sense*. Project policy: deprecation
removals stay in the **v1.0.x** line. Each item had carried a formal
`@available(*, deprecated)` marker for at least one release, so
callers who heeded the warnings are already migrated. Reserve
major-version bumps for genuinely scope-changing API rewrites
(e.g. introducing capability-trait protocols in Phase 5), not
for cleanup of long-deprecated surface.

- [x] **Deleted `IcomCIVProtocol.init(transport:civAddress:capabilities:)`.**
      Callers must now construct an explicit command set
      (`StandardIcomCommandSet`, `IC7100CommandSet`, etc.) and pass
      it via the modern init.
- [x] **Deleted the six deprecated `RadioDefinition` static
      properties** (`.icomIC9700`, `.icomIC7300`, `.icomIC7600`,
      `.icomIC7100`, `.icomIC7610`, `.icomIC705`). The function-style
      factory methods (`.icomIC9700()` with an optional
      `civAddress:` parameter) remain.
- [x] **Deleted the `init(transport:)` requirement from `CATProtocol`**
      and the satisfying-only single-arg inits on every conformer
      (Icom's `preconditionFailure`-throwing variant; the
      `.full`-defaulting variants on Yaesu, Kenwood, Elecraft, THD72,
      Ten-Tec Orion / Legacy). Construction is now exclusively the
      job of concrete-type inits and `RadioDefinition.protocolFactory`.
- [x] CHANGELOG `[Unreleased]` has migration snippets for each
      deletion. The CHANGELOG explicitly notes that the next
      release stays in the v1.0.x line.

**Phase 1 exit criteria:** CI green, library compile time
substantially reduced for consumers, mock-driven SwiftUI demo
works, deprecated APIs gone.

---

## Phase 2 — Reactive state

**Goal:** close the largest API-design gap vs. Hamlib. Hamlib
forces apps to poll; we should let SwiftUI apps observe.

### 2.1 Event stream

The proposed `RigStateObserver` callback protocol from the old
roadmap is workable, but `AsyncStream` is more idiomatic for
Swift 6 / SwiftUI. Recommendation: ship the stream first; defer
the callback protocol until a user asks for it.

- [x] **`RigStateEvent` enum** with 16 cases covering frequency,
      mode, PTT, VFO selection, power, split, RIT/XIT, signal
      strength, AGC, NB, NR, IF filter, level controls (unified
      via a `LevelKind` discriminator), power state, and
      `ConnectionState`. New `ConnectionState` enum with
      `.disconnected`, `.connecting`, `.connected`, `.degraded`,
      `.reconnecting` cases — the latter two populated by 2.3.
- [x] **`RigController.events: AsyncStream<RigStateEvent>`**.
      Each access returns a fresh stream; the controller fans
      every emission out to all active subscribers. Per-subscriber
      `.bufferingNewest(64)` policy bounds memory under slow
      consumers. Subscribers auto-deregister on cancellation via
      `onTermination`. New subscribers see a replay of the current
      `ConnectionState` so SwiftUI views that subscribe lazily
      still get the right initial state.
- [x] **All `set*` paths on `RigController` emit** after the
      underlying protocol acknowledges (and after cache
      invalidation). Setters that fail do NOT emit. Memory channel
      operations deliberately omitted — they're app-managed state,
      not radio-state-change events.
- [x] **`connect()` / `disconnect()` emit
      `.connectionStateChanged`**, including a `.connecting`
      transition that flips to `.disconnected` if the underlying
      protocol's `connect()` throws.
- [x] **Deferred:** `RigStateObserver` callback protocol. The
      `AsyncStream` API is the right shape for Swift 6 / SwiftUI;
      a callback bridge adds complexity for users who can't use
      async, and no one has asked for it yet. Reopen if requested.
- [x] **Tests:** 12 new tests in `RigControllerEventsTests`
      covering connection lifecycle, state-change emission,
      ordering, multi-subscriber fan-out, cancellation cleanup,
      no-dedupe policy, and failed-set non-emission.

### 2.2 Polled state broadcaster

Some state (signal strength, frequency, mode, PTT from front-panel
mic) the radio does not push. Provide an opt-in poller that fans
sampled values through the same `events` stream as setter-driven
changes — UI doesn't care whether a change came from a `set` or a
poll.

- [x] **`RigController.startPolling(_:)` / `stopPolling()` /
      `isPolling`**. Each enabled field gets its own `Task` stored
      on the actor keyed by name. `disconnect()` stops polling
      automatically. Calling `start` while already polling replaces
      the previous batch.
- [x] **`PollingConfiguration` struct** with per-field intervals
      (signalStrength, frequency, mode, ptt). Defaults are tuned
      for a typical UI: 200 ms S-meter, 1 s frequency, 2 s mode,
      100 ms PTT. Convenience helpers:
      `PollingConfiguration.uniform(every:)` and
      `PollingConfiguration.disabled`.
- [x] **Emission policy:**
      `signalStrength` emits every poll (continuous monitoring data);
      `frequency`, `mode`, `ptt` emit only when the value differs
      from the previous sample.
- [x] **Per-cycle error handling:** transient failures are
      swallowed so a single timeout doesn't kill the poller.
      Persistent failure escalates to `.connectionStateChanged(.degraded(...))`
      via Phase 2.3's connection-health monitor.
- [x] **Tests:** 10 new tests in `RigControllerPollingTests`
      using fast 50–100 ms intervals against the dummy radio.
      Covers lifecycle, configuration shapes, signal-strength
      always-emit, frequency/PTT change-only emission, and the
      "front-panel mic PTT" scenario where the protocol's PTT
      flips without going through `RigController.setPTT`.

### 2.3 Connection health

- [x] `ConnectionState` enum: `.disconnected`, `.connecting`,
      `.connected`, `.degraded(reason)`, `.reconnecting(attempt)`
      — shipped in Phase 2.1 with the event stream. Phase 2.3
      populates `.degraded` and `.reconnecting`.
- [x] **Heartbeat:** `getFrequency` probe at the configured
      `heartbeatInterval` (default 5 s). On `degradeAfter`
      consecutive failures (default 3), transition to
      `.degraded(reason:)`. A subsequent successful probe
      transitions back to `.connected`.
- [x] **Optional auto-reconnect:** `RetryPolicy` struct with
      `maxAttempts` (nil = forever), `initialDelay`, `maxDelay`,
      and `multiplier`. Delay between attempts is
      `min(initialDelay × multiplier^(attempt-1), maxDelay)`.
      When configured, the monitor tears down on `.degraded` and
      drives `.reconnecting(attempt: N)` transitions until either
      success (`.connected`) or exhaustion (`.disconnected`).
- [x] **All state transitions emit `.connectionStateChanged`**
      and flow through the same `events` stream as setter and
      polling events.
- [x] **`startHealthMonitor(_:)` / `stopHealthMonitor()` /
      `isMonitoringHealth`.** `disconnect()` stops the monitor
      automatically. Restart-replaces-monitor semantics.
- [x] **Test helper on `DummyCATProtocol`:**
      `simulateFailure(_:)` flips the dummy into "always-throw"
      mode and back. Lets tests deterministically exercise the
      failure path without real I/O.
- [x] **Tests:** 10 new tests in `RigControllerHealthTests`
      covering lifecycle, degradation, recovery, auto-reconnect
      success and exhaustion, and `RetryPolicy` backoff math.

**Phase 2 exit criteria met:** a SwiftUI app can write
```swift
for await event in rig.events { ... }
```
and render real-time radio state with no polling loop in user
code. The dummy radio + dummy event-stream pattern means apps
can develop, preview, and integration-test against the full
event surface (frequency, mode, PTT, signal strength, AGC, NB,
NR, IF filter, levels, RIT/XIT, power state, connection
lifecycle including degraded and reconnecting) with no real
hardware. Phase 2 is complete.

---

## Phase 3 — Documentation as a product

**Goal:** make the library discoverable without grep.

### 3.1 DocC catalog

- [x] Created `Sources/RigControl/RigControl.docc/` with curated
      organization:
      - `RigControl.md` — landing page with `Topics` grouping
        every top-level public symbol (controller, definitions,
        events, transports, models, protocols, network, errors).
      - `Articles/GettingStartedWithDummy.md` — develop without
        hardware (the SwiftUI preview pattern, recommended view
        model, capability-override examples).
      - `Articles/ReactiveState.md` — the `RigController.events`
        story (push + poll + health, emission policy, buffering,
        subscriber lifecycle, a complete `@Observable` example).
      - `Articles/VerificationStatus.md` — what `.hardware` vs
        `.definition` means, current status table, promotion
        criteria.
      - `Articles/AddingRadios.md` — condensed contributor guide
        (decision tree, recipe, Hamlib cross-check rule).
      - `Articles/HamlibMigration.md` — idiom-by-idiom mapping
        for C-Hamlib users.
- [x] Symbol pages for every top-level public type are linked
      from the landing page's `Topics` section so the docs site
      surfaces them at the root.
- [x] DocC plugin + `swift package generate-documentation`
      command — `swift-docc-plugin` is in Package.swift and CI builds
      DocC with warnings as errors (verified 2026-12-01).

### 3.2 Symbol-level DocC coverage

- [x] **Audit script** at `Scripts/check-public-docs.py` walks
      every Swift file in `Sources/RigControl/`, flags any public
      declaration that lacks a triple-slash doc comment, and
      excludes declarations whose identifier matches a
      `CATProtocol` / `SerialTransport` / `CIVCommandSet`
      requirement (DocC inherits documentation from protocol
      requirements automatically). Exits non-zero when issues
      remain — ready to wire into CI in the next sub-phase.
- [x] **Sweep complete.** From a baseline of 225 nominally
      undocumented declarations, the inheritance-aware audit
      identified 25 real gaps; all are now fixed. The script
      now exits clean on `main`.
- [x] **Doc comments added** to: `SerialConfiguration` `Parity`
      enum + init, `IOKitSerialPort` non-macOS stub + init,
      `RadioDefinition.Manufacturer`, `RigctldCommandParser` init,
      `SignalStrength` `<`, three `RigCapabilities` inits,
      `icomIC905`, every public field on
      `RigController.PollingConfiguration` and
      `HealthMonitorConfiguration`, `RetryPolicy` init,
      `TenTecOrionProtocol` init, `TenTecLegacyProtocol` init,
      `THD72Protocol` init, `IC9700CommandSet` init.
- [x] **CI lint** wired into `.github/workflows/ci.yml` as the
      first gate: a single `python3 Scripts/check-public-docs.py`
      step runs before the build/test steps, so doc regressions
      surface fast. The DocC build step that runs later (with
      `--warnings-as-errors`) catches a separate class of issue
      — broken symbol cross-references and parameter-name
      mismatches — that the lint can't see.

### 3.3 DocC tooling and hosting

- [x] **SwiftDocCPlugin dependency** added to `Package.swift`.
      Build-time-only — never linked into any product. CLAUDE.md's
      "no external dependencies" rule was updated to make the
      build-time-plugin exception explicit.
- [x] **DocC build step in CI** (`swift package generate-documentation
      --warnings-as-errors`) catches broken symbol references,
      missing parameter docs, and similar issues that the Swift
      compiler ignores.
- [x] **CI lint** (`Scripts/check-public-docs.py`) wired as a
      gating step.
- [x] **Power-API rename.** Discovered while clearing DocC warnings:
      the `setPower(_ watts:)` parameter name was misleading because
      Icom radios accept a 0–255 percentage scale (`PowerUnits.percentage`),
      not watts. Renamed the parameter to `level` across `CATProtocol`,
      every conformer, and `RigController`. Added a deprecated
      `setPower(watts:)` shim so source compatibility is preserved
      for callers that used the explicit label.
- [x] **GitHub Pages deploy** wired into `ci.yml`. The existing
      DocC build step now uses `--transform-for-static-hosting
      --hosting-base-path SwiftRigControl` so the output is
      ready-to-host. On push to `main`, three additional steps
      (`actions/configure-pages`, `actions/upload-pages-artifact`,
      `actions/deploy-pages`) publish to GitHub Pages under the
      `github-pages` environment. PR builds and tag builds still
      compile docs (with warnings-as-errors) but don't deploy.
- [x] **README links to hosted docs** — a Docs badge under the
      title and a paragraph at the top of the Documentation
      section both point to
      `https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/`.

**Phase 3 exit criteria met:** opening Xcode's Quick Help on any
public symbol returns a useful answer (Phase 3.1 + 3.2), CI fails
on undocumented additions and broken DocC references (Phase 3.3a),
and the hosted DocC site is the canonical reference, regenerated
on every push to main (Phase 3.3b). Phase 3 is complete.

**Phase 3 exit criteria:** opening Xcode Quick Help on any
public symbol returns a useful answer; the GitHub Pages site
is the first hit when someone searches "SwiftRigControl".

---

## Phase 4 — Hamlib parity on verified radios

**Goal:** every Hamlib command that exists for IC-7100, IC-7600,
IC-9700, and K2 should have a SwiftRigControl equivalent.

Each item is gated on a Hamlib cross-check (read `rigs/<vendor>/
<model>.c`) and a hardware-validator run.

### 4.1 TX-side metering

- [x] **`MeterReading` model** — single value type carrying the
      raw byte, a normalised 0..1+ value for UI bars, and a
      typed physical-unit accessor (watts / X:1 ratio / volts /
      amps / dB) selected by ``MeterReading/Kind``. Calibration
      curves transcribed from Hamlib's `icom_default_*_cal`
      tables in `rigs/icom/icom.c` so behavior matches Hamlib
      exactly on Icom radios. `MeterReading.decode(kind:raw:)`
      is the standard constructor; piecewise-linear interpolation
      handles the non-breakpoint values.
- [x] **`CATProtocol` methods**: `getRFPowerOut()`, `getSWR()`,
      `getALC()`, `getComp()`, `getVoltage()`, `getCurrent()`.
      Each defaults to `throw unsupported`; conformers opt in.
- [x] **`RigCapabilities` flags**: `supportsRFPowerMeter`,
      `supportsSWRMeter`, `supportsALCMeter`, `supportsCompMeter`,
      `supportsVoltageMeter`, `supportsCurrentMeter`. All default
      `false`; the three Icom flagships (IC-7100, IC-7600,
      IC-9700) opt into all six per the Hamlib level lists.
- [x] **`IcomCIVProtocol` implementation** wraps the existing raw
      0x15-subcommand readers (`getRFPowerMeter()`, `getSWRMeter()`,
      etc.) into typed `MeterReading` values, guarded by the
      capability flags.
- [x] **`DummyCATProtocol`** holds simulated raw values keyed by
      ``MeterReading/Kind`` with sensible idle defaults (RF power 0,
      SWR 1:1, voltage ~13.8 V, current ~1 A) and a
      `simulateMeter(_:raw:)` test helper. Returns readings
      unconditionally — the dummy is a simulator, not a real radio.
- [x] **`RigController` facade** with six matching accessors
      (`rfPowerOut()`, `swr()`, `alc()`, `comp()`, `voltage()`,
      `current()`) under `RigController+TXMeters.swift`.
- [x] **Tests**: 16 new in `MeterReadingTests` covering each
      calibration curve at every Hamlib breakpoint, interpolation
      between breakpoints, normalised value, typed-accessor nil
      semantics for wrong kinds, the dummy-served path, idle
      defaults, capability-gated unsupported error, and
      verified-radio capability promotion.
- [ ] **`getTemp()` deferred.** Hamlib has `RIG_LEVEL_TEMP_METER`
      but Icom CI-V's 0x15 0x17 (TX final temp) is documented on
      modern radios only and Hamlib's per-radio rfpower-cal tables
      don't include it for IC-7100/7600/9700. Tracked as a
      separate item; not blocking.

### 4.2 CW keyer

- [x] **Typed value wrappers**: ``CWSpeed`` (wpm, clamped 6–48),
      ``CWPitch`` (Hz, clamped 300–900), ``BreakInMode``
      (off/semi/full). Both numeric wrappers conform to
      `ExpressibleByIntegerLiteral` for ergonomic call sites
      (`rig.setCWSpeed(28)`).
- [x] **`CATProtocol` methods**: `setCWSpeed`/`getCWSpeed`,
      `setCWPitch`/`getCWPitch`, `setBreakIn`/`getBreakIn`,
      `sendCW(_ text:)`, `stopCW()`. All default to throw
      `.unsupported`.
- [x] **`RigCapabilities` flags**: `supportsCWKeyer` (covers
      speed/pitch/break-in) and `supportsSendCW` (covers text→CW).
      All three hardware-verified Icoms opt in.
- [x] **`IcomCIVProtocol` implementation** in
      `IcomCIVProtocol+CWKeyer.swift`. Uses the exact CI-V
      command bytes from Hamlib `icom_defs.h`:
      `0x14 0x0C` (KEYSPD), `0x14 0x09` (CWPITCH),
      `0x16 0x47` (BKIN), `0x17` (send/stop CW).
      Hamlib's full 43-entry `cw_lookup` table is transcribed so
      WPM↔byte conversion is byte-identical to Hamlib. Pitch
      uses the linear formula `(Hz-300) × 255 / 600`.
- [x] **`DummyCATProtocol`** holds CW state with sensible defaults
      (28 WPM, 600 Hz, semi break-in) plus `lastSentCW` and
      `isSendingCW` test helpers so SwiftUI previews can render
      realistic CW UI and tests can verify the send/stop path.
- [x] **`RigController` facade** with eight matching accessors.
- [x] **Tests**: 23 new in `CWKeyerTests`. Cover value-wrapper
      clamping, integer-literal init, full Hamlib `cw_lookup`
      cross-check at every breakpoint, decoder nearest-neighbor
      rounding, pitch formula at breakpoints + clamps,
      round-trip through dummy, ASCII truncation at 30 chars,
      non-ASCII stripping, before-connect throw, capability gating.
- [x] **Bonus fix:** pre-existing race in
      `pttPolledChangesEmit` test (subscriber registration vs.
      first poll) — subscribe-before-settle pattern documented
      on `RigController.events` and applied to the test.
- [ ] **Keyer memory write/recall** deferred. Hamlib doesn't
      expose this; the per-radio CI-V byte sequences for the
      8 keyer slots vary in non-obvious ways. Worth adding once
      we have hardware to verify against, but not blocking.

### 4.3 Scanning

- [x] **`ScanKind` enum** with all six modes Hamlib defines
      (VFO / memory / selectedMemory / priority / programmed /
      deltaF). String-backed, `CaseIterable`, `Sendable`. The
      roadmap originally called for `.programmed(edge1, edge2)`
      with embedded edge channels; in practice Hamlib's per-call
      edge parameter is rarely used (the radio remembers its
      edges) and embedding it complicates the enum. The simpler
      no-args case shipped; per-call edge selection is a follow-up.
- [x] **`CATProtocol` methods** `startScan(_:)` / `stopScan()`,
      both defaulting to throw `.unsupported`.
- [x] **`RigCapabilities` flags**: six independent bools
      (`supportsVFOScan`, `supportsMemoryScan`,
      `supportsSelectedMemoryScan`, `supportsPriorityScan`,
      `supportsProgrammedScan`, `supportsDeltaFScan`) mirroring
      Hamlib's `RIG_SCAN_*` bitfield. Per-radio support varies
      considerably; see `ScanKind`'s doc-comment matrix.
- [x] **`IcomCIVProtocol` implementation**
      (`IcomCIVProtocol+Scanning.swift`). Uses `0x0E` (C_CTL_SCAN)
      with sub-commands `0x00`/`0x01`/`0x02`/`0x03` from
      `icom_defs.h`. Unlike Hamlib, does NOT change the radio's
      VFO/MEM mode under the user — silent side effects hide bugs;
      callers should select the appropriate state first.
- [x] **`DummyCATProtocol`** tracks scan state and exposes an
      `activeScan` test helper.
- [x] **`RigController` facade**: `startScan(_:)` / `stopScan()`.
- [x] **Per-radio capability promotion** for IC-7100, IC-7600,
      IC-9700, each cross-checked against the matching Hamlib
      `IC{model}_SCAN_OPS` macro.
- [x] **Tests**: 10 new in `ScanningTests` covering dummy
      roundtrip, double-start replacement, idempotent stop,
      pre-connect throws, full capability-gating, and the three
      Icom per-radio matrices.
- [ ] **`setScanSpeed` / `setScanResume`** deferred. Hamlib
      exposes these as `RIG_LEVEL_*` settings; they're per-radio
      quirky and rarely used from apps. Tracked separately.

### 4.4 Antenna and band stack

- [x] **`CATProtocol` methods**: `selectAntenna(_ index: Int)`
      and `getAntenna() -> Int`. 1-based indexing to match
      operator and front-panel labels ("ANT 1", "ANT 2"). Both
      default to throw `.unsupported`.
- [x] **`RigCapabilities.antennaCount: Int`** carries both the
      "supports antenna selection" bit and the upper bound on
      valid indices. Default `1` (single fixed jack). Clamped
      to `≥1` on construction.
- [x] **`IcomCIVProtocol` implementation**
      (`IcomCIVProtocol+Antenna.swift`) using `C_CTL_ANT` (0x12)
      with 0-based byte on the wire. Public API stays 1-based.
- [x] **`ElecraftProtocol` implementation**
      (`ElecraftProtocol+Antenna.swift`) using Kenwood-derived
      `AN<n>;` form for the K2. Skips ACK wait on K2 (matches
      the existing setPower pattern — K2 doesn't echo SET).
- [x] **Per-radio capability promotion**, each Hamlib-verified:
      - IC-7100 → 2 (Hamlib `IC7100_HF_ANTS`)
      - IC-7600 → 2 (Hamlib `IC7600_ANTS`)
      - IC-9700 → 1 (per-band hardware jacks, no SW selection)
      - K2 → 2 (Hamlib `K2_ANTS`; requires KAT-2 internal tuner
        or KAT100 external — operators without the tuner see
        `commandFailed` at runtime, matching Hamlib's posture)
- [x] **`DummyCATProtocol`** stores `antennaIndex` and gates on
      the capability flag like a real radio (unlike scan, which
      is permissive — antenna selection has stricter semantics
      because indexing matters).
- [x] **`RigController` facade**: `selectAntenna(_:)` /
      `antenna()`.
- [x] **Tests**: 12 new in `AntennaTests` covering dummy
      roundtrip, single-antenna unsupported, out-of-range
      throws, before-connect throws, antennaCount clamping,
      capability promotion for all four verified radios, and
      Icom capability gating against synthetic radio caps.
- [ ] **Band stacking register read/write** deferred. Hamlib
      models only band-select (`RIG_PARM_BANDSELECT` →
      `0x1A 0x01 <band>`); the richer per-band-per-stack model
      varies per radio in poorly-documented ways and is not
      safe to ship without hardware verification. Tracked.

### 4.5 Rigctld bridge coverage

- [x] **TX meter `get_level` support** for SWR, ALC,
      RFPOWER_METER, RFPOWER_METER_WATTS, COMP_METER, VD_METER,
      ID_METER. Each formatted per Hamlib's `RIG_LEVEL_*` float
      semantics (six-decimal precision, natural physical units).
      Level-name strings cross-checked against
      `~/Developer/hamlib/src/misc.c`'s `rig_strlevel` table.
- [x] **CW `get_level` / `set_level` support** for KEYSPD and
      CWPITCH. Plain integer values (Hamlib treats these as
      `int` levels, not floats).
- [x] **Break-in via `set_func` / `get_func`** (new commands).
      Supports `SBKIN` (semi) and `FBKIN` (full); other function
      bits return `.notImplemented`. Off is set by sending the
      currently-active bit with value 0.
- [x] **Antenna via `set_ant` / `get_ant`** (new commands).
      `get_ant` returns Hamlib's four-field format
      (`AntCurr Option AntTx AntRx`); SwiftRigControl populates
      `AntCurr` from the radio and sets the other three to
      pass-through values.
- [x] **Scanning via `scan`** (new command). Accepts `VFO`,
      `MEM`, `SLCT`, `PRIO`, `PROG`, `DELTA`, `STOP`. Case-
      insensitive. Per-channel arg parsed but ignored
      (`CATProtocol.startScan` doesn't model it).
- [x] **CW send/stop via `send_morse` / `stop_morse`** (new
      commands). Multi-word messages survive the tokenizer via
      arg-rejoin in the parser.
- [x] **Parser tests**: 13 in `RigctldParserTests` covering
      both short (`U`/`u`/`Y`/`y`/`g`/`b`) and long
      (`set_func`/`set_ant`/`get_ant`/`scan`/`send_morse`/
      `stop_morse`) forms, plus `longName` round-trip vs. Hamlib.
- [x] **Handler tests**: 22 in `RigctldHandlerTests` driving
      every new command against a dummy-backed `RigController`.
      Cover correct Hamlib-format response (SWR ratio, watts,
      dB, volts, amps), capability gating, four-field
      `get_ant` response, scan kind mapping including STOP and
      bogus-name rejection.
- [x] **Side-by-side check with Hamlib's `rigctl -m 2`** (2026-12-01,
      Hamlib `49d0aeb`, `RigctldEmulator -r DUMMY`). Frequency, mode,
      VFO, split, PTT, RF power, S-meter, RIT, functions and power status
      round-trip. Findings: (1) `\get_lock_mode` was missing, so every
      netrigctl set_mode stalled ~8 s (`rig.c:2981`); fixed with daemon-wide
      `\set_lock_mode`/`\get_lock_mode`. (2) `\chk_vfo` always answers 1,
      while Hamlib rigctld defaults to 0 unless started with `-o`; this
      forces clients into VFO-argument mode. Tracked in Milestone 2.

**Phase 4 complete:** for each of the four verified radios, the
Hamlib command surface that maps onto SwiftRigControl's
`CATProtocol` is exposed over the rigctld bridge with byte-for-
byte format parity. Things genuinely outside scope
(`set_chan`/`get_chan`, function bits beyond break-in,
band-stacking register R/W, vfo_op compound operations)
remain `.notImplemented` and are tracked in `[Unreleased]`.

---

## Phase 5 — Architectural refinement

**Goal:** structural improvements that lock in a stable shape
for third-party consumers *before* they start depending on the
current one.

> **Re-evaluation (2026-05-23):** earlier roadmap text said
> *"defer until pain is observable — premature abstraction is
> worse than no abstraction."* That framing assumed the only
> cost of a fat protocol or a leaky escape hatch is pain to the
> library author. With stability commitments to third-party app
> developers as a hard requirement, the cost of *deferring* a
> refactor is much higher: it shifts the breakage to people who
> can't easily migrate. While the library still has only one
> external user (the project author's own apps), every
> architectural decision we postpone is a future v2-breaking
> change waiting to happen. So Phase 5 is being executed now,
> in full, before any v1.1-stable release.

### 5.1 Capability traits

`CATProtocol` carried ~40 methods, most defaulted to
`throw unsupportedOperation`. Split along feature seams so each
concrete protocol's conformance list is its capability contract:

- [x] **`CATProtocol` slimmed to the universal core**
      (`transport`/`capabilities` + frequency, mode, PTT, VFO,
      connect/disconnect). All other methods moved out; every
      default-throw extension deleted.
- [x] **21 new trait protocols** in
      `Sources/RigControl/Core/CATProtocolTraits.swift`, each
      `Supports<Feature>`-named: `SupportsPower`,
      `SupportsSplit`, `SupportsSignalStrength`, `SupportsRIT`,
      `SupportsXIT`, `SupportsAGC`, `SupportsNoiseBlanker`,
      `SupportsNoiseReduction`, `SupportsIFFilter`,
      `SupportsAFGain`, `SupportsRFGain`, `SupportsSquelch`,
      `SupportsPreamp`, `SupportsAttenuator`,
      `SupportsRemotePowerState`, `SupportsMemoryChannels`,
      `SupportsTXMeters`, `SupportsCWKeyer`, `SupportsSendCW`,
      `SupportsScanning`, `SupportsAntenna`. Each refines
      `CATProtocol`.
- [x] **Every concrete protocol declares its trait list:**
      `IcomCIVProtocol`/`DummyCATProtocol` claim all 21;
      `YaesuCATProtocol`/`KenwoodProtocol` claim 16 (power,
      split, SS, RIT, XIT, AGC, NB, NR, IF, AF, RF, squelch,
      preamp, attenuator, power-state, memory);
      `ElecraftProtocol` adds `SupportsAntenna`; `THD72Protocol`
      claims power/split/SS (handheld); `TenTecOrionProtocol`
      claims split + SS; `TenTecLegacyProtocol` claims SS only
      (no split in the legacy protocol).
- [x] **`RigController` dispatches via `as? any SupportsX`**
      using a new `requireTrait(_:named:)` helper. Error strings
      match the old default-throw extensions verbatim — apps
      catching `RigError.unsupportedOperation` and matching on
      strings see no change.
- [x] **Migration verified mechanical.** All 350 existing tests
      pass without modification; DocC builds clean with the new
      trait surface added to the catalog.

### 5.2 Typed extension access

- [x] **New `VendorExtensions` enum** with one case per supported
      vendor protocol, each carrying the concrete actor:
      `.icom(IcomCIVProtocol)`, `.elecraft(ElecraftProtocol)`,
      `.yaesu(YaesuCATProtocol)`, `.kenwood(KenwoodProtocol)`,
      `.thd72(THD72Protocol)`, `.tentecOrion(TenTecOrionProtocol)`,
      `.tentecLegacy(TenTecLegacyProtocol)`,
      `.dummy(DummyCATProtocol)`, plus
      `.unknown(any CATProtocol)` for forward compatibility.
- [x] **`RigController.vendorExtensions: VendorExtensions`**
      replaces the stringly-typed `as?` cast. Pattern-match the
      enum to reach the vendor's protocol actor:
      `if case .icom(let icom) = await rig.vendorExtensions { ... }`.
      The compiler enforces exhaustiveness — when a new vendor
      gets added, every call site is told to handle the new case.
- [x] **`RigController.protocol` renamed to `RigController.rawProtocol`**
      with a strengthened doc-comment that it's an explicit escape
      hatch for cases the vendor-extension enum doesn't cover
      (hardware validators, custom simulators, debugging). The doc
      explicitly notes that anything reached through `rawProtocol`
      is unversioned and may change between releases without a
      deprecation cycle.
- [x] **No curated `IcomExtensions` / `ElecraftExtensions` facades
      ship in this phase.** The roadmap originally called for them;
      design-discussion conclusion was that hand-curating a subset
      of the ~30 Icom-specific methods would commit us to a
      forever contract we don't have enough data to design well
      yet. The whole concrete protocol actor is accessible through
      the `.icom(let icom)` case, which is the same level of
      access apps had before — just typed.
- [x] **Bulk rename of every internal call site** from
      `rig.protocol` to `rig.rawProtocol` across Tests, Tools, and
      Examples (50+ call sites). The new `vendorExtensions`
      pattern is demonstrated in the updated `RigController` and
      `IFFilter` doc comments.
- [x] **6 new tests** in `VendorExtensionsTests`: enum-case
      dispatch for dummy / Icom / Elecraft radios, `rawProtocol`
      returns the same actor on repeated reads, vendorExtensions
      and rawProtocol agree on the same actor instance,
      switch-exhaustiveness compile-time guard.

### 5.3 Eliminate the `CATProtocol.init(transport:)` requirement

- [x] **Done in Phase 1.4** (commit `6d8a954`). The
      `init(transport:)` requirement was removed from
      `CATProtocol` and the corresponding satisfying-only init
      was deleted from every conformer (Icom's was a
      `preconditionFailure`-throwing stub; others picked
      arbitrary default capabilities). Construction is now
      exclusively the job of concrete-type inits and
      `RadioDefinition.protocolFactory`. Checked off here for
      bookkeeping completeness.

---

## Phase 5.5 — Hamlib parity closure (v1.1)

**Goal:** close the three highest-impact gaps identified in the
`Documentation/HAMLIB_PARITY.md` audit before tagging v1.1.0.

### 5.5.1 Compound VFO operations

- [x] **Landed (`609eeac`).** New `SupportsVFOOperations` trait,
      `VFOOperation` enum mirroring Hamlib `RIG_OP_*`, and
      `RigController.performVFOOperation(_:)`. Wire commands for
      Icom CI-V (0x07/0x09/0x0A/0x0B/0x1C), Kenwood text
      (UP/DN/BU/BD/MC/MR/AC), Yaesu newcat (AB/SV/AM/MA/UP/DN/
      BU0/BD0/AC002), and the Kenwood-shared subset on Elecraft.

### 5.5.2 Function toggles

- [x] **Landed (`b58f6ee`).** New `SupportsFunctions` trait,
      `RigFunction` enum (21 curated bits from Hamlib's
      `RIG_FUNC_*` universe), and per-radio
      `supportedFunctions: Set<RigFunction>`. Per-radio masks
      seeded from Hamlib for the verified Icom radios.

### 5.5.3 Secondary level controls

- [x] **Landed (`de26705`).** Six new per-trait protocols:
      `SupportsMicGain`, `SupportsCompressorLevel` (level,
      distinct from on/off toggle), `SupportsMonitorGain`,
      `SupportsVOXGain`, `SupportsVOXDelay`, `SupportsIFShift`.
      PBT_IN/OUT and NOTCHF deferred to post-v1.1 patch work.

### 5.5.4 rigctld bridge coverage

- [x] **Landed (`de26705`).** New `vfo_op` command (Hamlib `G`
      and `\vfo_op`); extended `set_func`/`get_func` to map 21
      Hamlib bit names to `RigFunction`; extended
      `set_level`/`get_level` for the six secondary-level
      tokens.

### 5.5.5 Definition adds — done

- [x] **TH-D75** — `.kenwoodTHD75`. Tri-band D-STAR/APRS HT,
      reuses `KenwoodProtocol`.
- [x] **ID-31** — `.icomID31()`. Single-band UHF D-STAR HT.
- [x] **ID-51** — `.icomID51()`. Dual-band V/U D-STAR HT.
- [x] **ID-52** — `.icomID52()`. Dual-band V/U D-STAR HT
      (successor to ID-51).
- [x] **IC-92D** — `.icomIC92D()`. Dual-band D-STAR HT
      (predecessor to ID-51 family).
- [x] **IC-R30** — `.icomICR30()`. Wideband digital handheld
      receiver, 100 kHz–3.3 GHz.
- [x] **Lab599 TX-500** — `.Lab599.tx500`. Portable HF;
      introduces the `lab599` manufacturer brand tag.

### 5.5.6 TCP transport + FlexRadio family — done

- [x] **`TCPSerialTransport`** actor (Network.framework
      `NWConnection` under the hood). Conforms to
      `SerialTransport`; reusable for any radio that speaks a
      text CAT over TCP.
- [x] **`ConnectionType.tcp(host:port:)`** wired through
      `RigController.init`. The `defaultBaudRate` field is
      ignored on TCP connections.
- [x] **`.Flex.flex6000`** — Flex 6000-series via SmartSDR's
      TCP CAT bridge on port 4992. Cross-checked against
      Hamlib `kenwood/flex6xxx.c` (`RIG_MODEL_F6K`,
      `.port_type = RIG_PORT_NETWORK`).
- [x] **`.Flex.powerSDR`** — PowerSDR / FlexRadio Systems /
      Apache Labs via virtual serial CAT. Superset of Flex 6000
      caps per Hamlib `POWERSDR_*` macros.
- [x] **`.Flex.thetis`** — TAPR Thetis fork; same wire surface
      as PowerSDR.
- [x] **New `.flex` `Manufacturer` case** and `.Flex` vendor
      namespace on `RadioDefinition` / `RadioCapabilitiesDatabase`.
- [x] **15 new tests** across `TCPSerialTransportTests`
      (loopback echo server: connect, write/read, partial frames,
      timeouts, flush, refused / unroutable) and
      `FlexRadioDefinitionsTests` (caps shape, mock connect,
      brand tag).
- [ ] Hardware verification of Flex models. Definition-only;
      validators not yet written.

---

## Phase 5.7 — Kenwood TM/TH mobile + handheld protocol (v1.2)

**Goal:** ship a working ``TMD710Protocol`` so the Kenwood
TM-D710 / TM-V71 mobiles and (eventually) the rest of the
TH-handheld family share a common, correctly-implemented
CR-terminated protocol stack.

### Why this exists

Real-hardware testing on **2026-05-29** discovered that the
TM-D710 / TM-V71 definitions that shipped before v1.1.0 had
been wired to ``KenwoodProtocol`` and **could never have
worked**. The two radios were removed from the catalog in
v1.1.0 (see CHANGELOG `[1.1.0]` Removed section and the
"Removed radios" section of
``Documentation/MIGRATION_v1.1.md``) rather than ship a stub
that lies about catalog coverage.

This phase implements the proper protocol and re-adds the
definitions.

### Findings from the v1.1 hardware investigation

Connected to a Kenwood TM-D710 at the **rear PC port** at
9600 baud (the front-panel data jack on this firmware is
TNC-locked even with the TNC turned off — only the rear
PC port honors the full PC-CAT command set):

| Send                 | Receive                | Notes |
| -------------------- | ---------------------- | ----- |
| `ID;` (KenwoodProtocol default)  | *(no response)*  | Wrong terminator; KenwoodProtocol uses `;`, TM-D710 uses `\r` |
| `ID\r`               | `?\r` (unknown)        | `ID` is not a TM-D710 command at all |
| `TY\r`               | `TY K,0,3,1,0\r`       | TM-D710 model identification. **Use for discovery.** |
| `MS\r`               | `MS VA3ZTF\r`          | APRS station-callsign read |
| `FA\r`               | `?\r`                  | Wrong command — TM-D710 uses `FO`, not `FA` |
| `BC\r`               | `?\r` in front-panel mode; works on rear PC port | Band-A/B selector |

### Hamlib reference

Cross-checked against ``rigs/kenwood/tmd710.c`` in the local
shallow clone at ``~/Developer/hamlib``:

- Hamlib registers two models — ``RIG_MODEL_TMD710`` (TM-D710 /
  TM-D710G/A) and ``RIG_MODEL_TMV71`` (TM-V71 / TM-V71A) —
  sharing the same `tmd710_priv_caps`.
- Both use ``.cmdtrm = EOM_TH`` — i.e. `'\r'` (CR), not the
  `';'` we send.
- ``serial_rate_min = 9600``, ``serial_rate_max = 57600``.
  The PC-port baud rate is a menu setting on the radio
  (Menu 528 on the TM-D710G firmware we tested at). Real
  radio was at 9600.
- Hamlib's ``tmd710_open`` calls ``BC`` (band query) first
  rather than the usual Kenwood ``ID``.
- Command surface in `tmd710.c`: ``BC``, ``FO``, ``MR``,
  ``MS``, ``BY``, ``TY``, ``VMC``, ``MU`` (memory channel
  control), ``DCL``/``DCD`` (squelch state). Frequency is
  packed in the ``FO`` response string in a layout similar
  to (but not identical to) the TH-D72's ``FO`` format.

### Implementation plan

Status 2026-12-01 (Milestone 0 review): delivered as the shared
`TMFamilyCAT` actor (Hamlib `tmd710.c`) rather than a dedicated
`TMD710Protocol`. Items below are checked against the code.

- [x] **Protocol actor**: `TMFamilyCAT` under `Protocols/Kenwood/`,
      CR-terminated, transaction-protected.
- [x] **Baud**: factory default 57600 matches Hamlib's
      `serial_rate_max` with hardware handshake (`tmd710.c:267-272`);
      9600–57600 reachable via `ConnectionType.serial(path:baudRate:)`.
- [x] **Frequency and mode via `FO`** packed 13-field record, with
      unrelated fields preserved on write; MockTransport tests.
- [x] **PTT via `TX` / `RX`**.
- [x] **Factories** `RadioDefinition.Kenwood.tmD710` / `.tmV71`.
- [x] **Discovery**: `RadioIdentifyProbe` now matches `ID TM-D710` /
      `ID TM-V71` (and TH-F6/TH-F7) from Hamlib's
      `kenwood_id_string_list` (`kenwood.c:127-138`), rejecting other models.
- [x] **CHANGELOG** entries shipped with the TM family work.
- [x] **Band selection via `BC`** — Hamlib `tmd710_set_vfo`/`get_vfo`
      use `BC c,p` (`tmd710.c:685-697, 1995, 2037`); `TMFamilyCAT.selectVFO`
      is currently a silent no-op. Tracked in completion-plan Milestone 2. Already done since v1.4.1: `selectVFO` sends `VM n,0` + `BC n,n` and `currentVFO` reads `BC`; Hamlib's MEM report from `VM` has no `VFO` case here. Checked 2026-12-25 wave 4.
- [ ] **Hardware verification** on the TM-D710 (opportunistic; see
      the completion plan's hardware track).

### Stretch — generalize to a "Kenwood handheld/mobile
     family" protocol that backs TH-D75 and TM-V71 too

The TH-D74, TH-D75, TM-D710, and TM-V71 share enough of the
CR-terminated command surface that there's a real case for
hoisting common framing/ID/PTT into a shared base. Defer
until at least two of these have working concrete impls.

---

## Phase 5.8 — Post-audit follow-ups (v1.2)

**Goal:** deliver the Tier 3 findings from the 2026-07-15
Hamlib parity audit that don't belong in a patch release
because they change the public API or add new behaviour rather
than fix a bug. Every item here has a specific Hamlib
reference; see the CHANGELOG entries for v1.1.2 for the audit
provenance.

### 5.8.1 K2 hardware re-verification at 8-N-2

v1.1.2 switched the K2 from 8-N-1 to 8-N-2 per Hamlib
`k2.c:130-134`. The K2 was previously hardware-verified at
8-N-1 (worked because the K2's ATmega UART is tolerant of
either stop-bit count). Before we can keep the
`verificationStatus: .hardware` claim on the K2, we need to run
`Tools/SwiftRigControlTools/HardwareValidation/K2Validator/`
against a real K2 at the new profile and confirm frequency,
mode, and PTT round-trips still pass.

### 5.8.2 K2 extended-power probing (`K22;`)

Hamlib `k2.c` sends `K2` during open to detect firmware level,
then optionally enables `K22;` extended mode to unlock
higher-resolution power reporting on QRO K2s. SwiftRigControl
does not probe. Adding this requires a small amount of state on
`ElecraftProtocol` (a `k2ExtendedMode` flag set during
`connect()`), plus branch logic in `getPower()` / `setPower()`.
Deferred because it is a feature addition, not a bug fix.

### 5.8.3 Baud-rate range API on `RadioDefinition`

Several radios (TS-870S: 1200-57600, TS-570D/S: 1200-57600,
TS-850S: 300-4800) support a range of baud rates but
SwiftRigControl currently exposes only `defaultBaudRate: Int`.
Proposal: add `baudRateRange: ClosedRange<Int>?` — nil means
"use `defaultBaudRate` only." `ConnectionType.serial(path:
baudRate:)` already accepts an override, so this is purely a
metadata / capability-reporting change. Additive API, no
runtime behaviour change for existing callers.

### 5.8.4 Kenwood per-radio PTT variants

Hamlib exposes `RIG_PTT_ON_MIC` (→ `TX0;`) and `RIG_PTT_ON_DATA`
(→ `TX1;`) as distinct PTT modes. SwiftRigControl's
`setPTT(Bool)` maps only to bare `TX;` / `RX;` after v1.1.2.
For operators who need to force mic-port PTT (e.g. driving a
foot switch through mic input) or data-port PTT (rear jack for
digital modes), a `setPTTVia(PTTSource)` variant would surface
Hamlib's full capability. Skip until an app actually needs it.

### 5.8.5 Kenwood mode-table completeness per model

The Kenwood shared mode table (1-9) is not uniform across
models — TS-990S, TS-590SG, TS-2000, and TH-D74 each accept
slightly different subsets. Currently the shared
`kenwoodCodeToMode` / `modeToKenwoodCode` accept all nine codes
regardless of radio. This isn't a bug (unsupported codes throw
at the wire level anyway), but a cleaner design would gate
per-radio in `RigCapabilities.supportedModes`. Low priority.

**Largely done in v1.2.18:** `KenwoodModeCommandStyle` gives each
radio its own mode table, and `KenwoodModeStyleTests` fails if a radio
advertises a mode its style can't set. What remains is trimming the
legacy `.standard` radios' tables per model.

### 5.8.6 Ten-Tec hardware validators

The Ten-Tec factories (`RadioDefinition.TenTec.orion` /
`.orionII` / `.eagle` / `.jupiter` / `.pegasus`) shipped in
v1.1.2 as `verificationStatus: .definition`. Any of them can be
promoted to `.hardware` by running the appropriate validator
under `Tools/SwiftRigControlTools/HardwareValidation/`. The
Jupiter/Pegasus tuning-factor encoding is the most important to
verify since it was rewritten from scratch in v1.1.2 and has
not touched a real radio yet.

---

## Phase 5.9 — Hamlib upstream review 2026-10 (v1.2.17 → v1.2.18)

Source: `Documentation/HAMLIB_TRIAGE_2026-10.md` (Hamlib
`0839c031` → `7a556db`). That document's "Remaining work" section is
the ranked backlog; this section tracks status.

### 5.9.1 Shipped in v1.2.17 (mock-tested; no hardware verification)

- [x] rigctld canonical decimal parsing — netrigctl's
      `F 14074000.000000` accepted; non-finite values can't trap.
- [x] FT-817 family DATA-USB/LSB → DIG `0x0A` (was FM packet `0x0C`).
- [x] Icom unified AGC uses per-model Hamlib `agc_levels` bytes.
- [x] Xiegu G90 default CI-V `0x88` (Hamlib `5ac54e5b`).

### 5.9.2 Shipped in v1.2.18 (mock-tested; no hardware verification)

- [x] Kenwood set-command verification with `ID;`
      (`kenwood.c:427-443`) and per-radio DATA-mode commands
      (jjones9527/SwiftRigControl#30).
- [x] FT-100 → `YaesuFT100CAT`, FT-920 → `YaesuFT1000MPCAT(.ft920)`,
      both 4800 baud (jjones9527/SwiftRigControl#31).
- [x] `TIOCEXCL` exclusive serial open, Hamlib `4b39d3cd`
      (jjones9527/SwiftRigControl#32).

### 5.9.3 v1.2.19 — bug-class fixes, mock-testable (shipped 2026-10-08)

In priority order:

- [x] **Icom DATA-mode wire and readback** (done for v1.2.19; started
      as the `5ec5e6d2` fallback item, whose premise was wrong — Hamlib
      never falls back on the IC-7300, `x25x26_always = 1`). Found and
      fixed instead: the `0x26` frame lacked its VFO byte; IC-7300 / MK2
      voice modes went through `0x06` and couldn't clear DATA; `getMode`
      never read the DATA flag on any Icom; the IC-7700 was sent `0x26`;
      ~20 radios without DATA modes were sent `0x1A 0x06`. Added a NAK
      fallback anyway, an `.ic7300MK2` command set and the MK2 `1A 05`
      menu-number table (#19).
- [x] **Yaesu newcat set commands** (done for v1.2.19; grew out of the
      `635d11fe` `AC` reject-drain item). Every set waited for an echo
      newcat radios never send; now `FA`/`FB`/`TX`/`MD`/`ST` are
      write-only and the rest are verified with `ID;` (`AI;` on the
      FTDX-9000), as Hamlib `newcat_set_cmd` does; `AC` is drained, not
      resent. Also `getRIT` no longer sends `RC;` (clarifier clear).
- [x] **Elecraft K3/K4/KX set path** (done for v1.2.19). Same class of
      bug: sets required an echo. Now verified with `ID;` like Hamlib
      `kenwood_transaction`. K2 path left as hardware-validated
      (write + 100 ms); moving it to `ID;` waits on 5.8.1.
- [x] **Elecraft reply validation** (v1.2.20) — `FT` / `TQ` / `RT` /
      `XT` replies must be exactly `<cmd>0` or `<cmd>1`, as Hamlib
      `parse_binary_response` (`900c4d3`, `ffe227a3`; carried over from
      jjones9527/SwiftRigControl#17). We never send `SW` or `TM`, and
      `FR` is set-only here, so those parts don't apply.
- [x] **Yaesu newcat monitor wire format** (v1.2.20, found via
      Hamlib #2170) — monitor gain now `ML1` + 3 digits (`ML` on the
      FTDX-9000) instead of `ML0`; monitor on/off now `ML0001` /
      `ML0000` instead of `ML01` / `ML00` (`newcat.c:4879`, `6254`).
- [x] **G90 RFPOWER malformed-BCD clamp** (v1.2.20, `b61dd14d`) —
      power readback clamped to the 0-255 scale for every Icom-family
      radio.

### 5.9.4 Waiting on hardware or field reports

The Icom and K2 items have a ready-made check:
`Documentation/HARDWARE_CHECK_v1.2.19.md` (`IcomReleaseValidator`).

- [x] v1.2.19 DATA-mode set / readback on IC-7100 / IC-7600 / IC-9700
      (verified radios; highest priority). Benched 2026-12-24, see
      RADIO_VERIFICATION_STATUS: DATA mode passed on the IC-7100 and IC-9700 through the bridge and on
      all three through `IcomReleaseValidator`.
  - [x] IC-7600: PSK, PSK-R and PKTUSB set and read back through the bridge,
        passband compared with Hamlib (v1.5.0 bench step 2.4, 2026-12-09/10;
        `RADIO_VERIFICATION_STATUS.md`).
  - [x] IC-7100: DATA mode passed on the v1.6.0 bench, 2026-12-24 (PKTUSB
        3000, then USB 2400; `IcomReleaseValidator` 16 of 16).
  - [x] IC-9700: DATA mode passed on 144.200 on 2026-12-24 (PKTUSB 3000, then
        USB), with the radio in a voice mode first; the validator's DATA
        groups pass.
- [x] AGC on IC-7100 / IC-7600 / IC-9700 (v1.2.17). Read 2, 5, 3 on all three on 2026-12-24; the IC-9700 holds AGC at FAST in FM, so run it in USB.
- [ ] DATA-USB on FT-817 / FT-857 (v1.2.17).
- [ ] Any Kenwood / Flex / Lab599 report against v1.2.18 — set-command
      verification touches every set on 22 radios.
- [ ] FT-100 / FT-920 (v1.2.18).
- [ ] FT-817/857 DIG sideband EEPROM write (`65ce74ca`) — opt-in only,
      and only with a volunteer who has the radio (EEPROM wear risk).

- [x] **Yaesu newcat power on/off** (v1.2.19): `PS0` write-only, `PS1`
      wake + poll `FA`, per Hamlib `newcat_set_powerstat`.

### 5.9.5 Low-priority audits

- [x] TH-D75 dedicated-backend diff (`07d6a7ff`). Done 2026-12-25 wave 4 (source level): PTT sends `TX` / `RX` with no `BC 0`, `setFrequency` rounds to the tuning step. TH-D72(A) bytes unchanged. Needs a radio.
- [x] Icom table-bounds audit (`b9b9723`) and rigctld parser
      hardening review (`c0adbb2`), v1.2.20. `b9b9723` is the Icom
      tuning-step table, which we don't implement (only the `0x10`
      constant exists). `c0adbb2` found a real gap: `LineBuffer` had no
      limit; lines are now capped at 4096 bytes. Parser tests cover
      raw-hex, `send_raw`, NUL and oversized numbers.
- [x] IC-7300MK2 `1A 05` renumbering (jjones9527/SwiftRigControl#19):
      per-model menu-number table and test added in v1.2.19. The official
      CI-V guide confirms DATA MOD as `00 85` on the MK2 (`00 67` on the
      original IC-7300); both are now covered by tests.
- [x] **IC-F8101 needs its own commands** (done for v1.2.19, `ICF8101CommandSet`). Hamlib drives it with
      `1A 35` / `1A 36` / `1A 34` for frequency and mode
      (`icf8101.c:39-130`), not `0x05` / `0x06`. Definition-only today.
- [x] **Native D-STAR DV mode** (v1.3.0). `Mode.dstar` maps to Icom
      CI-V `0x17`, Kenwood TH-D74/75 mode index `1`/readback `7`, and
      rigctld `D-STAR`. Applicable transceivers and the IC-R30/IC-R8600
      receivers advertise native DV instead of DATA stand-ins. Rich
      callsign, routing, message, GPS, and status operations remain a
      separate feature-trait item.

---

## Phase 5.10 — Hamlib audit 2026-10-19 and new radios (v1.3.0)

Source: `Documentation/HAMLIB_AUDIT_2026-10-19.md` (all 126 mapped
radios against Hamlib `06335264`). Shipped in
jjones9527/SwiftRigControl#46–#51.

### 5.10.1 Shipped in v1.3.0 (mock-tested; no hardware verification)

- [x] Xiegu G90 RIT: set-only `21 00`, `getRIT` unsupported (Hamlib
      `aff6e940`).
- [x] FTX-1 RIT/XIT on the `CF` command family; full FTX-1 mode table
      (DATA-FM, AM-N, C4FM, DATA-FM-N, WFM receive).
- [x] FT-1000MP / MARK-V / MARK-V Field / FT-920: both-VFO status,
      split, RIT/XIT, S-meter and meters; RF-power and signal-strength
      claims Hamlib doesn't back removed; per-variant power (100 / 200 W).
- [x] FT-847 satellite `0x17` / `0x27` opcodes, split, S-meter / ALC.
- [x] FT-857 family 4800-baud default; TH-D74/D75 `MD band,mode`;
      TM-V71 / TH-F6A / TH-F7E 8-N-1.
- [x] Icom catalog invariants (IC-7000 DATA removed, ID-31/ID-51 AM).
- [x] Native D-STAR (`Mode.dstar`) across Icom, TH-D74/D75 and rigctld.
- [x] New radios: Flex SmartSDR slices A–H (native API), QRP Labs QMX,
      Hamgeek uSDX, Icom ID-52A/E PLUS.
- [x] Hamlib watcher tracks the whole `rigs/yaesu/ftx1` directory.

### 5.10.2 Hardware and field checks (from the audit's priority list)

- [ ] FTX-1 CW messages (`KM5` / `KY`).
- [ ] FT-857 / 857D start-up at the factory 4800 baud.
- [ ] TH-D75 frequency, mode and flow control. Source-level diff done 2026-12-25 wave 4 (PTT, step rounding); flow control matches Hamlib (none); still needs a radio.
- [ ] Field reports for QMX, QCX/QDX, uSDX and SmartSDR slices.
- [ ] `HARDWARE_CHECK_v1.2.19.md` on IC-7100 / IC-7600 / IC-9700 / K2
      (still outstanding from v1.2.20).
  - [x] Part 1 on the Icoms, benched 2026-12-24, see RADIO_VERIFICATION_STATUS:
        `IcomReleaseValidator` passed on all three (16 of 16 and 15 of 15 on the
        IC-7100 and IC-7600; the IC-9700 DATA, exclusive-port and power-state
        groups, AGC re-run in USB), covering DATA modes, AGC, exclusive access
        and the power-state probe. The bridge `F`, `f`, `M`, `m` steps of Part 2
        passed on the IC-7100 and IC-9700.
  - [ ] Not covered: the prompted front-panel DATA readback, the PTT cycles
        with transceive on (PTT was checked a different way), and Part 3, the
        K2 at 8-N-2 (the bench K2's adapter only works at one stop bit, so the
        K2 ran at 8-N-1).

### 5.10.3 Shipped in v1.3.1 (mock-tested)

- [x] Yaesu newcat `MD` table matches Hamlib `newcat_mode_conv[]`
      (DATA-U `C`, RTTY-U `9`, DATA-FM `A`, FM-N `B`); `getMode`
      parses `A`–`F`.
- [x] Elecraft K3 / K3S / K4 / KX2 / KX3 DATA and RTTY via `MD` + `DT`;
      K2 own table (`MD9` = DATA-USB, `MD6` = DATA-LSB).
- [x] DATA-mode check of Kenwood, Icom / Xiegu, Yaesu binary CAT and
      Ten-Tec against Hamlib `7bbde19`: no changes needed.
- [ ] Hardware: FT-710 `setMode(.dataUSB)` shows DATA-U; K2 DATA-USB on
      the K2 hardware validator, checked on the radio's display rather
      than by reading the mode back.
- [x] `ElecraftProtocol.isK2` (max power ≤ 15 W) also matched the KX2
      and KX3. Replaced by an explicit `ElecraftProtocol.Family`; the
      K3-family AGC (`GT000/002/004`), S-meter (`SM`), attenuator
      readback (`RA01` = 10 dB) and power (watts) now follow Hamlib
      `k3.c` (CHANGELOG `[1.4.0]`).
- [ ] Hardware: KX2 / KX3 / K3 AGC, S-meter and attenuator after the
      family fix.
- [x] KX2/KX3 AF/RF scales use RG 190–250 and AG 0–60.
      Microphone gain now exposes MG 0–80 (K3/K3S: 0–60) through
      the library and rigctld. K4 MG 0–80 follows its native reference.
      1,658 tests passed, 57 skipped.
- [ ] Hardware: K3/K3S/K4/KX2/KX3 microphone gain and readback.
- [x] Elecraft compressor level via CP: K3/K3S/KX 0–40, K4 0–30,
      exposed as public 0–100 and rigctld COMP. 1,672 tests passed,
      57 skipped.
- [ ] Hardware: Elecraft compressor level and readback.
- [x] K3/K3S/KX2/KX3/K4 monitor gain via ML 0–60 for the current
      mode, exposed as public 0–100 and rigctld MONITOR_GAIN.
      1,685 tests passed, 57 skipped.
- [ ] Hardware: Elecraft monitor gain, including K4 compatibility form.
- [x] K4 attenuation corrected against Elecraft Programmer's Reference
      D5: RAnnm, 0–21 dB in 3 dB steps plus enable. Hamlib's 5/10/15 dB
      table and K3 parser conflict with this documented native format.
      Main receiver only; 1,617 tests passed, 57 skipped.
- [ ] Hardware: K4 attenuation read/write and disabled-state behavior.
- [x] K4 native AF/RF gain: AG 0–60 and RG -60–0 dB, retaining the
      public 0–255 scale. Strict readback validation; 1,632 tests passed,
      57 skipped. Source: Elecraft K4 Programmer's Reference D5.
- [ ] Hardware: K4 native AF/RF gain commands and readback.
- [x] K4 squelch uses documented SQ 0–40 range with strict reply
      validation. 1,644 tests passed, 57 skipped.
- [ ] Hardware: K4 squelch scale and readback.
- [x] K4 NR level/state format, preserving stored level when disabling
      and enable state during independent level changes. Rigctld NR
      reads the stored fraction even while off. 1,697 tests passed,
      57 skipped.
- [ ] Hardware: K4 NR commands, state preservation and readback.
- [x] K4 NB explicit levels 0–15 and full state readback; short on/off
      commands preserve stored level. 1,710 tests passed, 57 skipped.
- [ ] Hardware: K4 NB level/state and legacy reply compatibility.
- [x] K4 preamp stage/enable commands and readback, including disabled
      stored stages and legacy replies. 1,724 tests passed, 57 skipped.
- [ ] Hardware: K4 preamp formats and band-dependent stage availability.
- [x] K4 AGC readback handles native, K3-compatible and K2-extended
      formats, including the enable digit. 1,743 tests passed, 57 skipped.
- [ ] Hardware: K4 AGC readback across protocol modes.
- [x] K4 APF state and bandwidth preservation using APmb.
      1,759 tests passed, 57 skipped.
- [ ] Hardware: K4 APF state and bandwidth retention in CW mode.
- [x] K4 VOX mode-group commands and strict readback, with protocol
      and rigctld coverage. 1,773 tests passed, 57 skipped.
- [ ] Hardware: K4 VOX query and toggles in CW/direct data, voice,
      and AF data modes.
- [x] K3-family standard `SM` calibration uses Hamlib K3_SM_CAL,
      including endpoint clamping, and calibrated rigctld STRENGTH.
      1,574 tests passed, 57 skipped.
- [x] K3/K3S MCU firmware 4.37+ high-resolution `SMH`: lazy RVM
      detection, per-connection cache and K3_SMH_CAL calibration.
      1,594 tests passed, 57 skipped.
- [ ] Hardware: K3/K3S RVM detection and SMH calibration.
- [ ] Validate high-resolution meter availability and firmware thresholds
      separately for K4 / KX2 / KX3 before extending SMH selection.
- [ ] Hardware: K3 / K3S / K4 / KX2 / KX3 standard SM calibration.

### 5.10.4 Shipped in v1.4.0 (mock-tested)

- [x] FTX-1 VFO-qualified clarifier: `setRIT/getRIT/setXIT/getXIT(vfo:)`
      on `YaesuCATProtocol` drive Main (`CF0`) and Sub (`CF1`)
      independently.
- [ ] Hardware check of FTX-1 Sub-side clarifier.
- [x] Hamlib review `06335264` → `075b78c` (2026-10-26): rigctld client
      cap (`2870074`, `RigControlServer.maxClients`, default 32) and
      SmartSDR empty status values (`780da9c`) ported; the rest already
      matched or don't apply (CHANGELOG `[1.4.0]`).
- [x] SmartSDR UDP discovery (`FlexRadioDiscovery`), see 6.4.
- [ ] Field check of `FlexRadioDiscovery` against a real FLEX-6000 /
      8000 / Aurora.
- [x] `setIFFilter(_:vfo:)` / `getIFFilter(vfo:)` so the FTX-1 Sub
      receiver's width can be set (`SH1…`, Hamlib `dcd9013`); also the
      receiver digit on FTDX-101/FT-891 (completion-plan Milestone 1).
- [x] Hamlib differential audit harness (`Scripts/hamlib-diff-audit.py`,
      `hamlib-set-matrix.py`, `HamlibDiffClient`), first run on 19 Tier 1
      radios. Fixes from it: Icom level-reply crash, rigctld level units
      and RIT/XIT, Yaesu newcat AGC / ATT / NB / NR / squelch / S-meter,
      FT-710 `CF` clarifier, Elecraft per-family level scales, Kenwood
      per-model `KenwoodLevelProfile` (CHANGELOG `[1.4.0]`).
- [ ] Hardware: Yaesu newcat S-meter (`SM0` + calibration) and NB/NR off
      on an FT-991A / FT-710; Kenwood AGC on a TS-590SG / TS-890S.
- [x] Hamlib review `075b78c` → `91e7b97` (2026-10-30): nothing to port
      (CHANGELOG `[1.4.0]`).
- [x] RF power units: CI-V `L RFPOWER` is `fraction × 255` on every
      Icom / Xiegu (200 W Icoms used to key full power at 0.5);
      `powerUnits` follows the protocol; Kenwood / Yaesu newcat `PC` in
      watts. Checked against Hamlib with `Scripts/hamlib-set-matrix.py`.
- [x] Hardware: `setPower` / `L RFPOWER` on IC-7100 / IC-7600 / IC-9700
      (100 W, wire unchanged); benched 2026-12-24, see RADIO_VERIFICATION_STATUS
      (`powerControl` exact, `L RFPOWER 0.5` reads `0.501961`).
- [ ] Hardware: `setPower` / `L RFPOWER` on any non-100 W radio a tester has
      (not covered by the bench).
- [ ] Icom set-frame differences found by the same run (IC-7100,
      IC-7300/MK2, IC-705, IC-7600, IC-7610, IC-9700, G90):
  - [x] `L KEYSPD` / `L CWPITCH` return `RPRT -11` on IC-7300/MK2,
        IC-705, IC-7610 and G90; Hamlib sends `14 0C` / `14 09`.
        (Fixed by the capability sync.)
  - [x] `L NR` sends NR-on before the level, and rounds 0.5 to 128
        (Hamlib: level only, 127). Fixed with the level-only
        `SupportsNoiseReductionLevel` on Icom, Yaesu newcat and Kenwood;
        IC-R75 0-240 scale.
  - [x] IC-7610 `L PREAMP 20` fails; Hamlib sends `16 02 02`.
        (Fixed: `preampLevels` `[12, 20]`.)
  - [ ] G90 functions and levels: the [G90 manual CI-V table](https://radioddity.s3.amazonaws.com/Xiegu_G90_User_Manual_V4.34_20241023.pdf) lists MICGAIN `14 0B` read/write despite its absence from Hamlib's `G90_LEVELS`; retain it pending hardware feedback. NR and compressor levels are not listed and are rejected before sending. Continue auditing other claims and firmware variants.
- [x] KX2 / KX3 power in the extended `PCnnnx` form (0.1 W steps up to
      15 W, `k3.c:2023-2027`). Hamlib sends it because its open turns on
      K22 (`elecraft.c:190-197`); we don't, so `PCnnn` whole watts is
      right for us. `getPower` now reads `PCnnnx` replies from a radio
      left in K22 mode.
- [x] Optional: send `K22;` at connect (and restore the old level on
      disconnect, `elecraft.c:405`) for 0.1 W power on the KX2 / KX3.
      Needs a fractional-watt `setPower` and a K2 hardware re-check. Already done: K3/K3S/KX2/KX3 save the K2 level, send `K22;` and restore it on disconnect; K2 unchanged; K4 skipped. Checked 2026-12-25 wave 4.
- [x] FTX-1 power uses `PC1nnn` / `PC2nnn` by head type in Hamlib
      (`ftx1_audio.c:332-393`); ours sent `PCnnn`. Fixed; head read from
      `PC;` before each set.
- [x] FTX-1 rigctld RFPOWER reads and writes use the attached head's
      maximum (10 W field, 100 W SPA-1), including fractional field-head
      watts. Shipped in v1.4.1; mock-tested.
- [ ] Hardware: FTX-1 power on a field head and with the SPA-1.
      Battery operation still uses the 12 V field-head scale; no
      power-changing probe is performed to detect the 6 W battery limit.
- [x] truSDX (Hamlib `trusdx.c`, `14c618f`) added 2026-12-07; definition-only,
      for v1.5.0 (`Documentation/HAMLIB_TRUSDX_DIFF_2026-12-07.md`).
- [x] Hamlib capability coverage measured for all 129 serial radios
      (`Documentation/HAMLIB_COVERAGE_2026-10-30.md`): 49% at first.
- [x] Icom / Xiegu capability records synced from Hamlib caps and every
      new command byte-checked (49% → 77%); VSC, dual watch, IC-910H
      satellite mode and Main/Sub CPY bytes fixed; rigctld PREAMP, mode
      aliases, U RIT/XIT, send_morse CW check. Catalog 49% → 64%.
- [ ] Hardware: IC-7600 CPY (`07 B1`) and dual watch (`07 C1`);
      `L PREAMP 10` / `16` on the IC-7600.
- [x] Review the over-claims in the coverage report: RIT on 40 and XIT
      on 41 Icom / Xiegu records and IC-7760 `scope` removed
      (`hamlib-caps-sync.py --allow-removals`). The IC-92D functions and
      the IC-706 PREAMP no longer show up as over-claims.
- [ ] Hardware: IC-7100 RIT / XIT / `scope` and IC-9700 XIT. Hamlib
      doesn't list them; kept because the radios are hardware-verified.
- [ ] Per-radio level gating (`RigCapabilities.supportedLevels`): G90 NR
      and compressor level are now rejected before sending; MICGAIN is
      documented by the G90 manual and remains enabled. Audit remaining
      Icom level and preamp claims against the exact model's manual and
      firmware; do not assume an absent Hamlib capability is conclusive.
      Original IC-706 preamp CAT now rejects before writing: its [manual](https://www.radiomanual.info/schemi/ICOM_HF/IC-706_user.pdf)
      lists no `16 02` command. The [IC-706MKIIG manual](https://ftp.nagano.cz/doc/rig/icom/ic706/ic706mkiig_manual.pdf)
      lists it, so that model retains support. Hardware feedback pending. Wave 4: remaining work is an Icom manual audit; no new evidence.
- [x] Same sync for Yaesu newcat, Kenwood and Elecraft, byte-checked on
      the Hamlib simulators: functions / VFO ops / preamp lists, new CW
      keyer and CW text on all three, Yaesu TX meters; wrong-byte fixes
      (Yaesu MN / COMP / LOCK / tune / CPY, Kenwood tuner and lock,
      PowerSDR ZZ VOX and tuner). Catalog 63.8% → 71.9%.
- [x] K4 and TS-590S/SG TX meters (2026-11-13): K4 `PO` power and
      `TM` SWR / ALC; TS-590 `RM;` triple and `SM0` power with an IF
      TX-status check. Library and rigctld, mock-tested only.
- [x] K3/K3S TX meters (2026-11-14): TM / BG power and ALC with
      RX/TX and selected-meter validation, PC power-range scaling, and
      SW SWR. Library and rigctld; 1,438 tests passed, 57 hardware tests
      skipped. Hardware validation pending.
- [x] TS-480HX/SAT and TS-2000 TX meters (2026-11-14): per-model RM
      replies, SWR tables, ALC / compression scales and normalized SM0
      power gated by IF TX status. No watts calibration is claimed:
      library watts is nil; rigctld RFPOWER_METER_WATTS returns ENAVAIL.
      TS-2000 power targets the main receiver; VFO-C metering is not
      exposed by the current meter API. 1,467 tests passed, 57 skipped.
- [ ] Hardware: TS-480HX/SAT and TS-2000 TX meters.
- [x] TS-890S / TS-990S meters (2026-11-14): TS-890S watts, SWR, ALC,
      compression, voltage and current; TS-990S SWR only, as Hamlib
      advertises. RM enables the requested meter and drains through an ID
      boundary. TS-890S power checks IF / EX00011 / SM and exposes only
      watts through rigctld. 1,498 tests passed, 57 skipped.
- [ ] Hardware: TS-890S / TS-990S meter reads and RM enable behavior.
- [x] KX2 / KX3 RF power and SWR: TQ/BG normalized power, PO watts
      with OM amplifier scaling, and SW ratio. ALC remains unavailable.
- [ ] Hardware: KX2 / KX3 meter reads, including KXPA100 scaling.
- [x] PowerSDR / Thetis TX meters: ZZTX-gated ZZRM5 power (watts and
      watts / 100), ZZRM8 SWR retained in RX or on meter timeout.
      Invalid replies remain errors. 1,545 tests passed, 57 skipped.
- [ ] Hardware: PowerSDR / Thetis TX meters and SWR retention.
- [x] Flex TX meter capability audit: removed PiHPSDR power/compression
      meter flags (control levels only); enabled SDR-Console's registered
      TS-2000 meter implementation. Flex 6000 CAT and native SmartSDR
      have no TX meter levels in their Hamlib capability masks.
      1,550 tests passed, 57 skipped.
- [ ] Hardware: SDR-Console selected RM meter and normalized SM0 power.
- [x] Hamlib review through `1b3fb4a6a` (2026-11-13): G90 SWR BCD
      validation ported; K4 power uses the corrected single-query PO
      path. Yaesu NA and C daemon descriptor fixes have no direct port.
- [ ] Hardware: G90 SWR validation; K4 and TS-590S/SG TX meters.
- [x] FTDX-3000/5000 SWR on `RM2` when the tuner is on (Hamlib reads the
      tuner and meter selection first).
- [ ] Hardware: Kenwood tuner on/off (`AC110` / `AC100`) on a TS-590SG or
      TS-890S; a Yaesu meter read and CW text on an FT-991A or FT-710.
- [x] Yaesu newcat split on the radios without `ST` (FT TX VFO,
      `newcat.c:2770-2950`) and the FT-891's own `ST` split.
- [ ] Hardware: split on an FT-991A / FT-891 from WSJT-X.
- [x] Hamlib review `91e7b97` → `9199f8a` (2026-11-05): select memory
      scan `0E 23`, IC-7760 caps / AGC / VOX delay, Elecraft VFO B mode
      (`MD$` / `DT$`), Icom VOX delay was VOX gain. Watch workflow keeps
      its watermark in the digest issue (main is protected).
- [x] Split mode (`X` / `x`) on radios whose mode command cannot address
      VFO B: Kenwood switches receive with `FR`/`CB` and Yaesu with `VS`
      (only where `newcat.c:595` lists it), restoring the original receive
      VFO on success and failure. Failure-path restore tests added
      2026-12-01. Remaining rejections (no safe selector, e.g. FT-991/FT-891)
      are reviewed per family in completion-plan Milestone 2.
- [ ] Hardware: K3 / K4 split mode from WSJT-X; IC-7100 / IC-7600 VOX
      delay.
- [x] Direct split-state getter corrections: Kenwood uses IF's split flag
      (TS-990 TB); Yaesu FT paths compare transmit and receive selection.
      Strict ST/FT status parsing retains FT-891 ST2 only through its
      explicit preset quirk. See [split status audit](Documentation/SPLIT_STATUS_PARITY_2026-11-30.md).
      Requested TX routing, remaining families and hardware remain open.
- [x] Yaesu ST routing: FT-710 queries FT; split-on FTDX-10 uses B and
      FTDX-101D/MP/FTX-1 use Sub. Split-off queries preserve Main/Sub identity.
      Strict FT status and queued success/failure tests added. Memory-mode
      routing and hardware verification remain open.
- [x] TS-590S/SG, TS-890S, TS-2000, TS-850S and TS-870S default split
      setters select FR0 before FT1/FT0. Stateful RX B/TX B and queued
      rejection/drain tests cover both stages. TS-890 FT/TB readback is
      model-specific; current/reverse/memory routing remains open.
- [x] TS-480SAT/HX FR/FT setters and TS-570D/S dedicated FR-only disable,
      with stateful requests and queued rejection/drain coverage. Additive
      `KenwoodSplitProfile` separates routing from tone/meter identity and
      supports explicit custom-adapter mapping. Hardware remains pending.
- [x] TS-450S/690S explicit FR/FT split profiles and TS-940S SP toggles,
      with stateful, bridge and queued rejection/drain regressions. TS-950S/SDX
      split hooks are absent from Hamlib 49d0aeb; manufacturer evidence and
      capability reconciliation remain open.
- [x] Differential-driven split reads: TS-990 TB with Main/Sub identity,
      TS-890 TB-only Boolean status, TS-570 FR/FT including reverse/memory
      Boolean states, and model-specific Main/Sub/currVFO bridge names.
      Six-model differential slice added; three shared-IF RX-B/split-off
      differences remain for manufacturer review, with full memory routing open.
- [x] Manufacturer-backed TS-480SAT/HX FR/FT routing, IF memory split-state
      reads and no FT query in memory RX. The 12-case differential follow-up
      preserves query/value differences from Hamlib's shared IF path;
      older-model interpretation and hardware verification remain open.
- [x] Catalog antenna command audit: 137 entries, 49 multi-input declarations,
      read-only FT-817/818 and fixed-port KX2/KX3 paths accounted for; IC-7100
      explicitly excluded. Missing model paths, receiver targeting, RX-state
      verification, native handheld frames and Orion peer preservation are
      implemented and tested. No unexplained backend-hook gaps remain.
      [Completion evidence and limits](Documentation/ANTENNA_COMPLETION_2026-12-01.md)
      retain firmware ambiguity, hardware checks and unsupported receiver restoration.
- [x] FT-2000 TX1/2 antenna paths and RX-input-aware readback; four measured
      matches and two intentional RX metadata differences; see
      [evidence](Documentation/FT2000_ANTENNA_PARITY_2026-11-30.md). A provisional
      RX-input setter followed in the 2026-12-01 completion audit.
- [ ] Hardware: confirm FT-2000/FTDX-5000/9000 `setReceiveAntenna` (AN<r>5
      enable; whether re-sending the TX choice clears the RX flag). Until
      then the setter stays documented as provisional.
- [x] FTDX-3000 three-antenna paths and conditional menu-032 routing,
      with strict/concurrency fixtures. Nine reference read differences and
      three no-echo setter timeouts are retained, not counted as parity; see
      [evidence](Documentation/FTDX3000_ANTENNA_PARITY_2026-11-30.md).
- [x] FT-950/FTDX-1200 two-antenna selection/readback and bridge metadata;
      eight measured cases agree. Other Yaesu receiver/RX-only paths remain
      open; see [Yaesu antenna evidence](Documentation/YAESU_ANTENNA_PARITY_2026-11-30.md).
- [x] TS-2000/870S/570D/570S two-antenna paths and TS-2000 AN0 readback,
      with Kenwood ANTn/unknown bridge metadata. All 17 controlled differential
      cases agree; full band/optional-hardware restrictions and hardware checks
      remain open. See [antenna evidence](Documentation/KENWOOD_ANTENNA_PARITY_2026-11-30.md).
- [x] TS-990 split setter uses CB0/TB1 and TB0, with queued-read and
      rejection/drain regressions for both stages. Bridge requests reject
      unimplemented reverse targets/receive prefixes instead of discarding
      them; complete routing parity still requires the model-specific audit.
- [x] Icom AGC tables for the IC-746 / 746PRO / 7400 / 756 family /
      R8600 / 7850 from Hamlib `agc_levels`.
- [x] IC-905 / IC-9100 AGC FAST/MID/SLOW mappings verified against
      manufacturer command tables. IC-905 also matches Hamlib's
      private table; IC-9100 deliberately corrects the generic backend bytes.
      Factory, malformed-reply, rejection and bridge enum tests added.
      See [AGC audit](Documentation/ICOM_AGC_PARITY_2026-11-30.md); hardware pending.
- [x] Manufacturer-backed AGC tables for IC-703 / IC-706MKIIG (FAST/SLOW),
      IC-R75 (OFF/FAST/SLOW) and IC-R9500 (OFF/FAST/MID/SLOW).
      Wire, malformed-response and bridge enum tests cover these factories.
- [x] Public `AGCSpeed.superfast` and IC-R75 wire/bridge mapping. Its value 1
      is distinct from FAST=2; unmapped families reject without I/O.
      Hardware validation remains pending.
- [x] X6200 OFF/FAST/SLOW/AUTO verified against Radioddity's V1.0.6 CI-V guide;
      X6100's unambiguous OFF/FAST entries verified against its v1.1.8 guide.
      Factory, malformed-reply, rejection and bridge tests pass.
- [ ] Resolve X6100 wire codes 2/3: the command table says MID/SLOW, while
      front-panel instructions list SLOW/AUTO. Require a firmware-specific
      trace or corrected primary reference; keep ambiguous speeds rejected.
      2026-12-24 wave 2: cannot be settled from documents (manual p.119 says
      2 = middle, 3 = slow; G90 and X6200 references say SLOW=2 / AUTO=3;
      Hamlib has no X6100 table). Needs one `16 12` read on a radio with AGC-S
      then AGC-A. Behaviour unchanged.
- [ ] Antenna selection (`Y`) on Icom and Kenwood HF: check each model
      and band rather than treating physical connector counts as selectable
      antennas. The IC-7100's two band-assigned connectors are no longer
      advertised as selectable. IC-7600 `12` selection now preserves its
      RX antenna option; Icom readback decodes the frame data. Mock-tested;
      IC-7600 hardware feedback remains pending. Continue auditing other
      models, including multi-byte antenna options. IC-R30's two choices
      are external and frequency-dependent bar/earphone routing, not two
      jacks; both wire paths are mock-tested. TS-480SAT/HX support the short
      `AN` command for ANT1/2. Wave 2 (2026-12-24, mock-tested): the bridge's
      `y` answers `RPRT -11` for any antenna number on Icom and Kenwood radios
      with no antenna switching and `RPRT -1` for a named port on Icoms with
      more than two antennas other than the IC-785x; the audit of other models
      continues. TS-590S/SG and TS-890S now
      expose ANT1/2 using `AN`, preserving other routing settings;
      hardware feedback remains pending. K3/K3S and K4 now use their
      documented short `AN` command; additional K4 antennas require KAT4.
      Hardware feedback remains pending. TS-990S now supports four antennas
      on the operating main/sub band, querying `CB` before selection and
      validating `AN0` readback. Its configured number of antenna ports
      may be lower than four; test radio rejection and band behavior with
      hardware feedback.
- [x] Common APIs and rigctld commands for CTCSS/DCS values, repeater
      shift/offset, tuning step and DCD, with explicit model/direction exceptions.
- [ ] Memory via rigctld (`E` / `\set_channel`) and the remaining
      manufacturer-evidence exceptions in the receiver-setting report.
      Done by 2026-12-25 wave 4: IC-7400 / IC-746PRO native channel record and PiHPSDR
      (PiHPSDR already worked since wave 3; test added), `set_channel` after a refused
      value, and the IC-7100 / IC-9700 bank / band addressing API. Remaining: the bridge is
      not wired to the IC-7100 / IC-9700 banked records because Hamlib emulates those channels.
- [x] Hamlib `AM-D` / PKTAM: `Mode.dataAM`, on Icom (AM + DATA flag)
      and TS-590S/SG (`MD5` + `DA1`).
- [ ] Hardware: `.dataAM` on an IC-7100 / IC-7600 (verified radios).

### 5.10.5 Deferred

- [ ] ID-50, ID-5200, IC-R15: wait for Hamlib backends.
- [ ] Richer D-STAR operations (callsigns, routing, messages, GPS).

### 5.10.6 Backlog recorded 2026-12-24

From the pre-bench review of v1.6.0 against Hamlib `ba5c3640c`:

- [x] **Icom select-then-operate restores the previous VFO.** Measured on the
      IC-9700 on 2026-12-24 (bench section 9): after a Sub read, `07 D2`
      answered Sub, `l AF` and `l STRENGTH` read Sub, and
      `memoryWriteReadClear` wrote the wrong frequency. Fixed with
      `withVFOSelected` (`IcomCIVProtocol+VFORestore.swift`) at the frequency,
      mode, DCD and receiver-setting sites, as Hamlib does (`icom.c:1573-1579`,
      `1786-1792`, `2469-2470`, `2899-2900` at `ba5c3640c`); re-measured on the
      radio the same day: `07 D2` answers Main.
- [x] **No `07 D2` read at connect on the IC-7600/7610/7760/7800/785x.** Hamlib
      reads the selection in `rig_open` (`icom_get_vfo`, `icom.c:3018-3070`), so
      it returns an operator who was on Sub to Sub; ours returns them to Main
      until something reads the selection. Held back: it adds a round trip to
      every connect.
      Fixed (wave 1, 2026-12-24): read at connect as `rig_open` does; mock-tested only.
- [x] **Other vendors that select before operating** (Ten-Tec Orion and Legacy)
      have not been audited for the same missing restore.
      Audited, none: Ten-Tec addresses the VFO in every command, and the Yaesu newcat and FT-817 split paths already restore.
- [x] **`IC9700HardwareTests` assume Sub is not on 2 m.** With Sub on 145 MHz
      the radio refuses a Main tune to 2 m, and `commandAfterACancelledCommand`
      fails. The tests should check and say so. Confirmed on the real radio
      2026-12-24 ("Radio rejected frequency 144174000 Hz"); `modeControl` also
      fails with the radio in DV/DR mode (Hamlib sends the same bytes and gets
      the same refusal), so the tests should check the mode too.
      Fixed: the IC-9700 tests and `IcomReleaseValidator` now check first and say what to change; mock-tested only.
- [x] **VFO toggle / exchange does not flip the controller's selected VFO.**
      The cache is dropped, but `.a`/`.b` → `25 00`/`01` can be inverted after
      a toggle. Hamlib invalidates its VFO cache and re-reads.
      Already parity: Icom VFO exchange leaves the selected VFO unchanged, as Hamlib does (`rig.c:7826-7837`, `icom.c:9033`).
- [x] **`echoesCommands` on CI-V-jack radios.** The IC-7400 now skips the bus
      echo; by the same evidence (single-wire CI-V, Hamlib `frame.c:303-323`)
      the IC-746, IC-746PRO, IC-756PRO family, IC-718 and IC-706MKIIG, all
      `false`, are probably wrong. Review against a manual or an owner report.
      Fixed: `echoesCommands: true` on every Icom and Xiegu definition except the IC-92D; mock-tested only.
- [x] **rigctld split TX frequency on non-`0x25` Icoms** selects the TX VFO and
      writes, with no re-select; Hamlib's IC-746PRO path is XCHG / `05` / XCHG
      then VFO A (`icom.c:6088-6108`, `rig.c:5495-5555`).
      Fixed: follows `icom_set_split_freq`; mock-tested only.
- [x] **G90 bridge accepts `L MICGAIN`**, which Hamlib does not declare on that
      radio (`xiegu.c:141`).
      Fixed: the bridge refuses undeclared levels on the G90, X6100 and X6200; mock-tested only.
- [x] **A VFO-less read through the bridge selects a VFO first.** `f` goes
      out as `07 00` + `03` on the IC-7100 and `07 D0` + `03` on the IC-7600,
      and every `rigctl -m 2` connection does such a read when it opens, so it
      may move an operator on VFO B (or Sub) back to A (or Main). For the
      current VFO Hamlib sends a plain `03`. Found on simulators while
      checking the bench sheet; not measured on a radio.
      Fixed: no select without a VFO; mock-tested only, bench in 5.10.7.
- [x] **`m` straight after `M X 0` answers from the 0.5 s mode cache** with
      passband `0`; no read goes to the radio.
      Not ours: the passband `0` comes from the mode cache inside Hamlib 4.7.2's own `rigctl` client (it does the same against `rigctld -m 1`); the bridge always reads the radio.
- [x] **K2 `get_dcd` times out on the real radio.** The K2 does not answer
      `BY;` (measured 2026-12-24, sent directly too), though Hamlib sends it as
      well and `rigctl -m 2021 … get_dcd` also prints "Communication timed
      out", so this is parity. Decide whether to answer `unsupportedOperation`
      for the K2 instead of waiting out the timeout.
      Decided: keep Hamlib parity, per the owner's trust-Hamlib rule.
- [x] **An env var to confirm the PTT hardware tests non-interactively.** Their
      `y/N` prompt gets no stdin under `swift test` over ssh and reports
      "Skipping PTT test". Workaround (bench sheet, Setup): run the test bundle
      through `swiftpm-testing-helper` with `echo y |`.
      Done: `RIGCONTROL_PTT_CONFIRM=<radio>` and `RIGCONTROL_PTT_OBSERVED=<radio>`; an unconfirmed PTT test is now reported as skipped.
- [ ] **TM-D710GP bench.** The owner has one. On 2026-12-24 it was connected
      through the control-head COM jack and answered only `ID`, `FV` and `TY`;
      a future bench needs the PC jack on the radio body (unverified) and an
      explicit 9600 baud. Nothing is claimed for it.
- [x] **K2 `L RFPOWER 0.05` sends `PC000;`** (0.75 W truncated). Not yet
      checked against Hamlib.
      Parity: matches Hamlib (`kenwood.c:4056-4062`, measured against `rigctl -m 2021` on a pty simulator).
- [x] **Transceive mode as an API** (from `AUDIT_2026-05-28.md`; no item
      elsewhere). Design note recorded 2026-12-24 (wave 2). Proposal: no
      "transceive" toggle (`setFunction(.civTransceive, enabled:)` already
      exists); add an opt-in idle listener (e.g.
      `RigController.listenForUnsolicitedUpdates(_:)`) feeding the existing
      `RigStateEvent` stream, refused on flush-before-command models (IC-7100,
      IC-705) and non-Icom backends; never switch the radio's transceive menu
      implicitly. Needs an owner decision before any code. Done 2026-12-25 wave 4, mock-tested: `startUnsolicitedUpdates()` / `stopUnsolicitedUpdates()` / `isListeningForUnsolicitedUpdates` (see [UnsolicitedUpdatesAndScope](Sources/RigControl/RigControl.docc/Articles/UnsolicitedUpdatesAndScope.md)); `setFunction(.civTransceive, enabled:)` remains the only way to change the radio's setting.
- [ ] **When Hamlib PR #2429's Icom half merges** (the IC-9700 declares its own
      A and B on Main and Sub), re-check our `.mainSubDualVFO` mapping against
      it. Also watching #2431 (IC-9700 satellite-mode writes), #2381 (Icom LAN
      reconnect) and #2432 (flex6xxx split, CW-R).

Structural ideas from `STRUCTURAL_REVIEW.md` (2026-05-28) that were never
scheduled:

- [ ] Split the rigctld bridge into its own library product
      (`RigControlRigctld`), so apps that only need CAT do not carry the
      server.
- [x] Choose one home for user documentation: the DocC catalog or
      `Documentation/`. Decided 2026-12-28: DocC is the API reference, how-to guides stay in
      `Documentation/`, each links to the other. Done 2026-12-29 wave 9 (`API_REFERENCE.md`
      now points to DocC; its examples and tables moved into DocC articles).
- [x] Finish emptying `RadioCapabilitiesDatabase+Icom.swift` into the
      per-family files (612 lines today, over the 500-line cap). Done 2026-12-25 wave 4 (`+Icom.swift` and `+Yaesu.swift` emptied into family files).
- [x] Rename the `RigController+*` extensions that are easy to confuse. Decided 2026-12-28 (#13). Done 2026-12-29 wave 9 (`+VFO`→`+VFOSelection`, `+LevelControls`→`+ReceiveLevels`, `+SecondaryLevels`→`+TransmitLevels`, `+Power`→`+RFPower`, `+Functions`→`+RigFunctions`, `+CacheInvalidation`→`+CacheOverlap`).
- [x] Decide where the `Archived/` tests live. Decided 2026-12-28: delete what the live suites
      cover, keep the rest unbuilt. Done 2026-12-29 wave 9 (one file left, noted in its README).

### 5.10.7 Backlog recorded 2026-12-24 (after waves 1 to 4)

Waves 1 to 4 were mock-tested (2959 tests pass) and benched on 2026-12-25 on the IC-7100, IC-7600, IC-9700 (USB and LAN), K2, ID-51A Plus and TH-D72A: 41 of 51 sheet rows passed, 3 failed and were fixed (retest pending), 2 partial, 5 not run. Boxes below are ticked where the bench passed them.

- [ ] **Bench before the next release** ([BENCH_RUN_SHEET_v1.7.0](Documentation/BENCH_RUN_SHEET_v1.7.0.md);
      the wave-1 and wave-2 changes reach verified radios):
  - [x] Bridge `f` with no VFO sends no select: IC-7100 on VFO B, IC-7600 and
        IC-9700 on Sub; connect `rigctl -m 2` and check the radio stays put.
        Bench 2026-12-25: passed (IC-7100 on VFO B, IC-7600 on Sub, IC-9700 on Sub send no `07`).
  - [x] `07 D2` at connect on the IC-7600 with Sub selected.
        Bench 2026-12-25: passed.
  - [x] rigctld `I` split TX frequency on the IC-7100 and IC-7600:
        exchange-write-exchange leaves VFO A and the display as before.
        Bench 2026-12-25: passed.
  - [x] `echoesCommands: true` on the ID-51A Plus (`ID51Validator`).
        Bench 2026-12-25: passed (`ID51Validator` 4 of 4; no echo frames, replies about 40 ms).
  - [ ] IF shift 50% on the IC-7100 and IC-7600 reads 50 and centres the knob.
        Bench 2026-12-25: failed: both radios NAK `14 04`. Fixed after the bench (refused, nothing sent); retest pending.
  - [x] K2 `setMemoryChannel` now refuses (still refused after wave 3: no bytes sent).
        Bench 2026-12-25: passed (0 bytes sent).
  - [ ] Wave 2: collision/echo change: all four Icoms unchanged in normal
        operation (validators, 5-minute poll, no `.busy`); ID-51A Plus over
        its cable completes without waiting out a timeout.
        Bench 2026-12-25: partial: IC-7600 15/0/2, IC-7100 16/0/2, ID-51A Plus 4/4 and no echo timeouts; the IC-9700 validator needs a rerun at 115200; the 5-minute polls were not run.
  - [ ] Wave 2: `\get_dcd` on the IC-7100 on VFO B and IC-7600/IC-9700 on Sub
        sends `15 01` only; TH-D72A on band B sends `BY 1`.
        Bench 2026-12-25: partial: IC-7100 and IC-7600 send `15 01` only with the squelch open; TH-D72A `BY 0` / `BY 1` pass; the squelch-closed half was not run.
  - [x] Wave 2: untokened `c` / `\get_ctcss_sql` (and `b`, operator present)
        on the IC-7100 on VFO B send no `07`.
        Bench 2026-12-25: passed (`b` on the IC-7100 in CW, 10% on a dummy load, no `07`).
  - [x] Wave 2: `\dump_state` / `\get_modes` filter lines equal
        `rigctl -m <model> -u` on the six verified radios; `rigctl -m 2`
        caches the normal width.
        Bench 2026-12-25: passed on all six, the TH-D72A included (an earlier fail was a measurement artifact).
  - [ ] Wave 2: IC-7100 `h currVFO 0` prints the actual tone values.
        Bench 2026-12-25: no `07`, but the read sent `0E D3` (a SET). Fixed after the bench; retest pending.
  - [x] Wave 2: `y 2` on the IC-7100 and IC-9700 answers `RPRT -11`.
        Bench 2026-12-25: passed.
  - [x] Wave 2: health monitor (5 s heartbeat, one minute) never moves the
        IC-7100 off VFO B or the IC-7600 off Sub.
        Bench 2026-12-25: passed (IC-7100 and IC-7600, plain reads, no `07`).
  - [x] Wave 2: memory channel sets on the IC-7600 (full records) and IC-7100
        (frequency and mode): export, change, import, diff; K2 export refused.
        Bench 2026-12-25: passed (IC-7600 channel 90, IC-7100 bank D channel 90, K2 refused).
  - [x] Wave 2: K2 `memoryChannelCount()` is 0.
        Bench 2026-12-25: passed.
  - [ ] Wave 3: TH-D72A `exportMemoryChannels(5...6)` (channel 5 stored as
        145.500 MHz FM, +600 kHz, tone 88.5 Hz, name "RPTR"; channel 6 blank):
        channel 5 decodes, channel 6 is skipped, the raw `ME 005` reply shows
        the mode digit (offset 46) and tone number (offset 25, 0- or 1-based);
        import is refused before any I/O.
        Bench 2026-12-25: channels 1-8 decode, tone index 0-based, import refused with 0 bytes; the blank-to-skipped path was not exercised, so left open.
  - [x] Wave 3: `\get_modes` through `rigctl -m 2` equals `rigctl -m <model>`
        on the IC-7100, IC-7600, IC-9700, K2, ID-51A Plus and TH-D72A; IC-9700
        `M PKTUSB 0` and IC-7100 `M WFM 0` still answer `RPRT 0`.
        Bench 2026-12-25: passed on all six; `M PKTUSB 0` and `M WFM 0` answer `RPRT 0`.
  - [ ] Wave 3: IC-7100 from `nc`: `H 1`, then `<freq> USB 2400 f` on one line
        gives two replies, the second the frequency (writes a scratch channel).
        Bench 2026-12-25: not run (no scratch channel named).
  - [x] Wave 3: K2 memory content read/write and export are refused with no
        bytes sent.
        Bench 2026-12-25: passed (0 bytes sent).
  - [x] Wave 4: IC-9700 unsolicited updates over USB and LAN (transceive on,
        `startUnsolicitedUpdates()`, turn the dial, change mode: `frequencyChanged`
        / `modeChanged` events); restore the transceive menu afterwards.
        Bench 2026-12-25: passed on USB and LAN; transceive restored off.
  - [x] Wave 4: IC-9700 commands while listening (poll frequency and
        `isPTTEnabled()` for a minute, no `invalidResponse` / `commandFailed`;
        key and unkey into a dummy load, the unkey lands promptly).
        Bench 2026-12-25: passed (308 polls USB, 218 LAN, no errors; unkey 30 ms).
  - [x] Wave 4: IC-9700 scope over USB (sweeps per second, 475 amplitudes,
        edges match the display in Center and Fixed, `.sub` sweeps with the Sub
        scope shown) and LAN; `stopSpectrumScope()`, task cancellation and
        `disconnect()` each send `27 11 00`.
        Bench 2026-12-25: passed: USB at 115200 4.1 sweeps/s, LAN 29.5 sweeps/s, 475 amplitudes; Scroll-F not checked. USB needs 115200 baud.
  - [x] Wave 4: IC-7100 refuses `startUnsolicitedUpdates()` and
        `startSpectrumScope()`; IC-7600 updates need transceive on in its menu and
        scope is refused; ID-51A Plus: note whether it sends transceive frames.
        Bench 2026-12-25: passed; IC-7600 transceive on gives events, off none; ID-51A Plus sends no transceive frames.
  - [x] Wave 4: IC-9700 Doppler: `prepareSatelliteOperation()` shows SAT;
        `applyDopplerCorrection` at range rate 0 puts the downlink on Main and the
        uplink on Sub with Main still selected; tracker at 1 Hz; confirm SAT
        transmits on Sub and an uplink retune while transmitting does not unkey
        (dummy load, low power).
        Bench 2026-12-25: passed; SAT transmit and uplink retune while keyed rerun safely (see the sheet's findings).
  - [x] Wave 4: IC-7100 `getMemoryChannel(1, bank: .a)` and IC-9700
        `getMemoryChannel(1, band: .vhf144)` return the stored channel; capture the
        raw `1A 00` reply (the read request form is inferred).
        Bench 2026-12-25: passed after a fix: the IC-9700 record is 67 bytes, one block.
  - [x] Wave 4: bridge levels: K2 `L AF 0.5` -> `RPRT -11`, `l AF` -> `RPRT -1`,
        nothing on the wire, `l STRENGTH` still reads; ID-51 `L RF 0.5` -> `RPRT -11`;
        IC-7100 `\dump_state` level lines.
        Bench 2026-12-25: passed.
  - [ ] Wave 4: bridge split: `S 1 VFOA` on the IC-9700 (Main), IC-7100 (VFO A) and
        IC-7600 (Main); IC-7600 `S 1 VFOB` then `s`; IC-7100 `V VFOB` then `s`.
        Bench 2026-12-25: passed except IC-7600 `S 1 VFOA` (not run).
  - [x] Wave 4: bridge `i` / `x` with split off answer from the cache with no CAT
        traffic; after `S 1 VFOB`, `i` reads VFO B.
        Bench 2026-12-25: passed on the IC-7600 only.
  - [ ] Wave 4: IC-7100 with CI-V transceive on in the menu: commands still
        succeed while the dial is turned.
        Bench 2026-12-25: failed: 22 of 132 polls failed on collisions. Transaction retry added; idle polling clean; dial-turn retest pending.
  - [ ] After the 2026-12-25 bench (retests and open findings, see the sheet):
    - [x] 8.17 dial turn on the IC-7100 with transceive on (transaction retry). Bench 2026-12-30: 850 polls, no errors, 244 frequency and 5 mode events.
    - [ ] 6.4 / 6.5 IC-9700 LAN cable pull with auto-reconnect, a plain LAN smoke test and 10 quick close/reopen cycles.
    - [ ] 1.5 IF shift refusal and `h currVFO 0` (no `0E` frame) on the IC-7100 and IC-7600.
    - [ ] TH-D72A control band at connect; `Bench170 sat-tx --uplink-band` refusal; `THD72Validator` power restore.
    - [x] IC-9700 memory tone types: `MemoryChannel` cannot hold the split types (6-9); decide how to carry them. Done 2026-12-26 wave 5, mock-tested. `MemoryChannel.crossToneMode` carries them; bench channels with types 6, 8, 9.
    - [x] `THD72Validator` has no `RIGCONTROL_PTT_CONFIRM` gate. Done 2026-12-26 wave 5: keys only with `RIGCONTROL_PTT_CONFIRM=TH-D72A`.
    - [x] `THD72Protocol.getSplit` parses `BC n,m` but the radio answers `BC n` (Hamlib `thd72.c:315-330` has the same inconsistency). Done 2026-12-26 wave 5, mock-tested. `getSplit` returns the state set through `setSplit`; PTT keys band B while split is on (`thd72.c:193-216`, `ba5c3640c`).
    - [x] TM-D710/TM-V71 and TH-F6A/F7E do not read the control band at connect. Done 2026-12-26 wave 5, mock-tested.
    - [x] TH-D72 `dump_state` differs from Hamlib: TX range modes (ours include AM), 7 RX ranges against 2, low-power floor 1 W against 50 mW, tuning steps (ours have 100 kHz, lack 8.33 kHz). Done 2026-12-26 wave 5, mock-tested. `HamlibRangeManifest`; range lists in rigctld's order (`rig.c:1279-1282`).
    - [x] Hamlib keeps receiving after a hard LAN receive error; we end the socket's stream. Wave 5 only made LAN reads end at a collision byte; the hard-error case is unchanged. Done 2026-12-27 wave 6, mock-tested. A receive error is noted and cleared by the next packet; only silence for the liveness timeout loses the session (`network_session.c:517`, `:1057`). Only EBADF, ENOTSOCK, EFAULT and EINVAL still end the stream.
    - [x] A trailing `FC` jam with no frame after it ends as a timeout. Done 2026-12-26 wave 5, mock-tested. Treated as a collision at once (`frame.c:699-760`, `ba5c3640c`).
    - [ ] Rerun the IC-9700 validator at 115200 and the 5-minute polls (rows 2.1, 3.1 squelch-closed, 7.1 blank channel, 7.5, 8.13, 6.1, 6.6 not run).
- [x] FT-100 and FT-817/857/897 `vfo` argument: select, write and restore as
      Hamlib does (`targetable_vfo = 0`, `ft100.c:353`, `ft817.c:354`,
      `ft857.c:305`); FT-897 VFO B throws `unsupportedOperation`. Done 2026-12-24 wave 2, mock-tested.
- [x] Ten-Tec Orion `selectVFO(.main/.sub)` sends `*KM`/`*KS`
      (`orion.c:573-596`); Jupiter VFO B frequency and mode (`jupiter.c:165`).
      Done 2026-12-24 wave 2, mock-tested.
- [x] IC-92D controller address `0x80` for `serial_full_duplex`
      (`frame.c:178-182`). Done 2026-12-24 wave 2, mock-tested.
- [x] IC-746PRO/IC-7400 split TX frequency: Hamlib wraps the exchange in
      `07 01` ... `07 00`; needs a radio or an owner report. Done 2026-12-25 wave 4, mock-tested: `I` wraps the exchange in a select of the TX VFO on the IC-703, IC-706 family, IC-718, IC-746, IC-746PRO, IC-7400, IC-7000, IC-7200 and IC-7410 (`07 D1` ... `07 D0` on the IC-756 family), as Hamlib. Not benched; see 5.10.7 wave 4.
- [x] IC-9100 / IC-910H split goes to Main's VFO B with split on, as Hamlib.
      Done 2026-12-24 wave 2, mock-tested.
- [x] The bridge's `get_dcd` and other hard-coded VFO A reads (`b` mode check,
      receiver settings with no VFO) now read the current VFO. Done 2026-12-24
      wave 2, mock-tested.
- [x] `dump_state` filter list per radio, from Hamlib (`HamlibFilterManifest`),
      and `get_modes` Narrow/Wide agree with it. Done 2026-12-24 wave 2, mock-tested.
- [x] Widen the Hamlib declared-level gate beyond Xiegu. Evidence gathered in
      wave 2 (bridge-accepted vs Hamlib-declared levels for every radio); no
      gate change. Largest bridge-only sets are legacy Icoms (IC-706/735/751/756/
      820H/970), Icom receivers and D-STAR handhelds, and legacy Kenwoods
      (TS-450S/690S/850S/940S/950). Hamlib declares `l RF` readable on the Ten-Tec
      Eagle (`orion.h:456`) and our wire behaviour matches; the earlier note that the
      Eagle shows no `+RF` was wrong (checked 2026-12-25 at `ba5c3640c`). Needs a
      per-model decision. Done 2026-12-25 wave 4, mock-tested: every catalog radio refuses a level its Hamlib backend does not declare (`L` -> `RPRT -11`, `l` -> `RPRT -1`); `dump_state` reports Hamlib's level masks.
- [x] On a non-echoing link a CI-V collision byte fails as busy at once;
      resends only once the link has echoed (`frame.c:303`, `379-393`,
      `560-563`). Done 2026-12-24 wave 2, mock-tested.
- [x] Dummy radio `.toggle` swaps; Hamlib's dummy selects the other VFO
      (`dummy.c:2212-2224`); unreachable today. Done 2026-12-25 wave 4, mock-tested: `.toggle` selects the other VFO. Still unreachable through `RigController`.
- [x] Rebuild `.build/HamlibParityReference` at `ba5c3640c` (still `814b01163`). Done
      2026-12-25 wave 3: reports `SHA=ba5c3640c`, 59 simulators; harnesses re-run, evidence in
      [PARITY_STATUS_2026-12-24_wave3](Documentation/PARITY_STATUS_2026-12-24_wave3.md).
- [x] `IcomCIVProtocol+VFOOperations.swift` header cited old `icom.c` line
      numbers; now cited at `ba5c3640c` (`cd7fcae`). Done 2026-12-24 wave 2.
- [x] The comment in `RigctldCommandHandler+LevelControl.swift` (`IF_SHIFT`)
      says "IF" is claimed for IF filter selection (it is `IFFILTER`); and
      `Articles/VFOOperations.md` still cites `icom.c:8710`. Done 2026-12-25 wave 3.
- [x] `memoryChannelCount()` returns 0 for the K2. Done 2026-12-24 wave 2, mock-tested.
- [x] Health heartbeat probes the current VFO with no select (it read VFO A
      explicitly, so on VFO B or Sub every probe selected and restored).
      Done 2026-12-24 wave 2, mock-tested.

**Wave 2 (2026-12-24), new open items:**

- [x] Kenwood, Yaesu (newcat) and Elecraft conform to `SupportsMemoryChannels`
      but `setMemoryChannel` only recalls (`MCnnn;`) and `getMemoryChannel(n)`
      returns the current VFO, ignoring `n`. Batch export/import refuses them;
      the conformance itself should throw `unsupportedOperation` for content
      read/write or be implemented. Done 2026-12-25 wave 3, mock-tested: content
      read/write through Hamlib's channel records where Hamlib has them,
      `unsupportedOperation` elsewhere (see CHANGELOG).
- [x] TH-D72 / TH / TM handhelds have native channel read/write but are not
      routed through `MemoryChannelSet` export/import. Done 2026-12-25 wave 3,
      mock-tested (export on all, import on the TH-F6A/F7E).
- [x] Rename the task-local `IcomCIVProtocol.requestTargetsCurrentVFO` to a
      vendor-neutral name (now also read by the Yaesu binary adapters and the
      health heartbeat). Done 2026-12-25 wave 3 (`CurrentVFORequest.isActive`).
- [x] `IcomCIVProtocol.swift` is 632 lines (cap 500): move the receive loop
      into `IcomCIVProtocol+Receive.swift`. Done 2026-12-25 wave 3.
- [x] KX2 / KX3 `antennaCount` is 1 while Hamlib `k3.c` registers `AN` set/get
      for them; needs manual evidence. Done 2026-12-25 wave 4, mock-tested: `antennaCount` is 2; Hamlib registers `AN` for both (`k3.c:873-874`, `1031-1032`).
- [x] K3 memory count is 100 while the valid `MC` range is 0-199. Done 2026-12-25
      wave 3: documented, kept at 100 (the extra range is the per-band quick memories).
- [x] Jupiter `setFrequency` does not read back and retry as Hamlib's
      `tt538_set_freq` does. Done 2026-12-25 wave 3, mock-tested.
- [x] `dump_state` RX/TX range mode mask is still a fixed `0x1ff`. Done 2026-12-25
      wave 3, mock-tested (`HamlibModeListManifest`).
- [x] IC-9100 / IC-910H split with Sub selected keeps the Main/Sub path
      (Hamlib would send `07 00` ... `07 01`); confirm against `simic9100`
      after the reference build is rebuilt at `ba5c3640c`. Measured 2026-12-25
      wave 3: it differs; the divergences are listed under the wave 3 items below.
- [ ] Regenerate `HamlibFilterManifest.swift` and `HamlibModeListManifest.swift`
      whenever the Hamlib catalog is refreshed
      (`Scripts/generate-hamlib-filter-manifest.py`,
      `Scripts/generate-hamlib-mode-list-manifest.py`). Standing instruction;
      the filter manifest was regenerated at `ba5c3640c` on 2026-12-25 with no data change.
      Both regenerated 2026-12-27 from `HAMLIB_CATALOG_2026-12-27.json` (`ba5c3640c`): QMX +SSB/AM,
      QCX/QDX and (tr)uSDX entries added.

**Wave 3 (2026-12-25), new open items:**

- [x] IC-9100 / IC-910H divergences measured against Hamlib `ba5c3640c`
      ([PARITY_STATUS_2026-12-24_wave3](Documentation/PARITY_STATUS_2026-12-24_wave3.md)):
      (a) `V Main` / `V Sub` send `07 D0` / `07 D1` where Hamlib sends `07 00` / `07 01`;
      (b) split-mode `X` with Main selected: we write Main's VFO B, Hamlib writes the receive
      VFO (`rig.c:5962`, `icom.c:6459`); this looks like an upstream bug, kept and documented in
      code; (c) `I` / `X` with Sub selected: ours `07 D0` ... `07 D1`, Hamlib `07 00` ... `07 01`;
      (d) mode passband: `M USB 2400` Hamlib sends `06 01 02` then `1A 03 28`, `M USB 0` sends
      `06 01` with no filter byte, we send `06 01 01` (IC-910H: `06 01` plus `1A 03 28`);
      (e) bridge `S 1 VFOA` with Sub selected answers `RPRT -11`, Hamlib turns split on (`0F 01`).
      Needs a decision per item; no harness covers IC-9100 mode frames. Wave 4 (2026-12-25, measured against `simic9100` / `simic910`): items a, c, d and e done, mock-tested; item b kept as a documented divergence (split-mode `X` writes the transmit VFO). Remaining IC-9100 differences are listed under "Wave 4, new open items".
- [x] Level manifest generator: `Scripts/hamlib-coverage.py` files a readable-but-not-settable
      level under `meter`, and `generate-hamlib-level-manifest.py` reads only `level_get`, so 14
      radios lose get-only levels from `HamlibLevelManifest.swift` (Eagle RF; FT-100
      SQL/RFPOWER/MICGAIN; FT-1000MP, MARK-V, MARK-V Field CWPITCH/RFPOWER/MICGAIN/COMP;
      FT-817/818/857/857D/897/897D and TS-450S RFPOWER; TS-850S and TS-870S COMP). Changing it
      changes public API gating; needs a decision. Done 2026-12-25 wave 4: the manifest includes get-only levels (14 radios); the Eagle reports `rfGain` as readable.
- [ ] TH-F6A/F7E tone writes are refused until a radio shows whether Hamlib's read (0-based) or
      write (index + 1) is right; needs one read: TH-F6A `MR 0,005` with 100.0 Hz stored; field 8 = 12
      (0-based) or 13 (1-based).
- [x] TM-D710/V71: a channel without a name fails its read (as in Hamlib) and is skipped, so
      backups drop unnamed channels; owner decision whether to diverge. Done 2026-12-27 wave 6, mock-tested. The export keeps the channel with no name; the bridge `h` read keeps Hamlib's failure.
- [x] TS-570D/S and TS-850S memory writes are refused even for split channels, which Hamlib
      writes cleanly. Done 2026-12-25 wave 4, mock-tested for split channels (`MW0` then `MW1`); non-split channels, tones and scan skip are still refused because Hamlib's frame is truncated.
- [ ] FTX-1 memory content is refused (its read cannot tell an empty channel from a failed read). Wave 4: Hamlib gives no way to tell empty from failed (`ftx1_mem.c:544`) and its write cannot confirm tones, shift or clarifier; needs a radio.
- [x] `set_channel`: after a refused value the rest of the line is still dropped (rigctld reads it
      as commands). Done 2026-12-25 wave 4, mock-tested.
- [x] Jupiter: Hamlib flushes the port before each write (`tentec.c:65`); we do not. Done 2026-12-25 wave 4, mock-tested (Jupiter and the RX-320 signal read discard unread input before each command).
- [x] Regenerate `HamlibModeListManifest.swift` when the catalog is refreshed (it was generated
      from the `49d0aeb` catalog). Done 2026-12-27 wave 6, from `HAMLIB_CATALOG_2026-12-27.json`.
- [x] The diff-audit harness keeps no per-row file, so moved rows cannot be named between runs
      (524 MATCH now, 508 before). Done 2026-12-25 wave 4: `Scripts/hamlib-diff-audit.py --rows-json`. A dated rows file is still to be committed after the next full audit (see 5.10.7 wave 4).
- [x] `linkEchoes` setter is module-internal after the receive-loop split; tighten with a setter
      method. Done 2026-12-25 wave 4: `private(set)` again.
- [x] Files still over the 500-line cap (15 under `Sources/RigControl`): `DummyCATProtocol`
      (720), `RigctldCommandParser` (702), `RigctldCommandHandler` (670),
      `RadioCapabilitiesDatabase+Yaesu` (620), `+Icom` (612), `YaesuModels` (603),
      `+YaesuLegacy` (582), `RadioDefinition` (574), `IcomModels+VHF` (569), `+IcomLegacy` (552),
      `RigCapabilities` (550), `YaesuCATProtocol+Quirks` (540), `KenwoodModels` (512),
      `StandardIcomCommandSet` (512), `+KenwoodLegacy` (501). Done 2026-12-25 wave 4: every source file is at or under 500 lines (pure moves).

**Wave 4 (2026-12-25), new open items:**

- [x] Discovery `defaultProbe` opens ports with `SerialConfiguration(path:baudRate:)` and ignores
      `radio.serialDefaults` (stop bits, flow control), so 8-N-2 Yaesu and hardware-flow Kenwood
      definitions are probed at 8-N-1. Done 2026-12-26 wave 5, mock-tested.
- [x] IC-705: unsolicited updates and scope are refused only because of our pre-command flush
      (added v1.2.16); Hamlib supports both there. Dropping the flush for the IC-705 is a
      separate decision. Done 2026-12-26 wave 5, mock-tested. The flush is skipped while the background reader runs (`misc.c:2494-2503`); the IC-7100 gets unsolicited updates too (Hamlib offers no async there).
- [ ] Scope: gaps are now zero-filled (done 2026-12-26 wave 5, mock-tested, `icom.c:9622-9684`); the
      stream keeps the newest 16 sweeps; the USB gap rate is unmeasured.
- [x] An unkey can wait up to one 20 ms idle read while unsolicited reading is active (TCP and
      LAN reads ignore cancellation). Done 2026-12-26 wave 5, mock-tested.
- [x] IC-9700 in satellite mode: Hamlib reads `16 5A` at open and maps A/B to `07 D0` / `07 D1`,
      routes `V MainA` ... `SubB`, and `S 1 Sub` sends `16 5A 01`; not changed because the radio
      is hardware-verified and needs a bench run first. Done 2026-12-26 wave 5, mock-tested. Bench retest listed below.
- [x] IC-9100: `I` / `X` in satellite mode (Hamlib turns satellite mode off for `I`, fails `X`;
      ours writes the Sub band); `v` on the IC-9100 / IC-910H (Hamlib answers `RPRT -11`, ours
      returns the last selection); `S 1 Main` (Hamlib turns satellite mode on). Done 2026-12-26 wave 5, mock-tested. `I` / `X` answer RPRT -1 in satellite mode; `v` on the IC-9100 / IC-910H answers RPRT -11; the IC-9700 `v` is kept (owner decision below).
- [x] Bridge split cache, not implemented: `X` with split off turns split on in Hamlib on most
      backends but not the K3 / K4 or IC-9100; the `s` cache window (`rig.c:6795-6815`); `0 None`
      from `s` before any `S` on cache-only backends. Done 2026-12-26 wave 5, mock-tested. Leftovers below.
- [x] Icom mode set: Hamlib reads `04`, `1A 03`, `1A 06` before a mode set and sends the second
      `1A 03` only when the width changed; the passband rule is applied only on the IC-9100 /
      IC-910H (the verified radios keep the explicit filter byte by owner decision). Done 2026-12-26 wave 5, mock-tested. IC-9100 done; bench-verified radios keep their explicit filter byte by owner decision; the IC-910H has no reads.
- [ ] IC-746PRO-style exchange wrap: if `07 B0` swaps VFO contents on a real radio the TX
      frequency may land in VFO A; matches Hamlib's bytes, cannot be benched here.
- [ ] Pegasus signal strength: Hamlib reads `?S` (`tt550.c:1216`); we send `X`. K4 antenna count:
      Hamlib `K4_ANTS` is 4, ours 3. Pegasus `?S` and K4 antenna 4 done 2026-12-27 wave 6,
      mock-tested; the rest of this line stays open. Dummy `.exchange` swaps only frequencies where Hamlib swaps
      whole channels; `.toggle` is unreachable through `RigController` (no
      `supportedVFOOperations`).
- [x] TS-570 / TS-850 tone writes refused (Hamlib writes tone index + 1, reads 0-based; same open
      question as the TH-F6A). Done 2026-12-27 wave 6, mock-tested. Tones are stored numbered from 1 (`ts570.c:708-723`, `ts850.c:529-544`); `getMemoryChannel` reads from 1; `h` keeps the 0-based read.
- [ ] CSV: check the CHIRP-compatible column set against a real CHIRP export.
- [ ] Doppler: confirm on the IC-9700 that SAT mode transmits on Sub (routing follows Hamlib, not
      the CI-V manual); uplink retune while transmitting full-duplex is untested.
- [x] Re-run the coverage, level-diff and bridge-diff harnesses and publish new baselines. Done 2026-12-26 at Hamlib `ba5c3640c` on `e5f8e87`: 15 `Documentation/HAMLIB_*_2026-12-26.json` files, including the first committed diff-audit rows file (1904 rows, 525 MATCH; 524 before wave 5) and coverage (10690 rows: 4876 yes, 793 no; 4826 / 890 before). `hamlib-refused-rows.py` exits 0. Only verdict change against the committed baselines: IC-7100 `L IF` MATCH to INTENTIONAL. The Elecraft K4 `s` row is OURS-ERROR in the diff-audit file; a rerun of that radio gave VALUE-DIFF as before (one-off simulator timing). Originally:
      refusal codes for undeclared `l` moved from -11 to -1, and commit a dated
      `HAMLIB_DIFF_AUDIT_ROWS_<date>.json` after the next full audit.
- [x] Owner decisions: one home for user documentation (DocC or `Documentation/`); where the
      `Archived/` tests live; renaming easily-confused `RigController+*` extensions. All decided
      2026-12-28 and done 2026-12-29 wave 9 (ticked in the list above).
  - Decided 2026-12-26: (1) the rigctld bridge stays inside `RigControl`; revisit only at v2.0.0
    (moving it would break importers). (2) If a command is not supported by the radio, drop it
    even where Hamlib declares it (IC-7100 IF shift stays refused). (3) v1.7.0 waits for more
    backlog work and the operator retests.

**Wave 5 (2026-12-26), new open items:**

- [ ] Bench retests for wave 5:
  - [x] IC-7600 / IC-7100 `X` now sends split on, then `s`. Passed 2026-12-27 (receive only).
  - [x] IC-9700 satellite mode at connect, `V VFOA` / `V VFOB`, `F`, `S 1 Sub`, `I` / `X` answer RPRT -1.
        Passed 2026-12-27; `I` / `X` now write Sub (wave 8), passed 2026-12-28.
  - [ ] IC-7100 `startUnsolicitedUpdates()` with transceive on while polling. Polling passed
        2026-12-29; events need Transceive set in the radio's menu and a dial turn (operator).
  - [x] IC-9700 cross-tone channels, types 6, 8, 9. Bench 2026-12-30: the radio rejects types 4-9 in a `1A 00` write (0-3 are stored), so cross tones are read-only and refused unsent on a write.
  - [x] TH-D72A `\dump_state`; split (`S 1 VFOB`, `s`; is `VMC 0,0` accepted?); validator gate. Bench 2026-12-30: pass; `VMC 0,0` answers `?`; the func and parm masks were wrong (RIT / XIT, TIME) and are fixed.
  - [x] ID-51 `V VFOB` then `C 885`, `D 23`, `R +`, `O 600000`. Bench 2026-12-30: pass, with the wave 6, 8 and 9 VFO B checks; `R None` was refused and is fixed.
- [ ] Owner decisions:
  - [x] IC-9700 satellite-mode mode set on VFO B / Sub is refused; Hamlib sends `07 Dx`, `04`,
        `1A 03`, `1A 06`, `06`, `1A 06`. Decided 2026-12-28: implement in satellite mode only.
        Done 2026-12-28 wave 8, mock-tested. Also `1A 03` (width) after the `06`, as Hamlib; not
        Hamlib's `26 00` attempts (IcomCIVProtocol+SatelliteModeMode).
    - [x] Bench check on the IC-9700 in satellite mode: `M` after `V VFOB`, then `S 1 Sub`, `I`,
          `X` (mode and width land on Sub; Main unchanged). Done 2026-12-28 receive only, no
          operator; see `BENCH_RUN_SHEET_v1.7.0.md`.
  - [x] IC-9700 `v`: Hamlib answers RPRT -11, ours answers. Decided 2026-12-28: keep ours; the
        divergence is commented at the bridge's `v` handling (`ic9700.c:492-493` at ba5c3640c).
  - [x] Extend `HamlibRangeManifest` beyond 8 radios (128 of 139 radios would change; many Hamlib
        list-1 TX ranges are ITU Region 1 band plans). Decided 2026-12-28: stays at 8 radios
        (Hamlib's list-1 TX ranges are ITU Region 1 band plans).
  - [x] Decided 2026-12-28: QCX/QDX `l RAWSTR` / `l RFPOWER_METER_WATTS` answer RPRT -1, as
        rigctld; no additions list.
  - [x] The native-channel "one tone setting" refusal is `invalidParameter`, not
        `unsupportedOperation`. Decided 2026-12-28: stays `invalidParameter` (the record carries
        each setting, not two together); documented in the `setMemoryChannel(_:)` DocC.
- [ ] Leftovers:
  - [x] Split cache: repeated `S` still sends; `otherVFO` / `currVFO` names; FT-857 / FT-897 /
        FT-100 / TT-550. Done 2026-12-27 wave 6, mock-tested.
  - [x] `X` differs from Hamlib on the TS-590SG, FT-991A and FTDX-101D. Done 2026-12-27 wave 6,
        mock-tested. TS-590SG and FT-991A follow Hamlib; the FTDX-101D `X` differs only in the mode write (same class as `M`), no change.
  - [x] TH-D72 `S 1 VFOA` answers -11 where Hamlib answers -1. Done 2026-12-27 wave 6, mock-tested.
  - [x] IC-9700 `16 5A` sent twice. Not a bug in our split logic: it appears only after `s` reads
        `0F` from the Hamlib simulator, which answers a malformed frame (`FE FE E0 A2 0F FD 01 FD`);
        the stray bytes make the next exchange retry. A real IC-9700 answers well-formed. Left as a simulator artefact.
  - [x] Kenwood `AI` off at connect is not implemented. Done 2026-12-27 wave 6, mock-tested.
  - [x] Icom DCD has the same VFO-B refusal (`IcomCIVProtocol+DCD.swift`). Done 2026-12-27 wave 6, mock-tested.
  - [x] Explicit `.a` with VFO B selected writes the selected VFO on radios without select routing.
        Done 2026-12-28 wave 8, mock-tested. Icom-family radios with `requiresVFOSelection` false select
        the target, operate and select back (Hamlib `rig.c:2992-3001`, `3094-3100`); the selected VFO is
        still one bare frame (ID-51 common case unchanged). Xiegu G90 / X6100 / X6200 unchanged (Hamlib
        `0x25`, not modelled); Kenwood TH-family `FQ` still writes the selected band (Hamlib `th.c:218-221` refuses it).
  - [x] Receiver settings and DCD on the other VFO still refused on radios without select routing.
        Decided 2026-12-28 (#16). Done 2026-12-29 wave 9, mock-tested. They now select, operate and
        select back like frequency and mode (Hamlib `rig.c:5043-5055`, `7130-7139`, `tones.c:129-137`).
  - [x] FTX-1 DCS memory read and newcat `MR` P8 values 3/4 are dropped. Done 2026-12-27 wave 6,
        mock-tested. FTX-1 `h` reads `CN01` into `DCS`; P8 3/4 kept as Hamlib, refused in `getMemoryChannel`.
  - [x] Yaesu `NL` receiver digit is always Main. Done 2026-12-27 wave 6, mock-tested, FTDX-101D and
        FTX-1 only (Hamlib excludes the FTDX-101MP by name). Gap: Hamlib reads `VS;` at open; we start at A until a `V`.

**Bench recheck 2026-12-27 (receive only, no operator; IC-7100, IC-7600, IC-9700 USB and LAN):**
results are in `Documentation/BENCH_RUN_SHEET_v1.7.0.md`. Found and fixed: IC-9700 in-session `i` /
`x` in satellite mode. Still open from it:

- [x] IC-9700 satellite mode: in-session `I` / `X` after `S 1 Sub` answer RPRT -1; Hamlib master
      sends them (the `I` prefix depends on its current-VFO state; `X` writes the mode on Sub).
      Done 2026-12-28 wave 8, mock-tested.
- [ ] IC-9100 / IC-910H `i` / `x` in satellite mode follow different Hamlib paths; not modelled.
- [ ] Hamlib's extra `0F` / `16 5A` reads in `S 0` are not modelled.
- [ ] `V VFOA` on an IC-9700 in memory or DR mode puts it in VFO mode (`07 00`), as Hamlib; the
      bridge has no way back (`V MEM` answers RPRT -1).
- [x] K2 / K3-family `m` reads the filter width as Hamlib (K2: `MD;` `K22;` `FW;` `K20;`; K3, K3S,
      K4, KX2, KX3: `BW;`). Done 2026-12-27; the K2 prints `USB 1600` on the bench, as rigctl 4.7.2.
- [x] `RigctldEmulator`, `Bench170` and the validators refuse unknown arguments. Done 2026-12-27.
- [x] K2 `M <mode> <passband>` sends only `MD`; Hamlib picks `FW0000n` from the filter table
      `k2_open` builds by cycling modes and filters at connect (`k2.c:540-720`), which we do not do.
      Decided 2026-12-28: won't do; the scan changes the radio's mode and filter at connect. An
      opt-in scan could be revisited.
- [x] K2 `setIFFilter` sends basic `FWxxxx`, which selects the next filter (KIO2 rev E); it should
      be `K22; FW0000n; K20;`. Done 2026-12-28 wave 7, mock-tested. `.filter1`-`.filter3` are FL1-FL3;
      `getIFFilter` reads the filter number (FL4 reads as `.filter3`; `IFFilter` has no FL4).
- [x] K2 `m` leaves the radio at K20 and our K2 connect does not save the extension level; Hamlib's
      close restores it. Done 2026-12-28 wave 7, mock-tested. Connect sends `K2;` then `K20;`;
      disconnect sends the saved `K2n;`. A K2 that doesn't answer `K2;` still connects (Hamlib fails).
  - [x] Bench-check the new K2 connect / close bytes on the real K2. Done 2026-12-28, receive only:
        connect `K2;` → `K20;`, `m` still `USB 1600`, close `K20;` `AI0;`.
  - [x] Bench-check `setIFFilter` on the real K2. Done 2026-12-29 receive only: FL1-FL3 set and
        read back; the radio was put back on FL4 with the extended `FW00004;`.
- [x] Kenwood single-read queries throw `invalidResponse` on a reply with the wrong prefix;
      Hamlib skips it and reads again (`kenwood.c:680-707` at ba5c3640c), which also covers a late
      reply still on its way when the next command is written. Done 2026-12-28 wave 7, mock-tested:
      `KenwoodReplyMatching`, bounded by each backend's `.retry` (1 to 13); a timeout still throws
      where Hamlib writes the command again.
- [x] Check whether Elecraft, TH/TM/TH-D72, Hamgeek and (tr)uSDX need the same per-operation flush
      of stale input as Kenwood, against their Hamlib backends. Done 2026-12-28 wave 7,
      mock-tested: every one goes through `kenwood_transaction` in Hamlib, so Elecraft K2, K3, K3S,
      KX2, KX3, TH family, TM family, TH-D72/D74/D75, Hamgeek uSDX and (tr)uSDX got both the flush
      and the wrong-prefix reread (the QMX adapter's own queries too). The K4 got neither: Hamlib
      sends its queries through `k4_query` (`kenwood.c:1175-1215`), which our `ID`-boundary
      recovery already models. Loops with their own skip budgets (set `ID;` verification, TH-D72
      `BY`, PTT acks, connect probes, TH-F `OK` acks) read unchecked, as before.
- [ ] Under an extreme local load (load average 100-170: background `mediaanalysisd` plus 32 busy
      loops, 2026-12-28) single runs still tripped `keepsTheSessionAliveWithIdlesAndPings`,
      `staleFramesFromAPreviousClientAreDiscarded` (IcomLANSessionTests) and
      `aClientThatStopsReadingIsClosedAndOthersAreServed` (RigControlServerSendTimeoutTests).
      Not seen on CI; harden if they appear there.
- [x] Check the TCP and Icom LAN read loops for the same check-the-clock-before-the-buffer pattern
      fixed in `IOKitSerialPort`. Done 2026-12-28 wave 7, mock-tested: TCP reads take delivered
      bytes when their timer fires, Icom LAN frame reads wait for datagrams already received,
      chunked Icom reads (`nextIncomingFrame`) look again after the deadline.
- [ ] The Hamlib diff audit cannot open the K2 (or K4) simulator, so the K2 rows compare nothing.

**Wave 6 baselines (2026-12-27, Hamlib `ba5c3640c`):** 15 `Documentation/HAMLIB_*_2026-12-27.json`
files. No verdict got worse. Diff-audit MATCH 525 → 529 (IC-7300 / IC-7300MK2 `s`). Coverage: yes
4876 → 4882, refused rows 793 → 778 (Icom `get_dcd` on VFO B, Kenwood and FT-991 `X`). The Pegasus
`STRENGTH` / `RAWSTR` rows went from "yes" to "attempt": the coverage fake cannot give the 6-byte
unterminated `?S` reply Hamlib reads, so this is the fake, not the change. The other wave 6 split
fixes (FT-857 / FT-897 `s`, TH-D72 `S 1 VFOA`, repeat `S`, in-session `currVFO`) have no harness
row; they are covered by mock tests and single-process `rigctl` measurements only.

**Wave 6 (2026-12-27), new open items:**

- [x] `HamlibLevelManifest` still cites the 2026-12-01 catalog. Regenerating it gives the QCX/QDX
      Hamlib's TS-480 level masks (adds SLOPE_LOW / SLOPE_HIGH / BKIN_DLYMS, and METER set), which
      our Kenwood protocol does not serve for that model; the generator has no exclusion. Either
      serve them (unverified on a real QCX/QDX) or add an exclusion. Already wrong today: QCX/QDX
      `dump_state` advertises VOXDELAY but `L`/`l VOXDELAY` is refused. The (tr)uSDX would get a
      0/0 mask row (every `l`/`L` refused up front). Decided 2026-12-28: exclude. Done 2026-12-28
      wave 8, mock-tested: the generator has an `EXCLUDED` table (reason per radio and level) and
      the manifest is regenerated from `HAMLIB_CATALOG_2026-12-27.json`. QCX/QDX gets the TS-480
      row less VOXDELAY, SLOPE_LOW, SLOPE_HIGH, BKIN_DLYMS and METER; its `dump_state` no longer
      advertises VOXDELAY or IF, and `l RAWSTR` / `l RFPOWER_METER_WATTS`, which Hamlib does not
      declare for it, are now refused (RPRT -1). The (tr)uSDX keeps Hamlib's 0/0 row: it serves no
      level, so only the refusal codes change (`l` RPRT -1, `L` RPRT -11, as rigctld).
- [ ] TS-590: Hamlib does not resend `S` after a `V VFOB` in between (`kenwood.c:2165-2174`); we resend.
- [ ] Hamlib accepts a reverse split (`S 1 VFOA`) on the TS-590SG / FT-991 / FTDX-101D / FT-710 / KX3;
      not modelled.
- [ ] Our `S` on the IC-7300 / MK2 / IC-705 does not send the `07 00` RX select Hamlib sends while
      its current VFO is unknown.
- [ ] Hamlib's FT-991 `X` mode-cache skip (`ft991.c:672-677`) is not modelled.
- [ ] Check newcat `MR`/`MT` P8 values 3/4 against the FT-991A / FTDX-10 CAT manual (no manual in the repo).
- [x] Icom LAN send errors are not recorded against the socket; Hamlib's `send_raw` records them
      (affects only the reported loss reason). Done 2026-12-28 wave 7, mock-tested: reported as
      `.sendError` on the socket's event stream.
- [x] Hamlib fails a CI-V command at once when its send fails or the CI-V socket has an error
      pending (`network_session.c:2616-2620` at `ba5c3640c`); we send and wait out the timeout.
      Done 2026-12-28 wave 8, mock-tested: `RigError.serialPortError` (RPRT -6).
- [x] Pegasus `l RAWSTR` returns the S digit; Hamlib reads RAWSTR with `?X` (`tt550.c:1240`).
      Done 2026-12-28 wave 7, mock-tested.
- [x] newcat Yaesu `selectVFO` sends `FT2`/`FT3` (TX VFO) where Hamlib's `newcat_set_vfo` sends `VS`;
      so `V Sub` on the FTDX-101D moves TX, not the receive side (pre-existing). Done 2026-12-28
      wave 7, mock-tested. `VS0;`/`VS1;` on every newcat `set_vfo` model and the FTX-1; FT-991/991A
      send nothing (`ft991.c:1230`); FT-891 refuses `V`. Connect reads `VS;` (`rig.c:2179`) where
      `v` already did.
  - [ ] Not modelled from `newcat_set_vfo`: the `IF;` memory-mode check and `VM;` toggle, the
        frontend's `VS;` read that skips an unchanged VFO, and the skip while transmitting.
  - [ ] FTDX-10, FT-2000 and FT-450/450D lack `supportsReceiveVFOSelection` though Hamlib's table
        lists `VS` for them, so `v` and the connect-time `VS;` read are not done there.
- [x] QMX adapter connect sends an unverified `AI0`; Hamlib verifies it with `ID` (`qmx.c:480`).
      Done 2026-12-28 wave 7, mock-tested: `ID;` probe, then `AI0;` verified with `ID;`, and the
      connect fails if it is rejected. Hamlib's `VN` firmware read (`qmx.c:62`) is still not sent.
- [ ] Kenwood connect does not send Hamlib's `PS`, `FV`, `IF` reads; stays lenient where Hamlib fails
      the open (no `ID` answer, or `?`).
- [ ] Owner decisions:
  - [x] FTX-1 `dcsCode` holds Hamlib's raw code number 000-103, not the DCS code (matches rigctl `h`;
        decode would diverge). Decided 2026-12-28: keep Hamlib's number; documented on
        `NativeChannel.dcsCode`.
  - [x] `exportMemoryChannels` aborts on a channel refused with `unsupportedOperation` (newcat P8 3+,
        Icom tone-type); should it skip instead? Decided 2026-12-28: skip and report. Done 2026-12-28
        wave 8, mock-tested: listed in `skipped` and the new `MemoryExportReport.unreadable`.
- [x] Behaviour change on verified radios (IC-7100 / IC-7600): with split on, `s` keeps the last TX
      VFO (sticky, as Hamlib) instead of following the radio when split is toggled at the front panel.
      Decided 2026-12-28: accepted, as Hamlib; the front-panel retest stays in the bench sheet.
- [ ] Bench retests for wave 6: see "Retests still needed (operator)" in
      `Documentation/BENCH_RUN_SHEET_v1.7.0.md`.

---

## Phase 6 — Beyond-Hamlib differentiators

**Goal:** features Hamlib does not have or does poorly.

### 6.1 Spectrum scope streaming

- [x] IC-7300 waterfall data: parse 0x27 0x00 frames. Done 2026-12-25 wave 4, mock-tested (`27 00` sweeps reassembled from USB divisions or single LAN frames).
- [x] IC-7610 dual scope. Done 2026-12-25 wave 4, mock-tested (Main and Sub scope).
- [x] `AsyncStream<ScopeFrame>` API. Done 2026-12-25 wave 4, mock-tested: `startSpectrumScope()` on the IC-7300, IC-7300MK2, IC-7610, IC-7760, IC-7850/7851, IC-905, IC-9700 and IC-R8600 (Hamlib's scope caps); the IC-705 is refused (see 5.10.7).
- [x] No SwiftUI rendering shipped in the library — apps own
      the UI; we provide the data. Held 2026-12-25 wave 4: `ScopeFrame` is data only.

### 6.2 Satellite Doppler helper

- [x] IC-9700 main/sub VFO satellite tracking helper:
      given uplink frequency, downlink frequency, and Doppler
      offsets, set both VFOs and split atomically. Done 2026-12-25 wave 4, mock-tested: `DopplerCorrection`, `DopplerTracker`, `applyDopplerCorrection(_:routing:)` and `setSatelliteFrequencies(receive:transmit:routing:)`; satellite mode is set up in a separate `prepareSatelliteOperation(routing:)` step. See [SatelliteDoppler](Sources/RigControl/RigControl.docc/Articles/SatelliteDoppler.md).
- [ ] Verified on IC-9700 (we have it).

### 6.3 Memory channel set operations

- [x] Batch import/export memory channels as a `Codable` set with a
      versioned JSON form: done 2026-12-24 wave 2, mock-tested. The type is
      named `MemoryChannelSet`, not `MemoryBank`; there is no CSV form.
      `exportMemoryChannels` / `importMemoryChannels` on `RigController`.
- [x] Diff/merge helpers: `MemoryChannelSet.diff(to:ignoring:)` and
      `merging(_:onConflict:)`, done 2026-12-24 wave 2, mock-tested.
- [x] CSV interop (not done). Done 2026-12-25 wave 4, mock-tested: `MemoryChannelSet.csvString()`, `init(csv:)`, `importCSV(_:)`; column set not yet checked against a real CHIRP export.

### 6.4 Auto-detection — done

Hamlib leaves serial-port discovery to the user; this library
makes the radio side declarative. The shipped shape is
*targeted*, not exhaustive: the app tells SwiftRigControl which
radio (or radios) the user said they have, and discovery probes
ports until one answers correctly. That keeps total scan time
under a few seconds and avoids spraying every vendor's bytes at
every adapter.

- [x] `DefaultSerialPortEnumerator` walks `/dev/cu.*`, drops
      Bluetooth/debug entries, and ranks USB-serial adapters
      (FTDI, Silicon Labs CP210x, CDC-ACM) ahead of generic
      paths.
- [x] Per-vendor identify probes: Icom CI-V `0x19 0x00`
      addressed to the radio's CI-V address; Kenwood-family
      `ID;` for Kenwood, Yaesu, Elecraft, Xiegu, Lab599, Flex.
- [x] `RadioDiscovery.detect(_ radio:)` returns the first
      matching `DetectedPort`.
- [x] `RadioDiscovery.detect(_ radios:)` returns one
      `DetectedPort` per radio found, with port-exclusivity so a
      physical radio can't double-bind.
- [x] Port enumerator + probe function are protocols/closures
      injectable via `RadioDiscovery.init`, so apps can stub
      discovery for previews and tests can verify orchestration
      without `/dev/`.
- [x] 9 new tests covering single/multi detection, ordering,
      wrong-radio rejection, and the Kenwood `ID###;` parser.
- [ ] Ten-Tec identify probe (no standard query across the
      Orion/Legacy split; left as `.noResponse` for now). Wave 4: Hamlib has no Ten-Tec probe; `?V` / `?` replies are checked only by length and cannot name the model; needs a decision on shape-only matching.
- [x] Flex SmartSDR UDP discovery: `FlexRadioDiscovery` listens
      for the radios' VITA-49 broadcasts on UDP 4992 and returns
      `FlexRadioAnnouncement` values that map to the native slice
      definitions. Separate from serial-port discovery.
- [ ] Baud-rate fallback when `defaultBaudRate` doesn't answer
      (deferred — most users keep the documented default). Wave 4: needs API design: rate list source, opt-in parameter, and a new probe signature (public `RadioProbeFunction` has no baud argument).

---

## Out of scope (do not propose)

These are explicit non-goals. Reopen only with a strong reason.

- **Linux, iOS, visionOS, Windows.** macOS only. IOKit is fine.
- **Vintage / pre-CAT radios.** Not relevant.
- **Rotators, amplifiers, antenna switches as primary citizens.**
  Different domain; Hamlib's `rotctl` covers it.
- **DX cluster integration.** App-level concern.
- **Contest logging / QSO storage.** App-level concern.
- **Non-Foundation dependencies.** Zero-dependency is a feature.
- **Adding radio definitions without verification or Hamlib
  cross-reference.** Inflates the count, dilutes trust.

---

## Sequencing summary

```
Phase 0  Honesty pass                       (1 session, no risk)
Phase 1  Foundations                        (CI, evac, mock, deprecations)
Phase 2  Reactive state                     (the v2.0 headline feature)
Phase 3  Documentation as a product         (DocC + hosting)
Phase 4  Hamlib parity on verified radios   (depth, not breadth)
Phase 5  Architectural refinement           (capability traits, when ready)
Phase 6  Beyond-Hamlib differentiators      (spectrum, satellite, discovery)
```

Phases 0 and 1 are blocking. Phase 2 should ship before Phase 3
(no point documenting an API that's about to change). Phase 4 is
parallelizable per-radio. Phases 5 and 6 are pull-based — do
them when a concrete app need surfaces.

### Active parity execution plan

**Completion plan:** the remaining parity work is ordered into Milestones
0–9 in [PARITY_COMPLETION_PLAN.md](Documentation/PARITY_COMPLETION_PLAN.md),
approved 2026-12-01. Icom LAN control is in scope; Phase 6 follows parity;
hardware validation is opportunistic and does not block milestones.

**Release:** no interim releases. The Unreleased work and all milestones
shipped together as the parity release, **v1.5.0** (2026-12-10). New public
enum cases (`AGCSpeed.superfast`, targeted `RigctldCommand` antenna cases)
broke exhaustive switches, so it was a minor release, not a patch.

**Milestone 1 (2026-12-02):** the 18 upstream commits `3fd5b99`..`49d0aeb`
are ported or recorded as not applicable: K4 CAT boundary recovery and
verified writes, K3/K3S verified frequency/split/data-mode writes, K3 AGC/NB
reply forms, VFO-targeted K3 steps and FTX-1 Sub IF width. Reviewed
watermark is now `49d0aeb`.

**Milestone 2 (2026-12-02):** rigctld bridge framing now matches Hamlib
(16 → 76 of 122 identical framings, 44 differing only by Dummy features);
per-connection `vfo_opt`, VFO targeting, `get_vfo` readback, per-radio
`dump_state` masks, new info commands, Icom split mode and TM-D710 VFO
selection. See [bridge parity](Documentation/BRIDGE_PARITY_2026-12-02.md).

**Milestone 3 part 1 (2026-12-02):** Hamlib-unit levels for Icom, Yaesu
newcat and Kenwood families via `RigController.setLevel(_:value:)` and the
rigctld bridge; every frame Hamlib sends on 39 captured models matches. See
[level parity](Documentation/LEVEL_PARITY_2026-12-02.md).

**Milestone 3 part 2 (2026-12-03):** Kenwood-family SLOPE_LOW/HIGH with
Hamlib's slope tables; TONE/TSQL/LOCK on the binary Yaesus (write-only),
TM-D710/V71, TH-D7x, TH-F6A/F7E, Orion and FTX-1; TH-D75 VOX; the `BAL`
level name, unscaled Icom integer levels, IC-910H VOX delay and PiHPSDR
level reads. Refused level/function rows fell by more than half; see
[coverage 2026-12-03](Documentation/HAMLIB_COVERAGE_2026-12-03.md). Part 3
(TH-D7x/TH-F/Orion/FTX-1 levels, CSQL, newcat APF and the model-by-direction
audit) was done by 2026-12-07; see below.

**Milestones 4–7 (2026-12-06 to 2026-12-07):** `P`/`p` parameters and
`set_clock`/`get_clock`, VFO and scan operations (4); `E`/`e`/`h`/`H` memory
channels with native routines for every Hamlib backend that has them (5); CI-V
collision retry, TX meters, a SmartSDR TCP harness and serial and bridge
audits (6); Icom LAN control with a differential against Hamlib's `rigctl`
(7). Summary of what is differential-checked, mock-tested and still needs a
radio: [PARITY_STATUS_2026-12-07](Documentation/PARITY_STATUS_2026-12-07.md).
The live IC-9700 LAN check passed on the 2026-12-09/10 bench
([results](Documentation/RADIO_VERIFICATION_STATUS.md)). Milestone 8 (new
radios) is started.

**Milestones 3 part 3 and 9 (2026-12-07):** a model-by-direction audit of
130 models ([refused rows](Documentation/HAMLIB_REFUSED_ROWS_2026-12-07.md))
and a second simulator audit of 19 radios
([simulator audit](Documentation/HAMLIB_SIM_AUDIT_2026-12-07.md)), both
against Hamlib `8fbfedd`. Fixed: Icom stray replies, Icom function reads that
accepted any reply, PowerSDR/Thetis RIT/XIT switches; added `TRANSCEIVE` on
ten Icoms and the IC-910H band scope. Every remaining difference has a
disposition. The 39 rows to port from Hamlib source, the `U NR 1` decision and the 30
new-`Mode` rows are done (mock-tested only); what is left before v1.5.0 (release
steps needing the owner's approval) is listed in
[PARITY_STATUS_2026-12-07](Documentation/PARITY_STATUS_2026-12-07.md).

**Project review 2026-12-08 follow-ups (open, found while adding mock tests):**

- [x] **Icom `getMemoryChannel` can never succeed.** ~~`CIVFrame.parse` keeps
      `1A` as a one-byte command, so the `[1A, 00]` guard rejects every reply,
      and the `1A 00` layout was the library's own.~~ Fixed in v1.5.0
      (`c8b9f06`): the IC-7600 reads and writes the manual's `1A 00` record
      (p. 159) and accepts the one-byte `1A` reply; every other Icom uses
      Hamlib's channel emulation (`src/mem.c`), frequency and mode only.
      Unreleased: the IC-7300MK2 also uses its manual's `1A 00` record
      (p. 17, with split), both through `IcomMemoryContentLayout`. The
      IC-7100 and IC-9700 records lead with a bank / band byte that
      `MemoryChannel.number` cannot carry, so they stay emulated until an
      addressing API is decided. Mock-tested; bench row in
      `Documentation/PARITY_STATUS_2026-12-22.md`.
- [x] **Elecraft memory recall.** `setMemoryChannel` sends `MCnnn` and
      refuses channel 0. Hamlib's Elecraft backends have no `set_mem`, the
      KIO2 reference (K2) has no `MC` command, and `PS` is GET-only there.
      Check the K3 programmer's reference for the channel range.
      Fixed 2026-12-24: K3/K3S/KX2/KX3 accept 0 and 100-199 and refuse 200 and above (K3 Programmer's Reference rev. G4 p. 15); the K2 refuses with `unsupportedOperation`. Mock-tested only.
- [x] **K2 `setPower` is not clamped** on a direct protocol call (the
      K3 family clamps to 0...maxPower), so `setPower(-5)` sends `PC-05;`.
      `RigController.setPower` range-checks first. The K2 path is the
      hardware-verified one, so this needs a bench check before it changes.
      Fixed 2026-12-24: clamped to 0-15 W (`kenwood.c:4058-4060`). Mock-tested only; not re-benched.
- [x] **Icom power reads round down:** a 50% write (`01 27`) read back as 49%.
      Fixed 2026-12-22: `setPower(_:)` sends Hamlib's nearest code for
      percent / 100 (`icom_level_code`, `icom.c:3405-3418`), so 50% is `01 28`,
      and `power()` reads the nearest percentage of `(float) code / 255`; every
      whole percentage reads back unchanged. The other Icom percent levels
      (mic gain, compressor, monitor, VOX gain, IF shift in
      `IcomCIVProtocol+SecondaryLevels.swift`) still truncate both ways; see
      the open item below.
- [x] **Icom percent levels other than power truncate.** Fixed 2026-12-24: mic
      gain, compressor, monitor and VOX gain send Hamlib's nearest code
      (`icom.c:3405-3418`, `3781` at `ba5c3640c`) and read the nearest
      percentage, in the percent API and through the bridge (which had been
      using the whole-percent path for all four on Icom, not the Hamlib-unit
      one). `MONITOR_GAIN` is a Hamlib-unit level. Bench: section 8 of
      `BENCH_RUN_SHEET_v1.6.0.md`.
- [x] **Icom IF shift still truncates on read:** `setIFShift(50)` sends 127 and
      reads back 49. `RIG_LEVEL_IF` is not a 0..1 level in Hamlib, so it kept
      the old mapping; decide the right one.
      Fixed 2026-12-24: `setIFShift(_:)` sends the nearest code (50 is code 128) and `ifShift()` reads the nearest percentage; out-of-range values are refused. Mock-tested only.
- [x] **rigctld `power2mW` / `mW2power` differ from Hamlib outside the FTX-1.**
      Fixed 2026-12-22 (`HamlibPowerConversion`, table generated by
      `Scripts/generate-hamlib-power-table.py` from `rigctl -u` and the caps
      source at `814b01163`). Generic `rig_power2mW`/`rig_mW2power`
      (`rig.c:7462-7587`), `icom_*`, `newcat_*` (by the radio's `ID`), `k3_power2mW`,
      `k4_*` and `ft817_*` are ported, including `rig_init`'s RX-list-2 copy when
      RX list 1 is empty (IC-706/706MKII, TH-D72/D72A/D74, TS-950S/SDX, TT-550)
      and the positive `RIG_ETRUNC` (`RPRT 10`) of `mW2power` above the range.
      `Scripts/hamlib-power-diff.py` compares values and return codes for every
      serial catalog radio; see
      [PARITY_STATUS_2026-12-22](Documentation/PARITY_STATUS_2026-12-22.md).
      Divergence: Hamlib rigctld closes the client after `RPRT 10`
      (`rigctld.c:1659`); we keep it open.
- [x] **Track Hamlib release branches in the upstream watch.** The digest
      refreshed `master` only, so a fix landed only on `Hamlib-4.7` was missed.
      Done: the watch fetches the newest `Hamlib-X.Y` branch (depth 500), lists
      branch-only commits, flags a newer branch name, and keeps its own
      reviewed-commit marker; see
      [HAMLIB_PARITY_WORKFLOW](Documentation/HAMLIB_PARITY_WORKFLOW.md). The
      first differential cases from `Hamlib-4.7` (`e2a5e9c`) were all on master
      already and are handled: K4 TX-VFO `22f0c35`
      (`PARITY_COMPLETION_PLAN.md:109`), K3 AGC/NB `d0b184f` (:112), K3 steps
      `7d35955` (:113), K3 passband `e8d49c1` (:114), G90 SWR `f78a899fe`
      (`CHANGELOG.md:1037`). Original list: K4 TX-VFO preservation
      on receive-side queries, K3/K3S targeted tuning steps and applied
      passband readback, extended K3 AGC and NB replies, G90 invalid SWR reply.
      The watch-list mappings (IC-705/905/9700 own files, six LAN variants,
      shared LAN session and sequence-buffer sources) were fixed 2026-12-08.
- [x] **Run the parity harnesses in CI against a fresh Hamlib build.**
      `.github/workflows/hamlib-parity.yml` (weekly, Monday 15:00 UTC, and on
      demand with any Hamlib ref) builds Hamlib upstream and its simulators,
      runs the offline harnesses, and compares each with the newest committed
      baseline (`Scripts/hamlib-parity-compare.py`). Changed verdicts open or
      update one `hamlib-parity` issue. See
      [HAMLIB_PARITY_WORKFLOW](Documentation/HAMLIB_PARITY_WORKFLOW.md).
      Not run on pull requests: a run holds a macOS runner for about an hour.
- [x] **Re-run CI jobs that never got a macOS runner.**
      `.github/workflows/rerun-on-runner-shortage.yml` re-runs the failed jobs
      of a CI, CodeQL or Hamlib parity run (at most twice) when every failed
      job ran no step and carries GitHub's "not acquired by Runner" annotation.

**Hamlib reference:** parity is measured against Hamlib upstream master,
not a pinned revision (policy in `CLAUDE.md`). Re-run the differential
harnesses after pulling upstream when a backend we depend on changes.
The latest evidence was measured at `814b01163` (2026-12-22; see
[PARITY_STATUS_2026-12-22](Documentation/PARITY_STATUS_2026-12-22.md)).

Scope now includes every catalog radio and new CAT-capable releases. The
[catalog-wide execution plan](Documentation/PARITY_EXECUTION_PLAN.md) is the
current ordered backlog, with completion criteria, family sequencing and
new-radio intake. The historical four-radio parity goal remains a baseline.

Yaesu newcat now gates all public command entry points, connection lifecycle,
and internal dynamic-power bridge calls. Compound operations use internal
helpers under the same gate. Regression tests exercise competing frequency
reads, queued cancellation, malformed-reply recovery and disconnect. The
earlier split-only gate did not protect against ordinary competing calls;
other protocol families still need equivalent coverage.

Icom/Xiegu now shares the same boundary: all 301 public throwing CI-V
entry points, disconnect and both antenna bridge paths retain transaction
ownership. Internal helpers compose without reacquiring the gate, including
model-specific commands and mode/filter sequences. Twelve concurrency tests
cover wire ordering, preserved antenna options, queued cancellation,
failure recovery and lifecycle operations. The full suite reports 1,383
tests in 100 suites passing; hardware verification remains pending.
KenwoodProtocol and ElecraftProtocol now also gate all public commands
(77 and 73 throwing entry points respectively) and connection lifecycle
operations. Compound helpers retain ownership through receive-VFO restoration,
DATA submodes, antenna band selection, meter draining and K4 split setup.
Eleven additional concurrency tests cover ordering, rejection, restoration,
cancellation, transport failures and lifecycle calls. The latest full suite
reports 1,394 tests in 101 suites passing, with hardware suites skipped.
The separate THD72Protocol, THFamilyCAT and TMFamilyCAT actors now also gate
all 32 public throwing entry points and disconnect. Nine concurrency tests
cover 28 scenarios, including packed-record preservation, ordinary reply
ordering, band selection, busy-status draining, failures, cancellation and
lifecycle calls. The latest full suite reports 1,403 tests in 102 suites
passing; hardware suites remain skipped without configured serial ports.
The portable, FT-100, FT-847 and FT-1000MP/FT-920 Yaesu adapters now also
gate all 52 public command entry points and their connection lifecycle
calls. Eight concurrency tests cover 30 scenarios, including fragmented
status replies, ACKs, satellite routing, mode/filter and clarifier writes,
cancellation and recovery. FT-847 queries now flush stale input after failed
reads under the same gate. The latest full suite reports 1,411 tests in
103 suites passing; hardware suites remain skipped.

Native SmartSDR, QMX, uSDX and both Ten-Tec actors now also gate their 54
public throwing entry points and disconnect calls. Eighteen concurrency tests
cover 35 scenarios, including sequenced reply/status ownership, QMX delegated
commands versus meters/probes, uSDX release replies, legacy mode-cache/tuning
dependencies, failures, cancellation and lifecycle operations. The full suite
reports 1,429 tests in 106 suites passing; hardware suites remain skipped.
This completes the transaction-boundary implementation pass for all 16
current physical protocol actors. Per-model wire behavior, controller-level
composition and hardware verification remain separate parity work.

The 2026-11-30 catalog refresh now maps all 137 entries against freshly built
Hamlib `49d0aeb` and measures 10,637 operation-directions on 129 serial entries,
with the eight native SmartSDR TCP slices explicitly unprobed. Read/write
directions and local/attempted/accepted paths remain distinct. Original ID-52
defaults/value commands and the Orion II catalog identity are now independently
corrected. The common receiver-setting API/bridge and model-specific DCD paths
cover Icom/Xiegu, Kenwood/Elecraft, Yaesu text/binary and Ten-Tec adapters.
The full Swift suite passes 1,491 tests in 114 suites; hardware remains pending.
See the [receiver-setting implementation and remaining work](Documentation/RECEIVER_SETTINGS_PARITY_2026-11-30.md)
and [per-model catalog](Documentation/RECEIVER_SETTINGS_CATALOG_2026-11-30.json).
The preserved operation audit remains a pre-implementation baseline, not a
current parity percentage.

The upstream digest now detects added C files in every Hamlib radio vendor
directory and model registrations inside existing source files. Offline
fixtures run in the watch workflow. Manufacturer announcements remain a
separate review task for products without a Hamlib backend.

The remaining parity work is ordered so that mock-testable protocol
changes land before hardware sessions:

1. **Refresh measured coverage.** *(Done for v1.5.0:
   [HAMLIB_COVERAGE_2026-12-07](Documentation/HAMLIB_COVERAGE_2026-12-07.md).)* Re-run the catalog-to-Hamlib mapping and
   model/operation matrix now that all current physical engines have CAT
   transaction boundaries. Use the refreshed gaps to prioritize remaining
   targeting, capability and controller-composition fixes; require equivalent
   transaction ownership and regressions for newly added protocol engines.
**Hamlib digest `75706af`..`c615128f2` (2026-12-14):** 64 upstream commits triaged in
[PARITY_STATUS_2026-12-14](Documentation/PARITY_STATUS_2026-12-14.md).

- [x] Icom single-`FE` replies and shortened echoes on serial (`1d925e133`). Mock-tested;
      bench regression check pending.
- [x] Elecraft K4: transverter range (`c7f2f3f0a`), nominal power scale (`d5b95d29e`),
      split mode, mute and VOX receiver scope (`5ea476381`).
- [x] QRP Labs QMX aligned with Hamlib's own `qmx.c` (`cd545fb9f`, `0c7609ec3`,
      `fa018a65c`).
- [x] FTX-1 checked `PC`/`EX` exchanges, resync, power and offset rounding, and ENAVAIL with
      no head.
- [x] rigctld `get_vfo_list` terminator (`11a3d065b`) and `set_ant`/`get_ant` range checks
      (`c615128f2`).

Decisions still open from the digest:

- [ ] **K4 `OM` `P` meaning.** Hamlib takes `P` to mean the PA is fitted (110 W scale);
      without it the scale is 10 W. If a stock 100 W K4 doesn't report `P`, power above
      10 W is refused. Confirm on a K4. Also decide whether to cache `OM` at connect, as
      Hamlib does, instead of reading it on every power call. Checked 2026-12-25 wave 4: our reading matches Hamlib (`elecraft.c:222`, `k3.c:2458`); needs a K4. Caching `OM` at connect is an owner decision.
- [ ] **FTX-1 lower `PC` read-back** (`9c1ad5fac`, `ce7af9e01`). Should it be checked
      against the MAX POWER menus? Hamlib also probes the battery limit by writing power.
      This ties to the open FTX-1 head-detection decision. Wave 4: Hamlib checks against EX0305/EX0307 and probes the battery limit by writing power (`ftx1_audio.c:753-890`); blocked on the no-power-changing-probe decision.
- [ ] **QMX:** SSB filter width (needs a passband API, so a minor release), `preferredDataMode`
      (`.usb` or `.dataUSB` = `MD6`), mode/VFO cache invalidation after split changes, and
      bridge `S` with an explicit RX token of VFOB. Wave 4: no unambiguous additive change. Passband needs API; `preferredDataMode` is an owner decision; Hamlib's cache invalidation after split (`qmx.c:361,393,436`) belongs to `RigController`.
- [x] **rigctld bridge** ([BRIDGE_PARITY_2026-12-22](Documentation/BRIDGE_PARITY_2026-12-22.md)):
      - a send timeout for clients that stop reading (Hamlib 2 s);
      - the extended-mode header on parse errors;
      - `set_channel` prompts;
      - `w`/`W` raw passthrough (`765904d4a`), off by default (rigctld always serves it),
        `allowsRawCommands: true` to opt in;
      - `get_modes` / `get_mode_bandwidths` (`11a3d065b`).
- [x] Harness: `hamlib-bridge-diff.py` counts blank lines and sorts the `dump_caps` mode list.
      82/128 match, 42 capability, 4 DIFF (`dump_caps`, `get_modes` mode count).
- [ ] Bridge follow-ups (`get_modes` Narrow/Wide and the `dump_state` filter list done 2026-12-24
      wave 2, mock-tested, see 5.10.7; the rest open): `+M FOO 0`/`+X FOO 0`/`+R x` answer
      `RPRT -1` where rigctld answers `RPRT 0`, `+L FOO 1`/`+U FOO 1` `-4` where it answers
      `-11`, `+l FOO`/`+u FOO` `-4` where it answers `-1`; `set_channel` drops tokens left on
      the last field's line (done 2026-12-25 wave 3, mock-tested; still open after a refused value, see 5.10.7); bench `w`/`W` on the IC-7100 and K2.

**Hamlib digest `c615128f2`..`814b01163` (2026-12-22):** 55 upstream commits triaged in
[PARITY_STATUS_2026-12-22](Documentation/PARITY_STATUS_2026-12-22.md). Owner decisions:
out-of-range levels are refused on every vendor; the K3S is detected from `OM`; the K4 noise
blanker follows the selected receiver.

- [x] Icom 0..1 levels as the nearest code, values off 0...255 refused (`fc2ef3320`); bridge
      refuses them on every vendor.
- [x] Icom LAN drops packets addressed to another client (`5e30a4cdb`).
- [x] IC-7760 attenuator 24/36/45 dB (raised by `5a33af2cb`).
- [x] Elecraft K3S dB attenuation (`5a880dd70`), `AI` restore (`e910b7f5e`), K3/K3S squelch
      from `IC` (`28189d1ab`), K4 `NB$` and reply forms (`d9940a8a7`).
- [x] `HamlibChannelNames` regenerated for the IC-905 scope-edge levels (`2ff314973`).

Follow-ups from this digest:

- [x] Icom/Xiegu `RFPOWER` through the bridge sends Hamlib's code (0.5 → `14 0A 01 28`) and
      reads `(float) code / 255`; `.rfPower` is an Icom Hamlib-unit level.
- [x] The bridge no longer raises `RFPOWER` below 0.05 to 0.05, or reports a low reading as
      0.05; no Hamlib backend does.
- [x] Kenwood (`kenwood_set_level`, `kenwood.c:4020`), K2 and Yaesu newcat (`newcat.c:4168`)
      `RFPOWER` under the model's `level_gran` minimum (0.05 on most, 0.025 on the FTDX-101MP,
      5/255 on the FT-450/FT-2000/FTDX-5000/FTDX-9000) is refused with `RPRT -1`, and the models
      without Hamlib RFPOWER get `RPRT -11` (`HamlibRFPowerLimit`).
- [x] Newcat `RFPOWER` rounds `val / step` (`newcat.c:4180`) where we truncated watts. Fixed
      2026-12-22: `L RFPOWER 0.507` sends `PC051;` (1/200 step on the FTDX-101MP). The
      FT-450/FT-2000/FTDX-5000/FTDX-9000 keep watts against Hamlib's 1/255 step (their manuals
      take watts); that divergence stays documented.
- [x] The 17 long-standing level DIFF rows, explained 2026-12-22 (PARITY_STATUS_2026-12-22):
      - Yaesu `ANTIVOX` (simulator artefact): simyaesu always answers `ID0570;`
        (`simyaesu.c:140`), so Hamlib used the FT-991 menu for every model
        (`newcat.c:243-271`). With the relay's `id=` quirk every row matches.
      - TS-590S/SG `SLOPE_LOW 300`/`SLOPE_HIGH 2400` (harness artefact): one-shot `rigctl` has
        no cached mode, so `kenwood_find_slope_filter_for_frequency` (`kenwood.c:3899-3955`)
        treats 300 Hz as a raw index and refuses it. After a `m` read in the same session Hamlib
        sends `SL04;`/`SH07;`, our bytes.
      - FT-991 `BKIN_DLYMS` (Hamlib bug, ours kept): `ft991.h:57` advertises the level but
        `newcat_set_level` has no case for it (`newcat.c:4972-4973`, `RPRT -1`). We send
        `SD0300;`, the milliseconds form Hamlib's own `BKINDL` path writes on the FT-991
        (`newcat.c:4655-4669`).
- [x] FTDX-101D/FTDX-10 `RFPOWER` DIFF rows (simulator artefact): simftdx101 answers `PC50;`
      unpadded (`simftdx101.c:202`) and newcat's set-validate compares the read-back exactly,
      giving "Protocol error". With the relay's `pc3` quirk Hamlib sends `PC050;`/`PC051;`, ours.
- [x] (Closed, declined: the owner decided on 2026-12-24 not to file upstream reports.) Upstream reports: FT-991 `BKIN_DLYMS` has caps but no set/get case; rigctld drops the
      client after the positive `RIG_ETRUNC` from `mW2power` (`rigctld.c:1659`).
- [x] Elecraft K3/K3S/KX2/KX3 `RFPOWER` as `PCnnnr` over `k3_get_maxpower`, set and read
      (`k3.c:2673-2676`, `3048-3075`), with K22 selected at connect and restored at disconnect.
- [ ] Bench: a K3/KX3 owner should confirm `K22` at connect and `PCnnnr` writes.
- [x] IC-R75 `PBT_IN`/`PBT_OUT` in Hz on set and read (`icom.c:3767-3777`, `4951-4968`), in
      `setLevel` and the bridge.
- [x] Bench: rigctld `L AF 0.5` on the IC-7100/7600/9700, repeated IC-9700 LAN opens, K2
      connect/disconnect (`AI` restore). Passed, benched 2026-12-24, see RADIO_VERIFICATION_STATUS.

2. **Close capability boundaries.** Finish the per-model Icom level
   manifest, verify preamp and antenna claims against each Hamlib model
   and manual, and keep unverified controls rejected before writing.
   Seven AGC tables now have verified mappings, including R75 superfast
   and X6200. X6100 OFF/FAST are implemented; its conflicting code 2/3
   documentation still needs a firmware-specific trace or correction.
3. **Add the missing common APIs.** *(Done in v1.5.0: receiver settings,
   DCD and rigctld memory channels; see CHANGELOG `[1.5.0]`.)* Implement tuning-step access,
   repeater shift and offset, CTCSS/DCS values, DCD, and rigctld memory
   operations behind capability traits. Each vendor slice gets wire
   fixtures before it is added to the catalog's advertised support.
4. **Finish upstream drift checks.** Re-run the Hamlib diff audit after
   each upstream review, compare changed command tables and capability
   masks, and record whether each change is ported, irrelevant, or waiting
   on documentation.
5. **Run hardware validation.** Use the existing validators and a local
   Hamlib rigctld bridge for the IC-7100, IC-7600, IC-9700, K2, Yaesu
   split targets, and the Kenwood meter targets. Only promote claims after
   set, readback, and failure behavior are observed.
6. **Take deferred work in dependency order.** Complete band stacking,
   keyer memories, scan speed/resume, spectrum streams, satellite Doppler,
   richer D-STAR, and new radio definitions only when their wire formats
   and hardware targets are available.

---

## Development principles

1. **Hamlib is the reference.** Cross-check before shipping.
2. **Hardware-verify before claiming "supported."**
3. **Zero warnings, zero dependencies.**
4. **Swift 6 strict concurrency, actors over locks.**
5. **Files under ~500 lines; split along feature seams.**
6. **Public symbols get DocC comments.**
7. **Update ROADMAP, CHANGELOG, README, and `Documentation/` after
   every commit** (see `CLAUDE.md`).
8. **Depth on supported radios over breadth of definitions.**

---

*73 de VA3ZTF*
