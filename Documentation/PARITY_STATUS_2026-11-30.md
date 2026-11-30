# Parity status — 2026-11-30

Catalog-wide parity is **in progress**. There is no defensible overall
completion percentage yet: the catalog inventory, implemented APIs, wire
fixtures, differential results and hardware checks measure different things.

Reference: pinned Hamlib `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`
(2026-11-28), plus cited manufacturer command documentation. This report
does not claim that revision is the current upstream head.

## What is established

| Area | Evidence and limits |
| --- | --- |
| Catalog baseline | 137 entries: 129 serial and 8 TCP slices. The earlier baseline inventories 10,637 operation-directions, excluding scope. These totals are not a refreshed post-implementation gap count. |
| Transaction ownership | All 16 current physical protocol actors have implemented and concurrency-tested operation boundaries. That does not establish command correctness for every model or coordinate separate instances sharing a transport. |
| Receiver APIs | Common tuning-step, repeater, CTCSS/DCS value and DCD APIs/bridge paths exist with model-specific mappings. DCD mappings cover 87 entries. Documented exclusions remain. |
| AGC | Seven completed speed tables in the outstanding eight-model Icom/Xiegu slice, including R75 superfast and X6200. X6100 exposes only unambiguous OFF/FAST; codes 2/3 require firmware evidence. |
| Split corrections | Fourteen Kenwood factory entries now have source-backed default setter paths, including FR/FT, TS-570 FR-only disable, TS-940 SP and TS-990 CB/TB. TS-890 FT/TB, TS-990 TB, TS-570/480 FR/FT and Yaesu ST/FT readback corrections have fixtures; Main/Sub bridge identities are preserved. Requested/current/reverse/memory routing remains incomplete. |
| Antenna corrections | TS-2000/870S/570D/570S two-antenna paths enabled. Kenwood bridge preserves ANTn/ANT_UNKNOWN metadata; a [17-case measured slice](KENWOOD_ANTENNA_PARITY_2026-11-30.md) agrees with the pinned backend. FT-950/FTDX-1200 add two-antenna control and eight agreeing cases; see [Yaesu evidence](YAESU_ANTENNA_PARITY_2026-11-30.md). FTDX-3000 adds menu-aware routing with [12 recorded differences](FTDX3000_ANTENNA_PARITY_2026-11-30.md), not matching cases. FT-2000 TX1/2 and RX-input reads add [four matches/two intentional differences](FT2000_ANTENNA_PARITY_2026-11-30.md). Band and hardware restrictions remain separate. |
| Latest validation | 1,581 Swift tests in 129 suites pass without compiler warnings. Public documentation checks, seven antenna-fixture checks, eight split-fixture checks, seven offline audit regressions and the parity client build pass. This is software validation, not hardware parity. |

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
TS-950S/SDX split behavior. The last pair has no split hooks in the pinned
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
