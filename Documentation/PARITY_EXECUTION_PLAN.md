# Catalog-wide parity execution plan

Updated 2026-11-30. Scope: every current catalog entry, plus newly released
CAT-capable radios. This supersedes the earlier four-radio limit for parity
work. Hardware verification remains a separate status from implementation.
See the [current status report](PARITY_STATUS_2026-12-07.md) for a concise
summary and the limits of the historical inventory.

The ordered milestones that close this backlog, and the 2026-12-01 scope
decisions (Icom LAN in scope, single parity release, hardware opportunistic),
are in the [parity completion plan](PARITY_COMPLETION_PLAN.md).

## Completion criteria

Track parity per **model, operation, direction, and transport**. A shared
protocol conformance or an ACK from a permissive simulator is not enough.
Each applicable operation needs:

- A recorded Hamlib upstream revision and/or manufacturer protocol reference.
- Accurate model capabilities, units, ranges, VFO/receiver targeting, and
  firmware/optional-hardware restrictions.
- Working Swift API and corresponding rigctld command where Hamlib has one.
- Wire tests for valid input, malformed replies, rejection, and unsupported
  operations; multi-command paths also need restoration and concurrency tests.
- A recorded verification state: missing, implemented, wire-tested,
  hardware-tested, awaiting documentation, or not applicable with a reason.

Do not count an intentional unsupported result as implemented parity. Keep
the reason and required evidence visible until the gap is resolved.

## Ordered implementation backlog

| ID | Work | Completion evidence | Current status |
| --- | --- | --- | --- |
| P01 | Refresh the catalog-to-Hamlib model mapping, aliases and firmware variants | Every catalog entry maps to a precise backend or has an explicit manufacturer-only reference | 137 entries mapped against 49d0aeb; original ID-52 address/value commands independently checked and Orion II label corrected; other shared-variant/manual audits remain |
| P02 | Generate a current model/operation gap matrix | Separate Swift API, rigctld, wire and hardware coverage; preserve unsupported-direction distinctions | Re-measured 2026-12-01 on current `main` ([report](HAMLIB_COVERAGE_2026-12-01.md)): bridge gaps 1,410 → 623, wire-accepted 4,388 → 4,694; 8 TCP slices still unprobed (Milestone 6); independent Swift API/wire/hardware evidence still pending |
| P03 | Serialize direct library CAT operations | Ordinary reads/writes cannot interrupt split, mode/filter, antenna-option or meter transactions; cancellation and failures release ownership | Implemented and concurrency-tested across all 16 current physical protocol actors; per-model operation audits remain separate |
| P04 | Complete split targeting | Honor requested RX/TX VFOs, query actual routing, restore temporary selections on success/failure, reject replies for the wrong receiver | Partial; getter corrections, strict status checks, Yaesu ST TX routes, TS-890 FT/TB and TS-570/480 FR/FT reads, TS-990 TB reads/CB-TB writes and ten Kenwood FR/FT setters, TS-940 SP toggles and TS-570 FR-only disable tested; explicit split profiles separate routing from level formats. Bridge rejects unimplemented reverse targets/receive prefixes before writes. Memory routing, other setters and remaining families still need audit; see [split status report](SPLIT_STATUS_PARITY_2026-11-30.md) |
| P05 | Finish level/function capability manifests | Model-specific read/write sets, correct preamp/attenuator stages and scaling, no undocumented writes | Partial; Icom/Xiegu audit pending |
| P06 | Resolve missing AGC mappings | Verified model-specific tables for eight Icom/Xiegu models | Seven complete speed tables including R75 superfast and X6200 OFF/FAST/SLOW/AUTO; X6100 OFF/FAST mapped, codes 2/3 blocked by contradictory primary documentation. Software wire/bridge tests pass; firmware-specific X6100 trace and hardware validation remain. See [AGC audit](ICOM_AGC_PARITY_2026-11-30.md) |
| P07 | Complete antenna routing | Model/band restrictions, RX option preservation, receiver selection and optional antenna hardware | Catalog command paths audited and mapped; 137 entries/49 multi-input declarations, two read-only and two fixed-port paths, one manufacturer exclusion. New receiver/RX APIs and bridge metadata tested. Firmware-specific unknown routes, hardware checks and broader receiver restoration remain explicit; see [completion report](ANTENNA_COMPLETION_2026-12-01.md) |
| P08 | Add tuning-step API and bridge | Per-mode/per-model Hz-to-wire tables, advertised-step validation, rigctld set/get tests | Implemented common API/bridge and mapped CI-V, packed Kenwood, Yaesu and Ten-Tec paths; IC-718 read and IC-F8101 tables remain evidence exceptions |
| P09 | Add repeater shift and offset API and bridge | Separate shift direction and offset magnitude, validated model-specific encoding and bounds | Implemented with model/band units, target checks and packed-field preservation; UNI offset remains explicitly unavailable |
| P10 | Add CTCSS/DCS value API and bridge | Encode/decode tone and squelch values independently, polarity where supported, exact allowed lists | Scalar value API/bridge implemented with model tables and enable semantics; IC-7200 null-list hooks remain evidence exceptions; polarity selection is not in the scalar Hamlib-compatible API |
| P11 | Add DCD/squelch-status API and bridge | Correct status sources and unsupported behavior per model | Model/link mappings for 87 catalog entries; strict payload and receiver checks, controller discovery and bridge framing implemented; hardware pending |
| P12 | Audit memory layouts and add rigctld channel operations | Per-model memory encoding, channel limits, empty-channel handling, safe read/write/clear and bridge fixtures | Existing generic layouts require audit first |
| P13 | Complete DSP and secondary levels | PBT input/output, notch frequency, AGC time, IF filtering, scan settings and remaining applicable Hamlib levels | Partial |
| P14 | Complete parameters and control operations | Menu settings, remote power, clocks and remaining applicable functions/VFO/scan operations | Compare each model's Hamlib masks; fill gaps in measured order |
| P15 | Complete meters and keyer operations | Correct receive/transmit conditions, calibration, units, text boundaries and firmware restrictions | Most current slices wire-tested; remaining models and hardware pending |
| P16 | Complete protocol response and bridge semantics | Current-VFO reporting, requested TX VFO, passband arguments, capability masks, response codes and framing match observed behavior | Framing, vfo_opt, VFO targeting, get_vfo and dump_state masks match Hamlib 49d0aeb ([bridge parity](BRIDGE_PARITY_2026-12-02.md)); dump_caps content and three info commands remain. Earlier: Main/Sub routing names, TS-570 currVFO alias and Kenwood ANTn/unknown antenna fields corrected from differential evidence; other semantics remain in the fresh audit |
| P17 | Validate transport variants | Serial framing/baud/flow control, TCP bridges and native SmartSDR remain distinct test targets | Partial; hardware/network checks pending |
| P18 | Extend concurrency protection to every adapter | Icom, Kenwood, Elecraft, portable/binary Yaesu, handheld/mobile, Flex, Ten-Tec, Lab599, QMX and uSDX entry points | Implemented for all current physical engines, including native SmartSDR, QMX, uSDX and both Ten-Tec actors; new engines must meet the same boundary/test requirements |
| P19 | Run differential checks per family and catalog-wide | Compare set bytes, read decoding and bridge replies against current upstream references; investigate every mismatch | Six-model split fixture and cache-controlled differential slice added; manufacturer-backed TS-480 follow-up retains explicit query/value differences; three RX-B/split-off differences remain for manual review. Four-model antenna slice adds 17 agreeing cases. Fresh catalog-wide run pending; see [split differential report](SPLIT_DIFFERENTIAL_2026-11-30.md) |
| P20 | Execute hardware matrix and publish limits | Set/readback, front-panel confirmation, rejection and restore behavior recorded for each available model | Requires radios or field reports |
| P21 | Maintain new-radio intake | Detect candidates, find official CAT manuals, map variants, implement, wire-test, document and request field verification | Digest now covers all vendor source additions and model registrations |

P01–P02 establish the measured backlog. P03–P07 repair correctness boundaries
needed by later features. P08–P17 can then proceed by family, with P18 and P19
repeated as each family is updated. P20 and P21 run continuously alongside
software work; neither is a prerequisite for continuing independent tasks.

The P03/P18 implementation pass now covers all 16 current physical protocol
actors. The in-memory Dummy engine has no shared CAT reply stream. This does
not establish command correctness for every model or serialize independent
protocol instances sharing a transport. P01–P02 are the next measurement pass,
followed by model-specific P04–P07 repairs and the missing common APIs.

## Family execution order

The [2026-11-30 catalog and operation refresh](HAMLIB_COVERAGE_2026-11-30.md)
records the current mapping exceptions, direction-aware outcomes and next
implementation order. The first common-API slice, DCD/squelch status, is now
implemented across the mapped receiver-status paths. Common receiver settings
now cover all families with documented mappings. The [receiver-setting report](RECEIVER_SETTINGS_PARITY_2026-11-30.md)
records exact availability, exceptions and the next execution sequence. This
does not remove the per-family audits below.

1. **Yaesu newcat:** finish transaction coverage and split regressions, then
   tuning/repeater/tone tables and antenna/meter restrictions.
2. **Icom/Xiegu:** mode/filter and VFO transactions, level manifests, missing
   AGC evidence, antenna options, common APIs and memory layouts.
3. **Kenwood/Elecraft/Lab599:** protect read-modify-write commands and meter
   streams; preserve model-specific levels, mode tables and antenna routing.
4. **Kenwood handheld/mobile:** preserve all packed-record fields and target
   bands while implementing tuning/repeater/tone controls; finish TH-D75 audit.
5. **Binary/portable Yaesu:** extend each adapter's actual wire model rather
   than inheriting newcat assumptions; preserve EEPROM opt-in boundaries.
6. **Flex:** audit CAT emulators separately from native SmartSDR slices;
   complete selected-slice status, levels, metering and TCP behavior.
7. **Ten-Tec and other catalog adapters:** use the same capability/operation
   criteria; fill measured gaps even when these models have no local hardware.

For each family, close a small vertical slice through protocol, controller,
bridge, fixtures and docs before starting the next feature. Do not infer that
all radios in a family implement a command just because one does.

## New-radio intake and upstream maintenance

- The weekly [Hamlib watch](../.github/workflows/hamlib-watch.yml) checks
  watched-source changes and new tags. It now also checks added C files
  across all radio vendors and added model declarations inside existing
  files. Refactors are candidates for review, not automatic new definitions.
- Manufacturer release announcements and official support/download pages
  still require periodic review: a new product may predate a Hamlib backend.
- On intake, record the model name, regional variants, default CAT address,
  transports, serial settings, supported firmware, optional hardware and
  official programming manual. Add its reference to [the watch map](../HAMLIB_WATCH.md).
- Implement the actual command set and capability profile, add the model to
  catalog and audit mappings, and cover every advertised operation with wire
  fixtures. A compatible-looking model number is not sufficient evidence.
- A new protocol engine must preserve complete transaction ownership across
  command sequences, ordinary competing calls and connection lifecycle;
  include cancellation, failure and concurrency regressions at intake.
- Publish new definitions with honest verification status; keep missing
  documentation and field-validation requests in the operation matrix.
- Distinguish the digest's **notification watermark** from the last
  **reviewed implementation revision**. Delivered notifications do not prove
  their changes have been ported or evaluated. Current reviewed implementation revision:
  `49d0aeb` (2026-12-02, upstream master); see
  [Milestone 1](PARITY_COMPLETION_PLAN.md#milestone-1--upstream-catch-up-smallmedium).

## Validation and reporting

The DCD slice adds an opt-in trait and uncached, band-targeted controller API.
The rigctld command queries band A, accepts Hamlib netrigctl's optional VFOA
compatibility token, and rejects a VFOB argument. Successful default responses
contain only the status digit/newline; extended responses use the DCD field
label, matching a direct check against Hamlib's dummy daemon. The broader
receiver-setting pass adds strict per-family wire fixtures and model/link
discovery, including 87 DCD mappings and packed-record concurrency/rejection
tests. Full suite: 1,491 tests in 114 suites passing; hardware suites skipped.
Seven offline audit regressions pass. The [implementation report](RECEIVER_SETTINGS_PARITY_2026-11-30.md)
and its catalog/differential snapshots record precise current coverage and
remaining manufacturer-evidence exceptions.

The current catalog/operation report uses a freshly built Hamlib `49d0aeb`,
not the previously installed `91e7b97` binary. All 137 entries have declared
operation plans; the serial harness measured 129 with no connection failures.
It separately records 4,388 accepted-with-I/O, 2,856 failed attempts, 96 local
successes, 1,887 unsupported/invalid/no-I/O failures and 1,410 bridge gaps
(excluding scope). These are path outcomes, not working-parity percentages.
Six offline audit-tool regressions pass and now run in CI. Native TCP probing,
exact wire comparisons and hardware validation remain separate work.
Those totals and six-test count describe the preserved pre-DCD baseline;
the DCD slice and its seventh audit regression are recorded above.

Use [the coverage tool](../Scripts/hamlib-coverage.py) to find missing surface,
[the set matrix](../Scripts/hamlib-set-matrix.py) for command bytes, and
[the differential audit](../Scripts/hamlib-diff-audit.py) for comparison.
These tools exercise different properties; a coverage percentage is not a
wire-correctness or hardware-verification percentage.

Latest validation for P03: the full Swift run reports 1,429 tests in
106 suites passing, with hardware suites skipped without configured serial
ports. Native SmartSDR's ten, QMX's 16, uSDX's eight, legacy Ten-Tec's nine
and Orion's 11 public throwing entry points now acquire the gate, as do their
disconnect calls. Eighteen concurrency tests cover 35 scenarios: SmartSDR
sequence/status ownership and PTT composition, QMX raw/delegated command
ordering and power-scale initialization, uSDX release replies, legacy Ten-Tec
mode-dependent tuning/cache commits, Orion query/set ordering, failures,
queued cancellation and connection lifecycle. SmartSDR's pure status decoder
remains outside gate acquisition so it can run within the reply loop.
QMX's private Kenwood engine retains its own gate underneath the adapter gate;
every raw and delegated operation first acquires the adapter's gate.

YaesuPortableCAT, YaesuFT100CAT, YaesuFT847CAT and YaesuFT1000MPCAT
now gate all 52 public command entry points, their four connect calls and
four disconnect calls. Eight concurrency tests cover 30 scenarios using
fragmented replies and paused writes: input-flush ordering, portable ACKs,
satellite state/routing, FT-920 mode/filter writes, RIT/XIT enable and offset
writes, failure recovery, queued cancellation and connection lifecycle.
The tests exposed FT-847 stale input after partial-read failure; its status
queries now flush under the gate before writing. Existing EEPROM opt-in and
unsupported-operation boundaries remain in place.

THD72Protocol's 14, THFamilyCAT's nine and TMFamilyCAT's nine public
throwing entry points now acquire the gate, as do their disconnect calls.
Nine concurrency tests cover 28 parameterized scenarios: packed-record
frequency/mode edit preservation, ordinary reply ordering, malformed/wrong-band
records and read errors, TH-D74 separate mode selection, PTT/split band setup,
unsolicited busy-status lines, queued cancellation and connection lifecycle.

KenwoodProtocol's 77 and ElecraftProtocol's 73 public throwing entry
points now acquire the gate, as do their disconnect calls. Eleven new
concurrency tests cover receive-VFO restoration on success/malformed replies,
TS-990 antenna band selection, TS-890 meter draining through ID, DATA submode
reads/writes, complete K4 split setup/readback, K3/KX power/status sequences,
rejection draining, transport errors, queued cancellation and lifecycle calls.

Twelve Icom concurrency tests cover DATA-mode set/read sequences,
nested IF-filter reads, receiver selection, model-specific helper calls,
antenna option preservation and bridge calls, NAK/malformed/read-error
recovery, queued cancellation, reconnect and disconnect. All 301 public
throwing CI-V entry points and both antenna bridge paths use the same gate.
Unsolicited state decoding remains outside the gate so cache callbacks can
complete during a transaction.

The preceding Yaesu slice added five concurrency tests including parameterized
success/failure restoration cases. P21's offline new-radio watch fixtures and
shell syntax checks passed. These results do not refresh the catalog-wide
differential coverage baseline or establish hardware parity.

Run focused Swift tests for each change, then the full suite for completed
protocol slices. Run the offline new-radio digest fixture test when modifying
upstream detection. Record actual test outcomes and remaining evidence gaps
in the changelog/roadmap without replacing historical release results.

## Additional tracked work

Band-stack access, keyer memories, temperature, scan speed/resume, richer
D-STAR operations and spectrum data remain part of the applicable per-model
audit. Satellite helpers, memory batch import/export, discovery improvements,
baud fallback and high-resolution Elecraft meter firmware checks remain
tracked follow-ups. Product-only enhancements do not substitute for missing
Hamlib operations. Platform expansion and unrelated station integrations
remain outside this plan.
