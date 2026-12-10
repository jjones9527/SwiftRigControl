# Hamlib parity status for v1.5.0 (2026-12-08)

Supersedes [PARITY_STATUS_2026-12-07](PARITY_STATUS_2026-12-07.md), which keeps the per-milestone
evidence table and the list of 39 ported rows. This page answers three questions for the release:
what is done, what is deferred and why, and what still needs a radio.

**Hamlib reference.** Upstream master is `75706af` (pulled 2026-12-08; nothing newer). The digest
from `49d0aeb` to `75706af` is triaged in [PARITY_COMPLETION_PLAN](PARITY_COMPLETION_PLAN.md).

**Evidence.** Everything since v1.2.17 is mock-, fixture- or simulator-tested. Only the IC-7100,
IC-7600, IC-9700, K2 and TH-D72A have run on real hardware, last on 2026-05-29, before this work.
No radio was promoted by it. The test suite has 2228 tests; `swift build -Xswiftc
-warnings-as-errors` is clean.

**Where the code is.** Everything is on `main` (updated 2026-12-09):
- PR #83 (`parity/m9-close`, Milestones 3 and 9 and the review fixes) and PR #84
  (`parity/hamlib-digest-2026-12-08`, the `75706af` digest, the 2026-12-08 review follow-ups and
  this release preparation) are merged.
- PR #85 added four Icom LAN fixes (socket restart on `EADDRINUSE`, distinct CI-V and audio ports,
  waiting for the reconnect unkey's answer); they are in the `[1.5.0]` LAN entry.
- CI on `main` failed after #85 (run 48194928974): three K4 split tests ran out of the K4's real
  1 s readback window on a loaded runner. Those tests now use a wider test-only window, and the
  library's behaviour is unchanged. The PR that fixes this also brings this page up to date.

**Upstream recheck 2026-12-09.** Master is still `75706af`, and the reference build reports
`SHA=75706af31`. The `Hamlib-4.7` release branch has newer commits (to 2026-12-06), but each
substantive one is a cherry-pick of a master commit already reviewed (for example the G90 SWR
check `f78a899fe` and the `\get_modes` output fix `8091334`). Nothing new to port.

## Done

| Area | State | Evidence |
| --- | --- | --- |
| Milestones 0–9 | Done | [Previous status](PARITY_STATUS_2026-12-07.md): bridge framing, levels, parameters, memory, meters, transports, refused-row and simulator audits |
| Icom LAN control (IC-705, IC-7300MK2, IC-7610, IC-7760, IC-905, IC-9700) | Done; simulator only | Byte-compared with `rigctl -m 3096` ([evidence](HAMLIB_ICOM_LAN_2026-12-07.md)) |
| 39 rows ported from Hamlib source, and the 30 new-`Mode` rows | Done | Wire fixtures, cited in `CHANGELOG.md` |
| Upstream digest `bdd8272`..`75706af` | Done | FTX-1 `power2mW`/`mW2power` by head, `\get_vfo_list` framing, Elecraft split-off rechecked, Icom frame-reader commits checked |
| PTT safety | Done | Unkey from a cancelled task, ahead of queued commands, and after a LAN reconnect. A failed key is now cached as keyed |
| Review 2026-12-08 | Done (hardware-free items) | IC-7100 PO meter crash and squelch reads fixed; mock tests for 118 Icom model methods and the shared level, power and memory paths; Icom channel-range guard; `listenAddress:`; XPC helper marked experimental |
| Release preparation | Done locally | `[1.5.0]` CHANGELOG heading, README version and upgrade note, ROADMAP, this page, the [bench run sheet](BENCH_RUN_SHEET_v1.5.0.md) |

## Blocks v1.5.0

1. **Approvals (owner).**
   - CI on `main` green again (the K4 test-window PR).
   - Tag `v1.5.0` on that commit after the bench.
2. **Tag-day edits (owner).**
   - Set the `[1.5.0]` date in `CHANGELOG.md` to the tag day; it still reads 2026-12-08.
   - Update `CLAUDE.md`'s "Current release" line to v1.5.0. Owner-only file; not edited here.
3. **PTT bench on the IC-7100 and IC-7600** (run sheet sections 1 and 2).
   - Recommended as blocking. The unkey path was rewritten: it now runs from a cancelled task and
     goes ahead of queued commands. That is a transmit-safety path, and only a radio shows it works.
   - The owner can waive this. If so, the release notes must say it is untested on hardware.
   - A *failed* step blocks the release outright.

Everything else is labelled honestly in the README and CHANGELOG, and can ship as "not hardware-verified".

## Not blocking: v1.5.1 or later

| Item | Why it can wait | Decision needed |
| --- | --- | --- |
| **FTX-1 head detection** for maximum power | rigctld `power2mW`/`mW2power` already scale by head (Hamlib `7f22515`). Only `setPower`'s upper bound still uses 100 W on every head, and the radio caps its own output. No FTX-1 to test with | Owner: probe the head at connect, or keep the radio-side limit |
| **KX2/KX3 split-on** | Hamlib's split-on also copies VFO A's cached frequency to VFO B, and skips the write when split is already on (`kenwood.c:2244-2270`). We send `FR0` `FT1` only. Copying would overwrite a VFO B the application set first | Owner: match Hamlib, or keep ours and document it |
| **IC-9700 LAN on hardware** (run sheet section 3) | The feature is new and labelled "not hardware-verified"; the code is complete | None |
| **Icom `getMemoryChannel` never decodes a reply** | Pre-existing, not a v1.5.0 regression. rigctld `h`/`H` use other paths. The direct API's `1A 00` layout is unverified, so fixing only the parser would return wrong fields | Design: per-model layouts from the CI-V manuals, or refuse the direct API on Icom |
| Elecraft `MC` recall: range and K2 support | No Hamlib or K2 manual source; channel 0 is refused | Check the K3 programmer's reference |
| K2 direct `setPower` is not clamped | `RigController.setPower` checks the range first, and the K2 path is hardware-verified | Bench check before changing |
| Icom power reads round 50% to 49% | Cosmetic | None |
| rigctld listener defaulting to loopback | `listenAddress:` exists now. Changing the default changes behaviour, so it belongs in a minor release | Owner: S2 policy |
| XPC helper: fix or drop | Marked experimental and unsupported; unchanged since v1.4.1 | Owner |
| JSON evidence pruning | Repository size only; list in the shared notes (`swiftrigcontrol-json-evidence-prune-list-2026-12-08.md`) | Owner |
| Hamlib write delays, the 13 manual and 2 radio checks in the [refused-row audit](HAMLIB_REFUSED_ROWS_2026-12-07.md), the open [simulator-audit](HAMLIB_SIM_AUDIT_2026-12-07.md) items, rigctld P5 and I4 | Each needs a radio, or is documented behaviour | None until evidence |
| MacWinlink's 12 new `Mode` arms | MacWinlink work. It blocks that app's bump to 1.5.0, not this tag | — |

## Needs a radio

In priority order, with exact commands, in the [bench run sheet](BENCH_RUN_SHEET_v1.5.0.md):

1. IC-7100: the PTT path.
2. IC-7600: PTT, then PSK/PSK-R/USB-D and `U NR`.
3. IC-9700: USB, then LAN, including cable pulls with a keyed radio.
4. Memory `H`/`h` on a scratch channel.
5. K2: VFO operations, split and `tune`.
6. TH-D72A: a regression pass with its validator.

Every other radio in the catalog stays definition-only until someone with one runs its validator.
