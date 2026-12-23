# Parity completion plan (approved 2026-12-01)

> **Completed.** Milestones 0–9 shipped together as **v1.5.0** (2026-12-10).
> The Milestone 7 live IC-9700 LAN check passed on the 2026-12-09/10 bench
> ([results](RADIO_VERIFICATION_STATUS.md)). Work after the release is tracked
> in `ROADMAP.md` and the upstream-digest triage in
> [PARITY_STATUS_2026-12-14](PARITY_STATUS_2026-12-14.md) and
> [PARITY_STATUS_2026-12-22](PARITY_STATUS_2026-12-22.md). The plan below is
> kept as the record of what the release covered.

Sources: `ROADMAP.md` (87 open items), `PARITY_EXECUTION_PLAN.md` (P01–P21),
`HAMLIB_COVERAGE_2026-11-30.md` (gap matrix), and open Hamlib digest issues
#58, #62, #66, #68, #70. This document orders the remaining work. The P-number
backlog in `PARITY_EXECUTION_PLAN.md` still defines completion criteria;
each milestone below names the P items it closes.

## Decisions (2026-12-01)

1. **Icom LAN control is in scope** (Milestone 7). The IC-9700 is the only
   LAN-capable radio available locally.
2. **One release at the end.** No interim releases. All milestones land on
   `main` through PRs and ship together as the parity release.
3. **Phase 6 differentiators come after parity**: scope streaming, Doppler
   helper and memory-bank import/export.
4. **Hardware validation is low priority.** Implementations ported from
   Hamlib upstream, with wire fixtures and differential agreement, are the
   acceptance bar. Hardware checks are opportunistic and never block a
   milestone. Verification status stays honest: only hardware-exercised
   radios are called "verified" (`CLAUDE.md` policy unchanged).

## Ground rules (unchanged)

- Track Hamlib upstream master; rebuild the reference before each milestone.
- One vertical slice at a time: protocol → controller → rigctld → wire
  fixtures → differential → docs. No family-wide inference from one model.
- An "unsupported" result is not parity. Keep the reason and the evidence
  needed visible.
- Every milestone ends with a full build/test, a CHANGELOG entry, ROADMAP and
  status updates, and a PR merged to `main`.
- Acceptance bar: Hamlib upstream behaviour (or a cited manufacturer table
  where Hamlib is silent or wrong), wire fixtures, and differential
  agreement. Hardware is not required.

## Milestone 0 — Re-baseline and housekeeping (small; do first)

Why first: the gap matrix was measured at `ec027bb`, before DCD, receiver
settings and antenna routing, so it overstates gaps such as `get_dcd` (85),
`set_ts` (65) and the CTCSS/repeater rows. Planning against it would waste effort.

1. Merge the duplicate Unreleased `Added`/`Fixed` blocks in the CHANGELOG
   (no release yet; see Decisions).
2. Rebuild `.build/HamlibParityReference` at upstream HEAD. Re-run
   `hamlib-coverage.py --directions` on current `main` to produce
   `HAMLIB_COVERAGE_<date>.md` and JSON. That becomes the measured backlog
   for Milestones 2–6.
3. Close stale ROADMAP items, verifying each:
   - §5.7 TM-D710 checklist (implemented as `TMFamilyCAT`).
   - §3.2 DocC plugin (in Package.swift; CI builds DocC).
   - §5.10.4 split mode `X`/`x` (Kenwood FR/CB and Yaesu VS restore now exist;
     confirm with fixtures, then close or narrow the item).
   - §4.5 side-by-side `rigctl -m 2` check, now possible with the local
     reference build (run it, then close).
4. Digest triage. #58/#66/#68 appear fully ported or reviewed; confirm and
   close them. Record a **reviewed-implementation watermark** distinct from
   the notification watermark, as `PARITY_EXECUTION_PLAN` requires.

## Milestone 1 — Upstream catch-up (small–medium)

**Reviewed-implementation watermark: `75706af` (2026-12-08).** Previously
`8fbfedd` and `bdd8272` (2026-12-07), `3ac2ed3` (2026-12-03) and `49d0aeb`
(2026-12-02). Every upstream commit up to `75706af` has been ported, recorded as
already matching, or deferred with a reason. The notification watermark (the
digest issue marker) is separate.

Review of digest #82 (`49d0aeb..75706af`), 2026-12-08. The reference build
(`.build/HamlibParityReference`) was rebuilt at `75706af` for it. Commits
already in the tables below are not repeated except where the outcome changed.

| Commit(s) | Area | Outcome |
| --- | --- | --- |
| `7f22515` (with `f4acdda`, `49e08d4`) | FTX-1 `power2mW` / `mW2power` now scale by head (`ftx1_audio.c:1020-1046`): 10 W field, 100 W SPA-1 or unknown | Ported 2026-12-08: the bridge reads `PC;` for the head, falls back to 100 W when it can't, and rounds to the nearest mW. Battery field heads (6 W) are read as 12 V, as for `RFPOWER` |
| `f4acdda` `49e08d4` | FTX-1 `tx_range_list` power by head; 70 cm maximum 20 → 50 W | No conversion depends on them (FTX-1 has its own `power2mW`). Only `dump_state`'s TX-range power columns would differ; we print one flat range for every radio (Milestone 2, P16) |
| `24d4b23` `75706af` | IC-7760 network model: no `IQ_RX` stream; status now hardware tested | Not applicable: our Icom LAN transport carries CI-V only, no audio or I/Q |
| `f5472f2` | Whole scope lines over the network (frame buffer was 256 bytes) | Already matched: each UDP datagram is received whole, with no frame-size cap |
| `1e10be1` | No async reader thread on a network rig | Not applicable: no C reader thread; LAN frames arrive through the session |
| `416e957` | RIT/XIT documentation | No code change |
| `67fb464` `c679072` | `\get_vfo_list` separator | Matched 2026-12-08 (owner decision): Hamlib now ends the list with a space, the separator and `\n`, so plain mode prints `VFOA … MEM \n\n`, `+` mode `VFOs: … MEM \n\nRPRT 0\n` and `;` mode `VFOs: … MEM ;\nRPRT 0\n` (captured from `rigctld -m 1` at `75706af`). We print the same framing; the VFO names themselves still come from our capabilities |

Review of `bdd8272..8fbfedd` (6 commits):

| Commit(s) | Area | Outcome |
| --- | --- | --- |
| `c24b6de` `8fbfedd` | FTX-1 head and power-scale recovery after a failed startup probe; strict `PC` reply parsing | Already matched: we read `PC;` before each power or meter operation, cache no head and reject malformed replies |
| `67fb464` `c679072` | `\get_vfo_list`, `\get_modes`, `\get_mode_bandwidths` printed a stray byte | No change: we do not implement the mode commands; `\get_vfo_list` compared in the digest #82 table above |

Review of `49d0aeb..bdd8272` (the 19 commits after `49d0aeb`; commits in the
older ranges were reviewed in the CHANGELOG's upstream-review entries):

| Commit(s) | Area | Outcome |
| --- | --- | --- |
| `db99ad4` `04dc309` | K4 confirmation deadline | Ported 2026-12-07: one monotonic deadline across readbacks, late replies discarded (`8866e22` is its C test) |
| `a2c0cdb` | Icom network login rejection | Already matched: `authenticationFailed` for `0xfeffffff`, `loginRejected(code:)` otherwise |
| `90ff190` `7f22515` `f4acdda` | FTX-1 RF power meter by head | Meter ported (`8047959`). Maximum power by head type not ported: needs an open-time head probe |
| `49e08d4` | FTX-1 transmit range maximum | Not ported with the above |
| `8091334` | `\get_modes` printed twice | Not applicable: we do not implement `get_modes` (`RPRT -11`, same on every call) |
| `9798ce3` | Elecraft split-off keeps VFO B | Already matched, rechecked 2026-12-08: our KX2/KX3 split-off sends `FR0` `FT0` only and never writes VFO B; K3/K3S/K4 use their own verified setters, as in Hamlib. Open difference, not from this commit: Hamlib's KX2/KX3 split-on also copies VFO A's cached frequency to VFO B and skips the write when split is already on (`kenwood.c:2244-2270`); we send `FR0` `FT1` only. Copying would overwrite a VFO B the application set first, so it is left for a decision |
| `988b0ed` `3ac2ed3` | Icom C frame-buffer sizing | No wire change, rechecked 2026-12-08: `IcomCIVProtocol.receiveFrame` reads to `FD` with no length cap, so frames over 199 bytes already arrive whole (`3ac2ed3`); we have no runtime USB echo probe (echo is per command set), so `988b0ed` has no counterpart |
| `f01f424` `934c4dd` | ACLog backend | Not in the catalog |
| `c52906d` `1b47b60` `f62e2c0` `d04393e` `912717f` | CM108, rigctld UDP, C timing helper, tests | No library analogue |

Outcome for the 18 commits `3fd5b99`..`49d0aeb` and older carried items:

| Commit(s) | Area | Outcome |
| --- | --- | --- |
| `98700ea` | K4 CAT exchange tracking/recovery | Ported: ID-boundary recovery after interrupted K4 exchanges (`ElecraftProtocol+CATBoundary.swift`) |
| `8963b31` | K4 verified frequency/split | Ported: read-first, single send, two matching readbacks; `FT`-only split (`+K4Verified.swift`) |
| `44bdd6c` `22f0c35` | K4 split prep; FT-based TX VFO | Already matched; combined path now uses the verified writes |
| `de5b1a2` | K4 sync after raw exchanges | Not applicable: no raw CAT passthrough API |
| `e49e472` `aa6c530` | K3 verified split/frequency/data mode; band-recall delay | Ported (`+K3Verified.swift`), plus upstream `reverse_audio_data` readback |
| `d0b184f` | K3 K22 AGC / NB reply forms | Ported |
| `7d35955` | K3 VFO-targeted steps | Ported at protocol level (`performVFOOperation(_:vfo:)`); rigctld VFO-token retention is Milestone 2 |
| `49d0aeb` `e8d49c1` | K3 split routing cache; passband cache after mode write | Already matched: controller reads split/VFO B uncached and does not cache passband |
| `4a9adfd` | Icom frames between echo and reply | Recorded as not affected on 2026-12-02 (frames parsed from their own bytes). Corrected 2026-12-07: its skip of a data frame that does not carry the command sent (`frame.c:438-454`) was not ported, and the simulator audit showed the reads after a stray frame going wrong; ported. CI-V collision retry (`frame.c:343-367`) done in Milestone 6 (2026-12-06) |
| `45d56a1` | Refused get_vfo erasing shared caps | Not applicable: no shared mutable caps in Swift |
| `f3d4e6a` `d7818b9` | FT-2000 AGC caps | Already matched (OFF/FAST/MEDIUM/SLOW/AUTO) |
| `dcd9013` | FTX-1 Sub `SH` width | Ported: `setIFFilter(_:vfo:)` / `getIFFilter(vfo:)` |
| `5194047` `41c2cfa` | Icom scope parsing | Phase 6 (no scope parser yet) |
| `46caa5f` `7fa28e6` `e32ca83` `eecfbd0` | Icom network backend | Milestone 7 |
| `14c618f` | truSDX backend | Milestone 8 |

## Milestone 2 — Split and bridge semantics (P04, P16; medium)

- Split memory routing (Kenwood/Yaesu): represent memory TX/RX instead of
  throwing, or document a deliberate API limit.
- Remaining split setters/readers: Icom/Xiegu beyond IC-7610 (restore
  selection after a temporary switch), Elecraft (with Milestone 1's K3/K4
  fixes), TS-950S/SDX (manufacturer evidence first).
- Review the three RX-B/split-off differential differences and decide
  whether each is intentional or a fix.
- P16: current-VFO reporting, requested TX VFO, passband arguments, and
  capability masks in `dump_state`/`dump_caps` vs Hamlib.
- `\chk_vfo` always answers 1; Hamlib rigctld answers its `vfo_opt`, 0 by
  default (`rigctl_parse.c:6217`). Default to 0, add `\set_vfo_opt`, and
  keep VFO-argument parsing for clients that enable it. Check WSJT-X and
  fldigi behaviour in both modes against the reference daemon.
- rigctld command surface: Hamlib's table has 115 commands
  (`rigctl_parse.c` `test_list`). Audit each against our parser (long name
  and short code) and implement or document the rest. Found by the
  Milestone 0 side-by-side run, which also fixed `\get_lock_mode`.
- TM-D710/TM-V71 `selectVFO` is a silent no-op; Hamlib uses `BC c,p`
  (`tmd710.c:1995, 2037`). Implement it or reject it explicitly.
- Generic split frequency: Hamlib's `rig_set_split_freq` enables split
  first when it is off (`rig.c:4908-4925`); ours writes VFO B only, except
  on Elecraft K3/K3S/K4 (Milestone 1). Decide per family.
- VFO-token retention in the bridge: the parser discards every leading VFO
  argument, so `G VFOB UP` (and other targeted operations) cannot reach
  `performVFOOperation(_:vfo:)`. Retain the VFO where the protocol can
  target it; reject it where it cannot.

**Outcome (2026-12-02):** Hamlib reply framing, per-connection `vfo_opt`,
VFO targeting, `get_vfo` readback, capability-based `dump_state` masks,
info/combined-split commands, Icom split mode, generic split-frequency
enable, TM-D710 `BC` selection and the TS-950 split decision. Follow-ups:
Hamlib-format `dump_caps` content; `get_rig_info` / `get_modes` /
`hamlib_version`; a fuller Dummy radio (tuning step, repeater, tones,
antenna, VFO ops, DCD) so the bridge differential can compare values.

## Milestone 3 — Levels and functions (P05, P13; large, per family)

Largest measured `no` rows, re-ranked by Milestone 0's refresh:
VOXDELAY (~56 entries), BKINDL (~42), ANTIVOX (~38), PBT_IN/PBT_OUT (~29),
BAND_SELECT (~30), plus AGC_TIME, NOTCHF, and remaining Icom/Xiegu preamp/
attenuator claims (per-model manual check; G90 continuation).
Order: Icom/Xiegu → Yaesu newcat → Kenwood/Elecraft → others.
X6100 AGC codes 2/3 stay blocked pending a firmware trace.

The TH-D72/TH-D72A and TM-D710/V71 AIP paths now have menu-preservation,
band-selection and rigctld-mask fixtures. TS-450S/690S/850S and IC-R8600
AIP paths also have wire fixtures. Milestone 3 remains open: the remaining model and
direction audits, P05 capability checks and differential validation are not
complete. The latest full suite has 3,051 passed and 57 skipped.
Icom DSQL is now implemented through rigctld as a three-state function;
its out-of-range behavior is documented in the December 4 coverage report.
Kenwood TS-480/590/890S/2000 BC2 now has wire and bridge fixtures.
Yaesu rigctld NB and NB2 readbacks now distinguish the two noise-blanker modes.
TH-D74/D75 SQL has read/write fixtures; TH-D72 SQL is read-only pending
evidence resolving the reference setter's use of the power command.
TH-D72/D74/D75 VOX gain, TH-D75 audio gain, TH-D74 attenuator, TH-F6/F7
squelch, VOX gain and attenuator, and TM-D710/V71 squelch have wire and
bridge fixtures; the coverage report records reference discrepancies.
The Orion level/function backend now covers main-receiver AF, RF, SQL,
ATT, PREAMP, AGC and Hamlib NR/NB mapping, plus transmit VOX gain, power,
microphone gain, compression and CW speed/pitch. TM-D710/V71 power, reverse
and scan resume and TH-F6/F7 beat shift have fixtures. Hamlib master
`9798ce38` was built in a separate temporary checkout on 2026-12-05; its
Yaesu and Ten-Tec source files are unchanged from `49d0aeb`, while the
Kenwood and Icom changes include transaction and split/transport work that
still requires a broader upstream review.
Pegasus now has binary level writes and cached level/function readbacks,
including VOX hang timing and failure-path fixtures. RX-320 AF and AGC use
the binary attenuation and AGC commands documented in the
[RX-320 programmer guide](https://www.radiomanual.info/schemi/RX/Ten-Tec_RX-320_programmers_guide.pdf#page=6).
The receiver does not query these settings, so reads return the last successful
write or Hamlib's initial value; IF and CW pitch remain to be audited. The 129-model
[December 6 refresh](HAMLIB_OPERATIONS_HEAD_2026-12-06.json) uses that
current Hamlib checkout and the rebuilt Swift client. It measures command-path
acceptance, not wire equivalence or hardware correctness; generic probe values
can also be invalid for integer-valued controls. IC-R75, IC-R8600 and IC-R9500
receiver CW pitch now has model-specific CI-V wire fixtures. An FT-991A differential against
`9798ce38` identified NR rounding, which now follows Hamlib's single-precision
calculation, and a VOXDELAY readback discrepancy: the Swift conversion uses
tenths of a second and matches the milliseconds specified in the [Yaesu CAT
manual, page 17](https://yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FT-991_CAT_OM_ENG_1612-D0.pdf#page=18).
The FT-991/991A setter also caps its wire value at the documented 3000 ms.
Many simulator queries time out, so that differential does not establish
hardware behavior. K4 MUTE now uses Elecraft's AF-gain emulation: zero gain
reads as muted, and an unmute request toggles the gain only when it is zero.
The coverage probe now uses
integer examples for KEYSPD and VOXDELAY when Hamlib reports a generic 0...1
range; Pegasus no longer reports those two setters as refused.
`BKIN_DLYMS` now has millisecond wire and bridge fixtures for TS-2000,
TS-480SAT/HX and TS-590S/SG, using the `SD` command documented in the
[TS-2000 manual](https://www.kenwood.com/usa/Support/pdf/TS-2000-Owner-Manual.PDF#page=144),
[TS-480 command reference](https://www.kenwood.com/i/products/info/amateur/ts_480/pdf/ts_480_pc.pdf#page=20)
and [TS-590 command reference](https://www.kenwood.com/i/products/info/amateur/pdf/ts_590_g_pc_command_e.pdf#page=25).
FT-991/991A and FTX-1 also implement `BKIN_DLYMS` directly; FTX-1 selects
the nearest documented discrete timing instead of querying keyer speed.
TH-F6/F7 VOX delay now uses the seven `VXD` settings in the
[protocol specification](https://manualzz.com/doc/61707247/kenwood-th-f6a--th-f7e-service-manual);
250 and 750 ms read back as 3 and 8 tenths because the Hamlib unit is an integer.
Hamlib's TH-F backend declares this level but does not implement it.
TH-F6/F7 RFPOWER now uses the selected band's three ordinal power settings;
the normalized value denotes their ordering rather than measured watts.
Icom IC-746/746PRO/7400 and IC-756PRO/PROII/PROIII RTTY filtering uses
`16 49`, with function-mask and wire fixtures (see the
[IC-746PRO command table](https://www.radioamatore.info/attachments/1302_IC-746PRO_user_manual.pdf#page=109)).
IC-705, IC-7300/MK2, IC-7610, IC-7760, IC-905, IC-9700 and IC-R8600
receiver-overflow status is read-only over `15 07`, or `15 18` on IC-R8600,
with separate get/set capability-mask and invalid-reply fixtures. The
[IC-R8600 guide](https://adradiocoms.com/files/icom/files/not-IC-R8600_GUIDE_ENG_CI-V_0-en.pdf#page=3)
uses `15 18`; Hamlib's generic Icom getter sends `15 07` for that model.
For the binary Yaesu models, Hamlib advertises BAND_SELECT on FT-100,
FT-817/818, FT-847 and FT-1000MP variants without a level setter in their
backend; FT-857's setter handles ATT and PREAMP only. Those advertised rows
therefore do not by themselves establish a working band-selection command.
Hamlib's Icom IC-7000/7200/746 family and Xiegu X6100/X6200 declarations
also include ARO, but the generic Icom function switch has no ARO case;
the Xiegu backend explicitly marks ARO as unimplemented.
The K4 ATT probe uses Hamlib's advertised 10 dB value; the K4 implementation
rejects that value because the radio uses 3 dB steps. This is a model-specific
capability discrepancy, not an absent attenuator implementation. Yaesu XIT
query timeouts now retain their transport error instead of being reported as
unsupported; invalid replies are rejected separately.
The refresh predates overflow-status and MON additions. TS-2000, TS-480SAT/HX and TS-590S/SG MON now use the `ML` level command,
with readback and model-specific wire fixtures. As in Hamlib, enabling MON
sets level 1 and disabling it sets level 0.
The IC-703 keyer capability is enabled for its documented pitch, speed and
break-in commands. Its new break-in fixture also exposed and corrected a
shared Icom CI-V response parsing problem. The refresh predates that fix.
The same CI-V framing audit corrected preamp readback and the NB, NR,
auto-notch, repeater tone, tone squelch, compressor and VOX Boolean getters;
their fixtures validate both state and subcommand.
The IC-R8600 preamp is limited to off/on and its attenuator to 0, 10, 20 and
30 dB, as documented in its CI-V command table; other values are rejected
before writing and invalid responses are rejected on read.
Rigctld keyer-only capability bits are now gated by each radio's keyer
capability; separate receiver pitch levels remain advertised when implemented.
TS-570D/S FAGC uses `GT002` (fast) and `GT004` (slow), with validated
readback and a function mask matching the radio's command table.
TS-450S/TS-690S TONE now uses the documented `TO` command with validated
readback and matching function masks.
Jupiter AF, RF, SQL, ATT, IF and AGC now use model-specific binary writes and
fixed-length reads. The [Jupiter programmer guide](https://www.dj0ip.de/app/download/5818098871/538%2BProgrammers%2BReference%2BGuide.pdf#page=9)
defines RF gain inversely (0 is maximum); this implementation follows the
guide instead of Hamlib's inconsistent RF set/get scaling.
Negative IF values use signed two-byte big-endian encoding inferred from the
guide's signed range and two-byte format; hardware verification remains open.
Jupiter frequency, mode and signal-strength paths were also switched to native
`*`/`?` commands, because the guide warns against mixing those commands with
the legacy receiver command set.
Jupiter NB/NR/ANF use fixed-length binary read-modify-write fixtures that
preserve the other controls. The NR/ANF query-field order follows behavior
reported in Hamlib for firmware 1.330; the programmer guide describes a
different order, so independent hardware/firmware confirmation remains open.
Eagle preamp, attenuator, AGC, RF power, noise reduction and auto-notch now
use the commands and ranges in the [Eagle programmer guide](https://www.tentec.com/wp-content/uploads/2016/05/tt_599_program_ref_v1.001.pdf#page=8).
Its NR uses `RMNN`, distinct from the Orion backend's NB mapping.
Pegasus normalized level writes and VOX/ANF/NR functions now have binary
wire fixtures; their readback is local, as documented in the coverage report.

Upstream catch-up to `bdd8272` (2026-12-06): `9798ce3` (Elecraft split-off no
longer overwrites VFO B) already matches, since our split-off sends only `FR0`/`FT0`.
The four FTX-1 commits are ported where they apply: the RF power meter table and
head-dependent scaling (`YaesuCATProtocol+TXMeters.swift`). Head-dependent power
clamping already existed. Battery-versus-12 V head detection and the tx range list
are not ported, because they need an open-time probe that changes radio power.
`8091334` (`\get_modes` called twice) is in the rigctld follow-ups for Milestone 2.

## Milestone 4 — Parameters and control operations (P14; medium)

BACKLIGHT (~32 entries), clocks/time set, remaining VFO operations and
scan operations from each model's Hamlib masks, in measured order.
`setScanSpeed`/`setScanResume` and band-stack registers stay deferred unless
a model has manufacturer evidence and a safe readback.

## Milestone 5 — Memory channels (P12; large)

Gap: `set_mem` (~86), `set_channel`/`get_channel` (~81), `get_mem` (~42).
Only Icom, Kenwood, Elecraft and Yaesu newcat implement memory today, using
generic layouts.

1. Audit per-model memory layouts against manuals: channel ranges, empty
   channels, split/tone/name fields.
2. Add safe read/write/clear with packed-field preservation and transaction
   ownership.
3. Add rigctld `E`/`e` and `\set_channel`/`\get_channel` with Hamlib channel
   framing, plus bridge fixtures.
4. Phase 6.3 (`MemoryBank` import/export) follows after the parity release.

## Milestone 6 — Meters, keyer, transports (P15, P17; medium)

- Remaining TX meter and keyer models from the refreshed matrix
  (`HAMLIB_OPERATIONS_HEAD_2026-12-06.json`: 56 refused `meter` rows over 23
  radios). Done 2026-12-06: Kenwood TS-850S and TS-870S SWR/ALC; Yaesu FT-817/818/857/897 RFPOWER, SWR, ALC and watts; Ten-Tec Orion, Orion II,
  Eagle and Jupiter SWR. FT-100 meters and levels; FT-1000MP `RFPOWER`/`COMP`/`MICGAIN`/`CWPITCH`. TH-D75 `RAWSTR`; FTDX-101D/MP `TEMP_METER`. Not ports: TS-890S `TEMP_METER` and FT-847UNI (Hamlib ENIMPL), TS-450S/690S (Hamlib's generic
  `kenwood_get_level` has no SWR/ALC case) and Pegasus SWR (no case in
  `tt550_get_level`). **The refused `meter` rows are closed**; the
  the SmartSDR harness, serial framing audit and TCP bridge behaviour audit are done.
- ~~Native SmartSDR TCP harness~~ **Done 2026-12-06.**
  `Scripts/hamlib-smartsdr-diff.py` runs all 8 slices against a fake
  SmartSDR server ([evidence](HAMLIB_SMARTSDR_DIFF_2026-12-06.md)). The
  per-read `sub slice` was removed 2026-12-07 (subscribe once, drain pushed
  status). Open from it: `get_mode` reports a nominal passband instead of the
  slice's `filter_hi`.
- ~~Serial framing/baud/flow-control variants~~ **Done 2026-12-06.**
  `Scripts/hamlib-serial-audit.py` compares all 128 serial catalog radios with
  Hamlib's declared line ([evidence](HAMLIB_SERIAL_AUDIT_2026-12-06.md)); the
  TS-850S, IC-92D and RX-320 definitions were corrected. The IC-7760's
  115200 default is intentional (Hamlib `8b35f35`). Open: Hamlib
  `write_delay`/`post_write_delay` (44 radios) has no library setting; deferred
  until a real radio shows a failure.
- ~~TCP bridge behaviour~~ **Done 2026-12-06.**
  `Scripts/hamlib-bridge-connection-diff.py` (30 byte-stream scenarios,
  [evidence](HAMLIB_BRIDGE_CONNECTION_2026-12-06.md)): `Q` quit, tab-separated
  arguments, final line without newline at EOF and invalid-UTF-8 replies were
  fixed; 10 differences are intentional. Not covered: idle timeouts,
  half-open connections, write back-pressure.
  **Milestone 6 is complete** apart from the open items noted above.
- ~~Icom CI-V collision handling~~ **Done 2026-12-06.** Hamlib reads to `FD`
  or `FC` and resends the command on a collision, up to 20 times at 500 ms
  (`frame.c:343-367`). `IcomCIVProtocol.receiveFrame` now resends while the
  echo is expected and throws `.busy` afterwards (`frame.c:523`).
  `IcomCollisionRetryTests`; mock-only.

## Milestone 7 — Icom network (LAN) control (large; in scope)

Hamlib upstream now has IC-705/7300MK2/7610/7760/905/9700 network backends
(about 7.5k lines of C: UDP session, sequencing, retransmission and
reordering). This is significant for modern radios and needs only the
Network framework (no new dependency). Proposed: CAT-only over LAN first, as
a new `SerialTransport`-compatible transport reusing `IcomCIVProtocol`.
Audio and scope streaming would come later. ~~A design doc comes before
code.~~ Design doc written 2026-12-07: `ICOM_LAN_DESIGN_2026-12-07.md`
(slices 7a-7e; owner decided API shape = additive init and licence credit = yes on 2026-12-07; the other four stand at their recommendations). **7a done 2026-12-07:** packet codec and sequence tracking, vectors generated from Hamlib's own C (`Scripts/icom-lan-vectors/run.py`). **7b done 2026-12-07:** fake radio (`FakeIcomRadio`), session handshake, `IcomLANTransport`, `IcomLANConfiguration`/`IcomLANError`, `RigController.init(radio:transport:)`; 19 session tests. **7c done 2026-12-07:** receive-side sequence tracking (duplicates dropped, gaps re-requested, resync), per-socket liveness, opt-in auto-reconnect with backoff, `lossReason`; 12 recovery tests against a fault-injecting fake (loss, duplicate, reorder, restart, silence, refusal, close during reconnect). Timing is shortened real time, not a virtual clock: the sockets are real loopback UDP, so only the pure sequencing rules (`IcomLANSequencingTests`) use injected time. **7e done 2026-12-07:** reference rebuilt (`rigctl` reports `49e08d4`, source `bdd8272`; lists 3095-3100), `Scripts/hamlib-icom-lan-diff.py` (3 scenarios MATCH), one library fix (stream close send sequence), evidence `HAMLIB_ICOM_LAN_2026-12-07.md`. **Milestone 7 is done in software; a live IC-9700 check is open.** Versioning: every addition is source-compatible (new types, an additive initialiser, no `ConnectionType` case), so **v1.5.0** stands, not v2.0.0-alpha. **7d done 2026-12-07:** the six models share one scenario set (`IcomLANModelTests`), `--icom-lan` in `HamlibDiffClient` and `RigctldEmulator`, network twins noted in `hamlib-coverage.py`. Port all six Hamlib network models (IC-705, IC-7300MK2, IC-7610, IC-7760,
IC-905, IC-9700). Acceptance is a UDP fixture server replaying the Hamlib
session/sequence/retransmit behaviour. The IC-9700 is available for an
opportunistic live check.

## Milestone 8 — New radios (P21; continuous)

truSDX (`trusdx.c`) added 2026-12-07, definition-only
([evidence](HAMLIB_TRUSDX_DIFF_2026-12-07.md)). ID-50, ID-5200 and IC-R15 still wait for Hamlib
backends. Each needs official manuals, a catalog mapping, wire fixtures and
honest status.

## Milestone 9 — Catalog-wide differential (P19; after each milestone)

Re-run the split, antenna and receiver harnesses and the catalog
`hamlib-coverage.py` after Milestones 1–6. Every mismatch is fixed or
documented as an intentional difference.

## Hardware track (P20; low priority, opportunistic)

Locally verifiable on the verified radios (IC-7100, IC-7600, IC-9700, K2):

- `HARDWARE_CHECK_v1.2.19.md` (DATA modes, AGC, `setPower`).
- IC-7600 CPY/dual watch/PREAMP and antenna RX option.
- IC-7100 RIT/XIT, IC-9700 XIT.
- `.dataAM`.
- K2 split and 8-N-2 re-verification.
- Icom echo behaviour after the `4a9adfd` audit.
- Milestone 7 LAN control on the IC-9700.

Everything else (FT-2000 `setReceiveAntenna`, Yaesu/Kenwood split, K3/K4,
Flex, FTX-1, TH-D75, QMX/uSDX, etc.) waits for field reports. These
radios keep "definition-only" status in the meantime.

## Explicitly deferred (not scheduled; reasons stay in ROADMAP)

`getTemp()`, keyer memory slots, band-stack registers, K22-at-connect,
FT-817/857 EEPROM writes and richer D-STAR operations. Phase 6
differentiators (scope streaming including the Icom scope fixes, Doppler
helper, `MemoryBank` import/export) start after the parity release.

## Release

A single parity release ships once Milestones 0–9 are complete. Versioning:
**v1.5.0** if every API addition is source-compatible apart from the
already-flagged new enum cases. Reserve **v2.0.0-alpha** only if Milestone 7
forces a scope-changing transport API rewrite (see `CLAUDE.md` versioning
policy). Milestone 7's design doc must state which applies.

## Progress

| Milestone | Status |
| --- | --- |
| 0 Re-baseline and housekeeping | Done 2026-12-01 ([coverage](HAMLIB_COVERAGE_2026-12-01.md)) |
| 1 Upstream catch-up | Done 2026-12-02 (watermark `49d0aeb`) |
| 2 Split and bridge semantics | Done 2026-12-02 ([bridge parity](BRIDGE_PARITY_2026-12-02.md)) |
| 3 Levels and functions | Done 2026-12-07 apart from the ports listed in [status](PARITY_STATUS_2026-12-07.md) ("Left before v1.5.0"). Parts 1–2 done 2026-12-03 ([level parity](LEVEL_PARITY_2026-12-02.md), [coverage](HAMLIB_COVERAGE_2026-12-03.md)). Part 3: per-family wire fixtures (APF, VOX delay, CSQL, ARO, Orion, TH-D7x, FTX-1, `USB_AF_INPUT`, `SYNC`, `TRANSCEIVE`, IC-910H scope), and the model-by-direction audit of 130 models against `8fbfedd` ([refused rows](HAMLIB_REFUSED_ROWS_2026-12-07.md)): every refused operation Hamlib writes for is fixed, deferred, intentional, waiting for a manual or radio, or listed as a port. Hardware checks remain for everything but the four verified radios. |
| 4 Parameters and control | Done 2026-12-06 apart from the deferred items listed here (Icom `P`/`p` differential added 2026-12-07; other families wire fixtures). Parameters (`P`/`p`): Icom backlight, beep, keylight, screensaver, time, AFIF*, keyer type via generated `IcomParameterManifest` (wire fixtures; no differential). TH-F6A/F7E beep, lamp and APO (`th.c`) added. TH-D72/D72A APO and TH-D74 read-only TIME added. Clocks (`set_clock`/`get_clock`) done for 13 Icom models and the TH-D75. Open: TH-D72 TIME (reply layout unknown), TM-D710/V71 BACKLIGHT/BEEP/APO done (`MU` read-modify-write); Yaesu/Kenwood BANDSELECT (string parameter), Icom ANN/BANDSELECT/APO, clocks (`set_clock`: Icom and TH-D75 done; Hamlib's Anytone D578 clock is out of scope), FT-817/857/897 TOGGLE done. Kenwood HF CPY/TUNE/UP/DOWN/BAND and Elecraft UP/DOWN/TUNE aligned to Hamlib masks (bare `MC`/`MR` removed). Remaining VFO and scan operations (each needs a Hamlib source check first): Orion/Orion II UP/DOWN/TUNE done. Source checks: the FT-1000MP lists TO_VFO/FROM_VFO/CPY/UP/DOWN in `vfo_ops` but has no `.vfo_op`, so there is nothing to port; FTX-1 `ftx1_vfo_op` handles only CPY/XCHG/BAND/FROM/TO/TUNE (UP/DOWN/MCL are advertised but unreachable) and already matches for VFO A, and its TUNE is done (`AC123;`/`AC103;` from `PC;`/`VE4;`/`EX0301/0307` reads at tune time, `FTX1TuneTests`); Pegasus `tt550_tune` is a power/mode/PTT/LDG sequence (deferred). Still open: FROM_VFO/TO_VFO for Orion and Eagle (need `set_mem`/`get_mem`, the rigctld `E`/`e` commands), SCAN VFO (Kenwood-text and Yaesu newcat done, 24 models; Icom already had it; rigctld `g ?` and the Yaesu channel/direction argument done; Hamlib's `dump_state` does not print `scan_ops`; PiHPSDR VFO scan and IC-7760 selected-memory scan flags added after auditing every measured "no" scan row against Hamlib source, the others (SDR-Console, FT-1000MP) are advertised but unimplemented upstream), `dump_state` `vfo_ops` (done: real mask from capabilities). **Milestone 4 close-out, deferred with reasons:** BANDSELECT (Hamlib resolves a string through each model's `parm_gran` band list and then compares the list index to `RIG_BAND_*` constants, `newcat.c:6925-6990`, so exact parity needs a string-parameter API plus a differential first), Icom ANN (a speech-announce action whose rigctl value is an enum string; `RIG_ANN_OFF` actually sends announce-all, `icom.c:7812`, `ic7300.c:920`) and APO, Orion/Eagle TO_VFO/FROM_VFO (blocked on Milestone 5 memory), Pegasus tune, TH-D72 TIME. |
| 5 Memory channels | Done 2026-12-06 for every Hamlib backend with native channel routines ([status](PARITY_STATUS_2026-12-06.md); the library's own `setMemoryChannel` store/clear API and VFO-target `h` on TH-D7x remain). Slice 1 done: `set_mem`/`get_mem` (rigctld `E`/`e`) for Icom, Kenwood-text (incl. TS-990S and the `IF`-based models), newcat `get_mem` and FTX-1, gated by the generated `HamlibMemoryManifest`. Audit finding for the next slices: the existing `setMemoryChannel`/`getMemoryChannel` on Yaesu, Kenwood and Elecraft only send `MC` (a select, not a store) and fabricate the channel from the VFO; the Icom helper encodes channel numbers little-endian, but `icom_set_mem` and the Hamlib channel commands use big-endian BCD. Slice 2 done: rigctld `h` (`get_channel`), Hamlib's `generic_save_channel` emulation (mem.c:355/828) over the bridge getters, `dump_chan` framing (rigctl_parse.c:5053) checked against the reference output, with `HamlibChannelManifest` (each radio's chan_list caps, generated) and `HamlibChannelNames` (level/function names by bit). Known limits: this library has no memory-VFO, so memory channels are read via `08 <ch>` on Icom or `TO_VFO` where declared, else RPRT -12; repeater offset, step, CTCSS and DCS have no getter (print 0); backends with their own `get_channel` (IC-7400, IC-746PRO, PiHPSDR, others) answer RPRT -11. Hamlib's `H` needs the per-channel caps to parse a multi-line body (`rigctl_prepare_channel`, rigctl_parse.c:1159) and on emulated radios only rewrites the VFO, so it is deferred. Slice 3 done: Orion/Orion II/Eagle `set_mem`/`get_mem` (local state, `tt565_set_mem`) and the TO_VFO/FROM_VFO ops they unblock (the M4 deferral is closed). Slice 4 done: rigctld `H` (`set_channel`) with caps-driven body lines and `generic_restore_channel` (see CHANGELOG for the refusals). Slice 5 done: `newcat_set_mem` (channel validation read, `MC%03d`, `VM`). Slice 6 done: TH-F6A/F7E, TH-D72/D72A/D74/D75 and TM-D710/V71 `set_mem`/`get_mem`. Slice 7 done: native newcat `get_channel` (`SupportsNativeChannelRead`, rigctld `h`); Slice 8 done: socket tests for the `H` body lines. Slice 9 done: FTX-1 native `get_channel` (`MR` plus the `CN` tone fetch). Slice 10 done: Kenwood TS-450S/570D/570S/690S/850S/940S (`kenwood_get_channel`) and TS-2000/TX-500 (`ts2000_get_channel`) native reads. Slices 11-12 done: TH-F6A/F7E (`th_get_channel`) and TM-D710/V71 (`tmd710_get_channel`) native reads. Slice 13 done: IC-746PRO and PiHPSDR native reads. Still native-only and unported: TH-D72/D72A/D74/D75 (`thd72_parse_channel` reads tone numbers at FO offsets that disagree with `KenwoodFOLayout`'s field layout for the D72, so the wire format needs a measurement or a second source before porting), IC-7400 (no backend in the current Hamlib source), IC-R75, and every native `set_channel` except the FTX-1's the newcat Yaesu family's, the Kenwood HF radios' the Kenwood handhelds' and the IC-746PRO's (slices 15-22: TH-D72/D72A/D74/D75 reads (memory channels only; VFO-target `h` on them is unported) and the D75 write, IC-R75 reads and writes; IC-7400 has no Hamlib backend, so nothing to port; slice 14 fixed the Icom channel-number endianness in the content commands). Open: Paragon `set_mem` (Paragon is not in the catalog, so skipped), native `get_channel` content reads and the Icom channel-number endianness fix, empty-channel and packed-field handling, bridge fixtures. |
| 6 Meters, keyer, transports | Done 2026-12-06 apart from the open items in its section ([status](PARITY_STATUS_2026-12-07.md)) |
| 7 Icom LAN control | Done in software 2026-12-07; mock- and simulator-tested only, live IC-9700 check open ([design](ICOM_LAN_DESIGN_2026-12-07.md), [evidence](HAMLIB_ICOM_LAN_2026-12-07.md), [status](PARITY_STATUS_2026-12-07.md)) |
| 8 New radios | Started: DL2MAN (tr)uSDX added 2026-12-07, definition-only ([evidence](HAMLIB_TRUSDX_DIFF_2026-12-07.md)); ID-50, ID-5200 and IC-R15 wait for Hamlib backends |
| 9 Catalog-wide differential | Done 2026-12-07 against `8fbfedd` apart from the [status](PARITY_STATUS_2026-12-07.md) list: [re-measurements](REMEASUREMENT_2026-12-07.md), [level frames](HAMLIB_LEVELS_2026-12-07.md), [`P`/`p`](HAMLIB_PARAMETERS_GET_2026-12-07.md), the [simulator audit](HAMLIB_SIM_AUDIT_2026-12-07.md) (second run: every difference fixed or given a disposition) and the [refused-row audit](HAMLIB_REFUSED_ROWS_2026-12-07.md) |
