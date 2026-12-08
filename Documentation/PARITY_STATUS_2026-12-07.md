# Hamlib parity status, Milestones 0–7 (2026-12-07)

Supersedes [PARITY_STATUS_2026-12-06](PARITY_STATUS_2026-12-06.md), which keeps the detailed
Milestone 5 and 6 tables. This page is the summary: for each milestone, what was checked against
Hamlib by a differential, what is mock-tested only, and what still needs a radio.

Measured against Hamlib upstream `bdd8272` (local clone). The reference build reports `49e08d4`
(the last non-merge commit of `bdd8272`). The Milestone 9 close-out (below) was measured against
upstream `8fbfedd`. Older evidence documents name the revision they were measured against
(`49d0aeb` or `91e7b97`); they are measurement records, not pins. PRs #79, #80 and #81 are merged
into `main`; the close-out is on `parity/m9-close`. Nothing here is released: the single parity
release is v1.5.0.

## The three levels of evidence

| Level | Meaning | What it can show |
| --- | --- | --- |
| **Differential** | Hamlib's own `rigctl`/`rigctld` and this library are driven the same way against the same simulator or pty, and the frames or replies are compared | Both implementations send the same bytes. The simulator is written by us from Hamlib source and manuals, so it is *not* a radio |
| **Wire fixture** | A `MockTransport` test asserts exact frames and parses canned replies. Frames come from Hamlib source (file and line cited in the code) or a manufacturer manual | The library follows the cited source. Says nothing about the radio |
| **Hardware** | A real radio answered | Only this proves behaviour |

**Hardware status is unchanged.** Only the IC-7100, IC-7600, IC-9700 and Elecraft K2 have been exercised
on real hardware, and that was before this parity work. Every change since v1.2.17 is mock- or
simulator-tested. No radio was promoted to "verified" by this work, and the new LAN transport is
"definition-only".

## Per milestone

| # | Milestone | Differential against Hamlib | Wire fixtures only | Needs a radio |
| --- | --- | --- | --- | --- |
| 0 | Re-baseline | Coverage matrix and operations measured side by side with the reference build ([coverage](HAMLIB_COVERAGE_2026-12-01.md)); fixed the rigctld lock-mode stall | | |
| 1 | Upstream catch-up (`3fd5b99`..`49d0aeb`, 18 commits) | | K3/K4 verified writes and split, FTX-1 `SH`, Icom frame regression tests, K4 confirmation deadline | K3, K4 and FTX-1 behaviour. `49d0aeb..bdd8272` was reviewed 2026-12-07 ([plan](PARITY_COMPLETION_PLAN.md)) |
| 2 | Split and bridge | rigctld reply framing, 122 comparisons: 76 identical, 44 same framing but the Swift dummy lacks the feature, 2 differ (`dump_caps` text) ([bridge parity](BRIDGE_PARITY_2026-12-02.md)); split re-run via `hamlib-split-diff.py`: 37 match, 4 through a different documented query, 7 value differences, each explained in the bridge parity document | Per-family split routing, `get_vfo` readback, TM-D710 `BC` | Yaesu/Kenwood split on real rigs, TS-950 |
| 3 | Levels and functions (done apart from the ports listed under "Left before v1.5.0") | Level frames: Icom/Xiegu 80 of 80 identical, newcat 83 of 88 (the 5 differ only because `simyaesu` identifies as an FT-991), Kenwood family 25 of 25 ([level parity](LEVEL_PARITY_2026-12-02.md)); antenna, receiver and AGC diffs per family | Orion, TH-D7x, FTX-1, APF, VOX delay, CSQL, ARO and many more; the [refused-row audit](HAMLIB_REFUSED_ROWS_2026-12-07.md) ran every declared operation in both directions on 130 models against `8fbfedd` | Every level on every radio except the four verified ones |
| 4 | Parameters and control | `P` set frames for 14 Icom models: 280 comparisons, 130 identical, 150 refused by both, 0 differences ([parameters](HAMLIB_PARAMETERS_2026-12-07.md)); `P` and `p` for 17 models: 680 comparisons, 296 identical, 368 refused by both, 16 differ on a Hamlib setter bug ([`p` run](HAMLIB_PARAMETERS_GET_2026-12-07.md)). The `dump_state` `vfo_ops` mask is built from capabilities, not compared | `P`/`p` for TH-F and TM-D710; clocks for 13 Icom models and TH-D75; VFO ops and scan ops per family | All of it on hardware |
| 5 | Memory channels | `h` output for the emulated path against the reference `rigctl` | Native `get_channel`/`set_channel` for newcat (14), FTX-1, Kenwood HF, TH/TM handhelds, IC-746PRO, IC-R75, PiHPSDR | Channel read/write on every radio. Cheapest first checks: `H` then `h` on a scratch channel on the IC-7100, IC-7600 and IC-9700 |
| 6 | Meters, keyer, transports | SmartSDR TCP, slices A–H: of 29 commands, 26 identical on the wire after the re-subscribe fix of 2026-12-07 ([SmartSDR](HAMLIB_SMARTSDR_DIFF_2026-12-06.md)); serial line settings for 137 catalog radios, 127 of 128 serial radios match ([serial audit](HAMLIB_SERIAL_AUDIT_2026-12-06.md)); rigctld byte-stream behaviour, 20 of 30 scenarios match and 10 differ on purpose ([connection audit](HAMLIB_BRIDGE_CONNECTION_2026-12-06.md)) | TX meters for TS-850S/870S, FT-817/857/897, Orion, FT-100, FT-1000MP, TH-D75, FTDX-101; CI-V collision retry | A keyed transmitter into a dummy load for every new meter. The SmartSDR server is a fake: nothing ran against a Flex |
| 7 | Icom LAN control | `rigctl -m 3096` vs the Swift client against one simulator: connect/read/set/close, wrong password, radio not advertised all MATCH byte for byte after the masked fields; one library bug found and fixed ([evidence](HAMLIB_ICOM_LAN_2026-12-07.md)) | Packet codec against vectors generated from Hamlib's own C; session, loss recovery, liveness and auto-reconnect against a fault-injecting fake; the six models (IC-705, IC-7300MK2, IC-7610, IC-7760, IC-905, IC-9700) | **A live IC-9700 session.** Audio sockets and the `socketError` loss reason are untested |

Counts above are copied from the linked evidence documents, which carry the measured revision for
each. The Milestone 2 figures count comparisons (61 commands, each plain and `+`-extended), not commands.

## Milestone 7 in more detail

- **What exists.** `IcomLANTransport` (a `SerialTransport`, so `RigController(radio:transport:)` works
  unchanged), `IcomLANConfiguration`, `IcomLANError`, the session and its handshake, retransmit and
  liveness machinery, and opt-in auto-reconnect with 1, 2, 4, 8, 16, 30 s backoff. The API additions are
  source-compatible, which is why the release stays v1.5.0.
- **What the differential proves.** Both clients, driven the same way, put the same packets on the control
  and CI-V sockets. It also found one real bug: the CI-V stream close carried the running send counter,
  where Hamlib sends 0 (`network_session.c:2955`).
- **What it does not prove.** The simulator and the Swift client were both written from Hamlib's source by
  the same author, so a shared misreading would pass. A real radio can differ in timing, login, codecs
  and what it tolerates. Hamlib itself marks the IC-705, IC-7610 and IC-9700 network models Beta and the
  IC-905, IC-7760 and IC-7300MK2 untested, so the other five are not independently reachable either.
- **Licence.** The Swift port credits Hamlib's network files (OH3BHX) in its headers, under
  LGPL-3.0-or-later; decided by the owner 2026-12-07 ([design](ICOM_LAN_DESIGN_2026-12-07.md)).

## Live IC-9700 check (the first hardware item)

Network control is the only one of these items that needs a LAN-capable radio, and the IC-9700 is the one
available. Suggested order, each step reversible:

1. Connect, read frequency and mode, disconnect. Confirm the radio frees its session slot (reconnecting
   within a few seconds works, with no 20 s wait).
2. Set a frequency and mode, then restore them.
3. Unplug the network cable for 10 s and reconnect: expect `sessionLost`, or recovery with
   `autoReconnect: true`.
4. Compare `rigctl -m 3096` and `rigctld`-bridged operation against the same radio.

## Open items outside the hardware list

- Non-Icom parameters have no differential.
- The differences left open by the [simulator audit](HAMLIB_SIM_AUDIT_2026-12-07.md).
- Milestone 3 part 3: the model-by-direction audit is done
  ([refused rows](HAMLIB_REFUSED_ROWS_2026-12-07.md)). Every refused operation that Hamlib writes
  for has a disposition; what is still to port is in the list below.
- Hamlib write delays (44 radios declare one; the library has no per-radio setting). Deferred until a
  radio shows a failure: pacing depends on real hardware, and the simulators accept any rate.
- The FTX-1 head-detection decision (maximum power by head type needs a probe at open).
- Older evidence was [re-measured](REMEASUREMENT_2026-12-07.md) against `49e08d4` with no changed
  results; the [level frames](HAMLIB_LEVELS_2026-12-07.md) were re-captured with a saved command list.

## Milestones 8 and 9

**Milestone 8 (new radios), started.** The DL2MAN (tr)uSDX is in the catalog (Hamlib model 2055):
frames match `rigctl` for 13 commands and both refuse 3 ([truSDX](HAMLIB_TRUSDX_DIFF_2026-12-07.md)).
Definition-only. ID-50, ID-5200 and IC-R15 wait for Hamlib backends.

**Milestone 9 (catalog-wide differential), done 2026-12-07 apart from the list below.** The
[re-measurements](REMEASUREMENT_2026-12-07.md), level frames, Icom `P`/`p`, the
[simulator audit of 19 radios](HAMLIB_SIM_AUDIT_2026-12-07.md) (run twice; every remaining
difference has a disposition) and the [refused-row audit](HAMLIB_REFUSED_ROWS_2026-12-07.md) of
130 models, all against `8fbfedd` for the second pass. The second pass fixed three faults: Icom
stray replies, Icom function reads accepting any reply, and PowerSDR/Thetis RIT/XIT switches
(removed by PR #81 although Hamlib writes them).

## Left before v1.5.0

**Owner decisions** (both decided 2026-12-07 and done): `U NR 1` matches Hamlib (switch only; the
Eagle and K4 exceptions are in the [simulator audit](HAMLIB_SIM_AUDIT_2026-12-07.md)). New `Mode`
cases cover the 30 refused mode rows: `PSK`/`PSKR` (IC-7600, IC-7610, IC-7760, IC-7800,
IC-7850/7851), IC-F8101 `USBD1-3`/`LSBD1-3`, `P25`, `DPMR`, `DCR`, `NXDN-N`, `NXDN-VN` (IC-R30,
IC-R8600) and `AMS` (IC-R75, IC-R9500), with wire fixtures (`IcomNewModeTests`). The F8101
frames equal `rigctl`; the other differences are listed in `CHANGELOG.md`.

**Ports from Hamlib source** (39 rows, done 2026-12-07; each has wire fixtures, mock-tested only):

1. FT-817/818/857/857D/897/897D split on/off (`02`/`82`), clarifier switch and offset (`05`/`85`,
   `F5`) and the FT-897 split-frequency toggle; split is read from TX status, or in receive from
   EEPROM `0x7A` (FT-817/818) or `0x8D` (FT-857/897). 16 rows, `857a059`,
   `YaesuPortableSplitClarifierTests`.
2. Orion/Orion II RIT/XIT (`*RMR`/`*RMX`, `orion.c`). 8 rows, `450a08f`, `TenTecOrionRITXITTests`.
3. Jupiter PTT, split and IF (`jupiter.c`). 4 rows, `450a08f`, `TenTecJupiterPortTests`.
4. PowerSDR/Thetis `MUTE`/`SQL` (`ZZMA`/`ZZSO`); SDR-Console `RFPOWER`/`BKIN_DLYMS`. 6 rows,
   `e3cfbd7`, `SDRClientPortTests`.
5. FT-100 split, FT-891 split mode, FT-920 `TUNER`, FTX-1 `DUAL_WATCH`, Eagle RF read. 5 rows,
   `db95146`, `SingleRowPortTests`.

Where our frames differ from `rigctl`'s (all recorded in `CHANGELOG.md`): FT-857/857D/897/897D and
FT-100 `S` and FT-891 `X` send only the backend's frames (`rigctl`'s frontend also toggled, selected
or read the VFO first); SDR-Console `L RFPOWER 0.5` sends `PC050;` where `rigctl` sends `PC000;`
(Hamlib scales by a power maximum it never read). The earlier list's "power on/off (`0F`/`8F`)" and
"21 rows" for the FT-817 group were wrong: no power row was refused.

**Pre-v1.5.0 review** (independent review of v1.2.17 → `4ff195a`, 2026-12-07): fixed on
`parity/m9-close`, each with a regression test that fails on the old code: C1 (a cancelled task
could not unkey), I1 (unkey queued behind every CAT transaction; now goes first, and Icom collision
resends give way to it), I2 (Icom LAN open hung on an unresolvable host), I3 (unbounded retransmit
answers), I5 (unkey after a LAN reconnect), P1–P3 (password in descriptions, non-ASCII credentials,
LAN close-during-open, which also covers disconnect-during-connect, and CI-V port 0) and the
changelog's enum-case note. Documented, not changed, and without a test: P4 (cached PTT) and the P3
one-reader limit. P5 is fixed for `T 0` only; other cancelled rigctld commands still answer an
internal error. Not addressed: I4's "not atomic" point (a direct `setPTT(true)` during an `h`/`H`)
and the rigctld server's open, unauthenticated listener.
I4 (rigctld `h`/`H`): the owner chose to differ from Hamlib; emulated `h`/`H` are
refused while keyed and `H` fails when its frequency write fails.

**Re-check of `parity/m9-close`** (2026-12-07): N1 (FT-817 family `I` toggled VFOs while keyed;
now Hamlib's keyed early return plus a refusal, `YaesuPortableSplitClarifierTests`) and N2 (IC-7800
PKTUSB/PKTLSB written as USB/LSB, so a PSK round trip left PSK; now the PSK byte as Hamlib writes it,
`IcomNewModeTests`) are fixed. N3 (MacWinlink `switch` arms for the 12 new `Mode` cases) is
MacWinlink work.

**Release steps** (need the owner's approval): `CHANGELOG.md` heading `[1.5.0]`, README badges,
tag `v1.5.0`.

**Not blocking the release** (recorded, waiting for evidence): the 13 manual checks and 2 radio
checks in the [refused-row audit](HAMLIB_REFUSED_ROWS_2026-12-07.md), the open items in the
[simulator audit](HAMLIB_SIM_AUDIT_2026-12-07.md), the hardware track, write delays and the
FTX-1 head-detection decision above.

Also changed on 2026-12-07: SmartSDR no longer re-subscribes before each read, and the IC-7760's
115200 default baud is recorded as intentional (its CI-V baud menu governs the REMOTE jack only,
Hamlib `8b35f35`).
