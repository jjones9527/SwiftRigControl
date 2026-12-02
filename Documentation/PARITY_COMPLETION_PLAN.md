# Parity completion plan (approved 2026-12-01)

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

**Reviewed-implementation watermark: `3fd5b99` (2026-11-26).** Every
upstream commit up to it has been ported or recorded as not applicable
(see `HAMLIB_REVIEW_2026-11-13.md`). Digests #58, #66 and #68 were
confirmed reviewed and closed on 2026-12-01. The notification watermark
(the digest issue marker) is separate and may run ahead of this.

The 18 commits from `3fd5b99` to upstream master `49d0aeb`:

| Commit(s) | Area | Action |
| --- | --- | --- |
| `44bdd6c` `22f0c35` `de5b1a2` `8963b31` `98700ea` | K4 split prep, TX-VFO preservation, CAT resync/verification | Port into `ElecraftProtocol`'s K4 paths with fixtures |
| `e49e472` `aa6c530` `49d0aeb` | K3 split verification after VFO B prep, band-recall delay, split routing on first read | Port with fixtures |
| `d0b184f` `7d35955` `e8d49c1` | K3 extended AGC/NB replies, VFO-targeted tuning steps, passband readback after mode writes | Port; extends receiver settings |
| `4a9adfd` | Icom frames read before the echo | Audit our echo-skip receive loop (IC-7100/705) |
| `5194047` `41c2cfa` | Icom scope frequency/division parsing | Defer to Phase 6 scope work (no scope parser yet) |
| `46caa5f` `7fa28e6` `e32ca83` `eecfbd0` | Icom network backend: CI-V ping handling, retransmit requests | Fold into Milestone 7 |

Older open items carried here: `dcd9013` (FTX-1 Sub `SH` width, needs a
VFO-targeted IF filter), `45d56a1` (a refused `get_vfo` erasing VFO support;
check our controller/bridge), `f3d4e6a`/`d7818b9` (FT-2000 AGC caps), and
`14c618f` truSDX (Milestone 8). Advance the watermark to `49d0aeb` when this
milestone completes.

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

## Milestone 3 — Levels and functions (P05, P13; large, per family)

Largest measured `no` rows, re-ranked by Milestone 0's refresh:
VOXDELAY (~56 entries), BKINDL (~42), ANTIVOX (~38), PBT_IN/PBT_OUT (~29),
BAND_SELECT (~30), plus AGC_TIME, NOTCHF, and remaining Icom/Xiegu preamp/
attenuator claims (per-model manual check; G90 continuation).
Order: Icom/Xiegu → Yaesu newcat → Kenwood/Elecraft → others.
X6100 AGC codes 2/3 stay blocked pending a firmware trace.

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

- Remaining TX meter and keyer models from the refreshed matrix.
- **Native SmartSDR TCP harness** so the 8 unprobed slices get measured
  outcomes (currently inventory-only).
- Serial framing/baud/flow-control variants; TCP bridge behaviour.

## Milestone 7 — Icom network (LAN) control (large; in scope)

Hamlib upstream now has IC-705/7300MK2/7610/7760/905/9700 network backends
(about 7.5k lines of C: UDP session, sequencing, retransmission and
reordering). This is significant for modern radios and needs only the
Network framework (no new dependency). Proposed: CAT-only over LAN first, as
a new `SerialTransport`-compatible transport reusing `IcomCIVProtocol`.
Audio and scope streaming would come later. A design doc comes before code.
Port all six Hamlib network models (IC-705, IC-7300MK2, IC-7610, IC-7760,
IC-905, IC-9700). Acceptance is a UDP fixture server replaying the Hamlib
session/sequence/retransmit behaviour. The IC-9700 is available for an
opportunistic live check.

## Milestone 8 — New radios (P21; continuous)

truSDX (`trusdx.c`). ID-50, ID-5200 and IC-R15 still wait for Hamlib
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
| 1 Upstream catch-up | Not started |
| 2 Split and bridge semantics | Not started |
| 3 Levels and functions | Not started |
| 4 Parameters and control | Not started |
| 5 Memory channels | Not started |
| 6 Meters, keyer, transports | Not started |
| 7 Icom LAN control | Not started |
| 8 New radios | Not started |
| 9 Catalog-wide differential | Not started |
