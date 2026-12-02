# Parity status — 2026-11-30

Catalog-wide parity is **in progress**. There is no defensible overall
completion percentage yet: the catalog inventory, implemented APIs, wire
fixtures, differential results and hardware checks measure different things.

Reference: Hamlib upstream master `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`
(2026-11-28), plus cited manufacturer command documentation. It was still
the upstream head on 2026-12-01. The project tracks upstream master rather
than pinning; re-measure when upstream backends change (policy in `CLAUDE.md`).

## What is established

| Area | Evidence and limits |
| --- | --- |
| Catalog baseline | 137 entries: 129 serial and 8 TCP slices. The earlier baseline inventories 10,637 operation-directions, excluding scope. These totals are not a refreshed post-implementation gap count. |
| Transaction ownership | All 16 current physical protocol actors have implemented and concurrency-tested operation boundaries. That does not establish command correctness for every model or coordinate separate instances sharing a transport. |
| Receiver APIs | Common tuning-step, repeater, CTCSS/DCS value and DCD APIs/bridge paths exist with model-specific mappings. DCD mappings cover 87 entries. Documented exclusions remain. |
| AGC | Seven completed speed tables in the outstanding eight-model Icom/Xiegu slice, including R75 superfast and X6200. X6100 exposes only unambiguous OFF/FAST; codes 2/3 require firmware evidence. |
| Split corrections | Fourteen Kenwood factory entries now have source-backed default setter paths, including FR/FT, TS-570 FR-only disable, TS-940 SP and TS-990 CB/TB. TS-890 FT/TB, TS-990 TB, TS-570/480 FR/FT and Yaesu ST/FT readback corrections have fixtures; Main/Sub bridge identities are preserved. Requested/current/reverse/memory routing remains incomplete. |
| Antenna corrections | [2026-12-01 completion audit](ANTENNA_COMPLETION_2026-12-01.md): all 137 entries accounted for, 49 multi-input declarations, portable read-only/fixed-port paths and one explicit manufacturer exclusion. Missing model paths and receiver/RX APIs implemented. New 20-case Yaesu differential retains two RX metadata differences and four extra-query cases. Hardware and firmware unknowns remain explicit. |
| Latest validation | 1,602 Swift tests in 132 suites pass without compiler warnings. Public documentation checks, nine antenna/catalog-fixture checks, eight split-fixture checks, seven offline audit regressions and the parity client build pass. CI now runs all 28 offline script regressions, including four reference-revision checks. This is software validation, not hardware parity. |

See the [baseline coverage report](HAMLIB_COVERAGE_2026-11-30.md),
[receiver-setting evidence](RECEIVER_SETTINGS_PARITY_2026-11-30.md),
[AGC evidence](ICOM_AGC_PARITY_2026-11-30.md) and
[split evidence](SPLIT_STATUS_PARITY_2026-11-30.md).

## What remains

- **P04/P16:** requested/current/reverse VFO routing, memory TX identities,
  split frequency/mode targeting, restoration and bridge semantics by model.
- **P05/P07/P15:** remaining level/function manifests, antenna restrictions,
  receive/transmit meter conditions and model-specific calibration.
- **P12–P14:** memory layout/channel bridge audits, missing DSP levels,
  parameters, menus and control operations.
- **P17/P19:** TCP/native SmartSDR checks and a fresh catalog-wide differential audit using
  model-specific fixtures. A six-model split slice now has a
  [measured report](SPLIT_DIFFERENTIAL_2026-11-30.md): 36 complete cases,
  12/12 agreeing setter cases and 21/24 agreeing reads. Three RX-B/split-off
  value differences remain for manufacturer review. A separate
  [TS-480 follow-up](TS480_SPLIT_STATUS_2026-11-30.md) records 12 additional
  cases and the manufacturer-backed query/value differences without hiding them. A permissive ACK endpoint is insufficient.
- **P20:** hardware checks and field reports, including failure/restoration
  behavior. No hardware was exercised by the recent split batches.
- **P21:** ongoing new-radio intake and upstream change review. Each candidate
  still needs variant/manual evidence, implementation, fixtures and field
  verification; source discovery alone is not completed support.

Unresolved evidence gaps include conflicting X6100 AGC documentation and
TS-950S/SDX split behavior. The last pair has no split hooks in Hamlib
backend; that alone does not prove the hardware cannot perform split or
justify inheriting another model's command path. Documented exclusions also
remain: IC-718 tuning-step read ambiguity, no mapped IC-F8101 step table,
and the IC-7200 tone commands omitted by its manufacturer command guide.

## Execution order

Continue model-specific split/targeting repairs, then run a targeted family
differential pass before refreshing the catalog gap matrix. Use those results
to prioritize the remaining capability, antenna, DSP and memory work.
Hardware validation and new-radio intake proceed alongside independent
software tasks. The [execution plan](PARITY_EXECUTION_PLAN.md) retains the
full acceptance criteria and P01–P21 backlog.
