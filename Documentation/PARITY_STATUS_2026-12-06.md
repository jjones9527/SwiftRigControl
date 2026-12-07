# Hamlib parity status, 2026-12-06

> Superseded as the summary by [PARITY_STATUS_2026-12-07](PARITY_STATUS_2026-12-07.md). The Milestone 5 and 6 tables below are still the detail.

Measured against Hamlib upstream `bdd8272` (local clone) and the reference build under
`~/Developer/hamlib-build`. Branch `parity/m4-parameters-control` (PR #80, stacked on #79).
Nothing here is released: the single parity release is v1.5.0, after Milestone 9.

## Verification status

Only the IC-7100, IC-7600, IC-9700 and Elecraft K2 have been exercised on real hardware, and
that was before this parity work. **Every parity change since v1.2.17 is mock-tested only**:
wire fixtures built from Hamlib source (file and line cited in the code) and from manufacturer
manuals, run against `MockTransport`/`MockSerialTransport`. Where a differential against the
reference `rigctl` was possible it is noted below; most backends cannot be driven that way
without the radio.

## Milestones

| Milestone | State | Evidence |
| --- | --- | --- |
| 0 Re-baseline | Done | [coverage](HAMLIB_COVERAGE_2026-12-01.md) |
| 1 Upstream catch-up | Done, watermark `49d0aeb` (a review of `49d0aeb..bdd8272` is still owed) | plan |
| 2 Split and bridge | Done | [bridge parity](BRIDGE_PARITY_2026-12-02.md) |
| 3 Levels and functions | Parts 1–2 done, part 3 open | [level parity](LEVEL_PARITY_2026-12-02.md) |
| 4 Parameters and control | Done except the deferred items in the plan row | wire fixtures, no `P`/`p` differential yet |
| 5 Memory channels | Done for every Hamlib backend that has native channel routines, see below | `ChannelReadTests` and the per-family `*ChannelWriteTests` |
| 6 Meters, keyer, transports | Done 2026-12-06: CI-V collision retry, every refused `meter` row, SmartSDR TCP harness, serial framing audit, TCP bridge behaviour audit. Open: IC-7760 default baud, Hamlib write delays, SmartSDR per-read `sub slice`, idle/half-open connection behaviour | see below |
| 7 Icom LAN control | Done in software 2026-12-07: packet codec, session, `IcomLANTransport`, loss recovery, liveness, auto-reconnect, six models, `--icom-lan` in the harness tools, differential against Hamlib `rigctl` (3 scenarios MATCH; one fix). **Mock-tested only; a live IC-9700 check is open** | [design](ICOM_LAN_DESIGN_2026-12-07.md), [evidence](HAMLIB_ICOM_LAN_2026-12-07.md) |
| 8–9 | Not started | |

## Milestone 5 in detail

rigctld `E`/`e` (set/get memory), `h` (get channel) and `H` (set channel) follow Hamlib's framing;
`h` output was checked against the reference `rigctl` for the emulated path. A radio whose Hamlib
backend has its own `get_channel`/`set_channel` goes through `SupportsNativeChannelRead` /
`SupportsNativeChannelWrite`; every other radio uses Hamlib's emulation over this library's getters.

| Backend (Hamlib routine) | Radios | Read | Write |
| --- | --- | --- | --- |
| `newcat_*_channel` | 14 Yaesu newcat models | yes | yes |
| `ftx1_*_channel` | FTX-1 | yes | yes |
| `kenwood_*_channel` | TS-450S, TS-690S, TS-940S | yes | yes |
| `ts570_*`/`ts850_*` | TS-570D/S, TS-850S | yes | yes |
| `ts2000_*_channel` | TS-2000, TX-500, PiHPSDR | yes | yes |
| `th_*_channel` | TH-F6A, TH-F7E | yes | yes |
| `tmd710_*_channel` | TM-D710(G), TM-V71(A) | yes | yes |
| `thd72_*_channel` | TH-D72, TH-D72A | yes | RPRT -1 (Hamlib stub) |
| `thd74_*_channel` | TH-D74, TH-D75 | yes | TH-D75 only; TH-D74 RPRT -4 |
| `ic746pro_*_channel` | IC-746PRO | yes | yes |
| `icr75_*_channel` | IC-R75 | yes | yes |

Also fixed: Icom content commands encoded the channel number little-endian; Hamlib and the radios use
big-endian BCD (`IcomChannelNumberEncodingTests`).

**Not ported, deliberately:**
- VFO-target `h` on the TH-D7x handhelds (Hamlib reads `FO`); answers RPRT -11.
- IC-7400: the current Hamlib source and the reference build have no such backend, so there is nothing to match.
- Paragon `set_mem`: Paragon is not in the catalog.
- The library's own `setMemoryChannel`/`getMemoryChannel` on Yaesu, Kenwood and Elecraft still only send `MC`
  (a select, not a store); the rigctld path does not use them. A safe store/clear API is the part of plan item 2
  that remains, with `MemoryBank` import/export after the release.

**Hamlib behaviours kept on purpose** (each commented where it lives): the TS-570/850 frames are cut at the NUL that
`mode_to_char` leaves; the TS-2000 transmit frame writes DCS number + 1 and ends `;\n;`; TH-F `%8s`/`%10s` padding;
the IC-746PRO duplex byte is the raw enum and its TX block and name sit two bytes early; the IC-R75 writes filter `FF`
for an unset width. Where Hamlib would crash (a tone on a radio with no CTCSS list) the answer is RPRT -1.
The TH-D72 read follows Hamlib's fixed offsets, which disagree with this library's own `KenwoodFOLayout.thd72`.

## Milestone 6 so far

| Item | Hamlib routine | Radios |
| --- | --- | --- |
| CI-V collision retry (20 resends at 500 ms, then `.busy`) | `frame.c:343-367`, `:523` | every Icom |
| SWR, ALC | `ts850_get_level`, `ts870s_get_level` | TS-850S, TS-870S |
| Power, SWR, ALC, watts; `l RFPOWER` reads the meter | `ft817.c:1065`, `ft857.c:927`, `ft897.c:853` | FT-817/818, FT-857/857D, FT-897/897D |
| SWR | `tt565_get_level`, `tt538_get_level` | Orion, Orion II, Eagle, Jupiter |
| Meter block, S-meter, `RFPOWER`/`MICGAIN`/`SQL` | `ft100_get_level` | FT-100 |
| `RFPOWER`, `COMP`, `MICGAIN`, `CWPITCH` | `ft1000mp_get_level` | FT-1000MP family |
| `RAWSTR` | `thd75_get_level` | TH-D75 |
| `TEMP_METER` | `newcat_get_level` | FTDX-101D/MP |

**Not ports:** TS-450S/690S SWR and ALC (no case in `kenwood_get_level`), Pegasus SWR (none in `tt550_get_level`),
FT-847UNI/FT-650 levels (`UNIDIRECTIONAL` returns ENIMPL) and TS-890S `TEMP_METER` (ENIMPL).

**Divergences, each commented in the code:** TS-870S SWR uses the TS-850S formula because Hamlib never assigns the value;
Hamlib's `tx_level_tv` time cache is not reproduced; the FT-857 band divider and FT-897 ALC read the radio instead of
Hamlib's cached frequency/TX status; the Jupiter reports 1 for no power where Hamlib divides by zero.

## Needs hardware

Nothing in Milestones 5 or 6 has been checked against a radio. Milestone 6 meters need a keyed transmitter (a dummy load is enough): the FT-817 family `BD` block and band dividers, the Orion `?S` field layout, the TS-850/870 `RM` scales, the FT-100 meter block and the TH-D75 `SM` reply. The IC-7100, IC-7600 and IC-9700 use the emulated
channel path, so they are the cheapest first checks (`H` then `h` on a scratch channel, then restore). Highest value:
IC-746PRO and IC-R75 (record layouts and the 746's shifted TX block), TH-F6A/TM-D710 (`%8s`/`%10s` padding,
`ME` echo), TH-D75 (new-record defaults, erase), a newcat radio (`MW` + `VM;` with the 8/9-digit probe), TS-2000.
Other hardware items are listed in the plan's hardware track.

## Open outside Milestone 5

Differential for `P`/`p` against the rebuilt reference; Milestone 3 part 3 gaps; the `49d0aeb..bdd8272` upstream review;
the `\get_modes` double-call check; the FTX-1 head-detection decision; retargeting PR #80 to `main` when #79 merges.
