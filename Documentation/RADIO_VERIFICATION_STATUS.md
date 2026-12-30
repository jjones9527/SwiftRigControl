# Radio verification status

Every catalog entry exposes `RadioDefinition.verificationStatus`. A radio is
marked `.hardware` only after frequency, mode, PTT (where applicable), and at
least one read operation have been exercised against the physical radio.

The following seven catalog definitions represent the six hardware-validated
radios:

- Elecraft K2
- Icom IC-7100
- Icom IC-7600
- Icom IC-9700
- Icom ID-51 (verified on an ID-51A Plus, 2026-12-10)
- Kenwood TH-D72
- Kenwood TH-D72A (the North American variant of the same validated radio)

All other catalog entries are explicitly classified as `.definition`: their
protocols and capabilities are mock-tested and generally cross-referenced with
Hamlib or manufacturer documentation, but have not been validated by this
project on real hardware. This includes popular models such as the IC-7300,
FTX-1, Flex 6000 series, TS-890S, TH-D75, ID-52 PLUS, ID-5100, QMX, QRP Labs QCX/QDX
(new in v1.6.0), Hamgeek uSDX and DL2MAN (tr)uSDX.

Counts: v1.7.0 ships 139 catalog entries (7 `.hardware`, 132 `.definition`), the same as v1.6.0;
v1.5.0 had 138 (131 `.definition`), and v1.6.0 added the QCX/QDX.

`VerificationStatusTests.everyCatalogRadioHasTheExpectedVerificationClassification`
locks this boundary (and the 139-entry count) in CI. Adding a radio increases the definition-only count
unless the change also supplies documented hardware-validation evidence.

## Bench run 2026-12-09/10 (v1.5.0 candidate)

**Result: the IC-7100, IC-7600, IC-9700 and Elecraft K2 are hardware-verified on this candidate** (frequency, mode, PTT and signal strength each exercised; known limits below). Run on branch `bench/v1.5.0-2026-12-09` against
[BENCH_RUN_SHEET_v1.5.0](BENCH_RUN_SHEET_v1.5.0.md), on a MacBook Air, with
Hamlib 4.7.2 (Homebrew) for comparison. Fixes found on the bench are noted with
their commit; each has mock tests and was re-checked on the radio.

| Radio | Step | Result |
| --- | --- | --- |
| IC-7100 | 1.1, 1.2 unkey from a cancelled task / behind 20 queued polls | Pass (unkey 90 ms) |
| IC-7100 | 1.3, 1.4 bridge, key under poll load | Pass (`T 0` 0.74 s, no poll errors) |
| IC-7100 | 1.5 IC7100Validator | Pass 14/14 after `c04d640` (AM read back as AM-N since v1.3.0); XIT skipped (not supported) |
| IC-7600 | 2.1, 2.2 PTT | Pass (unkey 82 ms) |
| IC-7600 | 2.4 PSK / PSK-R / PKTUSB, 2.5 NR | Pass. `m` passband matches Hamlib for USB, PKTUSB, CW, RTTY, AM after `779ba7a` (was a fixed per-mode value); FM reports 15000 where Hamlib reports 12000 (open) |
| IC-9700 | 3.1 connection, modes | Pass |
| IC-9700 | 3.2 PTT | Keys and unkeys. The radio reports TX for up to about 0.5 s after it ACKs an unkey (frame log in `e749b17`), so a single read straight after `setPTT(false)` can say TX; the test should poll |
| IC-9700 | 3.3 LAN connect | Pass; empty credentials refused with `authenticationFailed` |
| IC-9700 | 3.4 LAN reads, restart within 5 s | Pass after `e8b0ec5` (the bridge now disconnects on Ctrl-C; a killed session made the radio refuse the next connect) |
| IC-9700 | 3.5 LAN set and restore | Pass after `6457bfb` and `9ccb592`: VFO A frequency and mode were read and written on the CI-V operating band, not the selected band (Hamlib uses `25`/`26`). PKTUSB from D-STAR is refused by the radio, as it is for Hamlib |
| IC-9700 | 3.6 LAN link loss | Pass. 20 s outage: recovers without reconnect. 90 s: stays down without `--auto-reconnect`; with it, recovers by itself 2-4 minutes after the pull, once the radio's own session timeout expires (`d6d7327` logs each attempt) |
| IC-9700 | 3.7 Hamlib network client | Skipped (owner decision 2026-12-10). Upstream Hamlib (`8e7062d`) has `net_auto_reconnect` with the same 1-30 s backoff and documents the same radio session hold (`network_session.c:128-132`); it does not unkey after a reconnect |
| IC-9700 | 3.8 keyed during link loss | The radio does **not** unkey when its link drops; unkeyed by hand after about 24 s. The library's unkey after reconnect reaches it only once the reconnect succeeds (not observed on a still-keyed radio). Known limit: use the radio's TX time-out timer |
| IC-7100 / 7600 / 9700 | 4 memory `H`/`h` | Not applicable as written: Hamlib declares no memory fields for these radios (ic7100.c:290, ic7600.c:249, ic9700.c:285), so the bridge refuses `H` (RPRT -11) rather than write zeros to every setting. The library's memory API was checked instead |
| IC-7100 / 7600 / 9700 | `memoryWriteReadClear` (channel 99 write, read back, clear) | Pass on all three after `c8b9f06` (the `1A 00` layout had never been a real radio's: the IC-7600 now uses its manual's record, the others Hamlib's select-and-copy-from-VFO route). IC-7100 14.074 USB and IC-7600 14.074 USB, IC-9700 446.000 FM; each radio's VFO left as it was |
| IC-7600 | Feature groups (frequency, mode, signal strength) | Pass (2026-12-10) |
| IC-7600 | 2.6 tune under a concurrent status poll (`frequencyUnderPolling`, the MacWinlink gateway-browser case) | Pass (2026-12-10), three runs: 180 tunes with 122 poll rounds alongside (frequency, mode, PTT every 20 ms); no tune error, no readback mismatch, no poll error. Through v1.4.1 about one in four failed |
| IC-7600 | 2.7 command after a cancelled command (`commandAfterACancelledCommand`, found while writing 2.6) | Pass after the fix (2026-12-10), twice: 0 of 30 failed (15 reads and 15 tunes, each after one cancelled 1-15 ms in). Before it, 30 of 30 failed with `invalidResponse`, and the cleanup with "Radio rejected VFO selection": the cancelled command's reply stayed on the port for the next one. Same in v1.4.1. MacWinlink's `GatewayTuneDebouncer` cancels a tune already under way, so a second click could fail the next tune. 2.6 re-run after the fix: pass |
| IC-7100 | 2.7 command after a cancelled command | Pass (2026-12-10): 0 of 30 failed |
| IC-9700 | 2.7 command after a cancelled command | Pass (2026-12-10, second bench Mac): 0 of 30 failed at 145 MHz with the VHF band selected; the radio returned to 145.030 D-STAR |
| IC-7600, IC-7100 | 2.6 and 2.7 re-run on the second bench Mac | Pass (2026-12-10): IC-7600 60 tunes with 40 poll rounds alongside and no failure, then 0 of 30; IC-7100 0 of 30. Each radio returned to its starting frequency and mode |
| IC-9700 | Signal strength, rapid frequency changes | Pass (2026-12-10) |
| K2 | 5.1 K2HardwareTests | Pass with `K2_STOP_BITS=1` after `afe0a9d` (power read 5 W as 1 W since v1.4.0), `2b27625` (port held after a test until the process exited, since v1.2.18) and `5aeb77a` (test expectations). PTT confirmed by the operator: TX and RF on the W2 in USB |
| K2 | 5.2 K2Validator | Pass 13/13 |
| K2 | 5.3 bridge split | Pass; `G XCHG` is not a K2 operation (Hamlib `k2.c:42`) |
| K2 | 5.4 `G TUNE` | Pass after `f78eeaa` (sent Hamlib's `SWH20`, which the K2 ignores; now `SW20`, KIO2 rev E): tune carrier and KAT2 tune on an antenna |
| TH-D72 | 6.1 THD72Validator | Pass 6/6 (2026-12-10) after `readKenwoodPTTAck`: frequency, FM/FM-N, Band A/B, power, PTT, busy flag. Needs Menu 350 PC PORT ON and GPS PC Output OFF; the APRS TNC may stay on. Before the fix each PTT cycle left the radio's `TX 0`/`N` replies unread and the next command failed (`Radio rejected BY 0`). No numeric S-meter over CAT (busy flag only), as in Hamlib. PTT seen by the operator: a 3 s key through `RigController.setPTT` showed TX on the radio and returned to receive (09:53, dummy load) |

The bench K2 sits behind a USB-serial adapter that garbles the K2's 8-N-2; it
was run at 8-N-1 through `RadioDefinition.withSerialDefaults(_:)` (`75c76a4`).

### Additional radios, 2026-12-10

| Radio | Result |
| --- | --- |
| ID-51A Plus | Pass: `ID51Validator` (frequency set/read/restore, FM and D-STAR set/read, S-meter, PTT keyed 3 s and seen by the operator) through the DATA jack with the OPC-2350LU at 9600 baud, address 86h, no echo. Hamlib `rigctl -m 3084` read the same frequency and mode. Promoted to `.hardware` |
| ID-5100 | Untested. Its [DATA] jack carries cloning, low-speed DV data and GPS only; CI-V control is on the [SP2] (REMOTE) jack through a CT-17-type CI-V cable (ID-5100A/E full manual, rear panel and Function > CI-V). No such cable reached the radio on the bench, so it stays `.definition` |

## Bench run 2026-12-24 (v1.6.0 candidate)

**Result: the IC-7100, IC-7600, IC-9700 (USB and LAN), Elecraft K2 and ID-51A Plus keep their
hardware verification on the v1.6.0 changes.** Run against
[BENCH_RUN_SHEET_v1.6.0](BENCH_RUN_SHEET_v1.6.0.md) on the MacBook Air bench, with Hamlib 4.7.2
(Homebrew) for comparison. IC-9700 sections 2 and 8 ran at `593f108`; everything else at `70c1eb1`
(`593f108` plus the Icom VFO restore fix `9dd7c8e`). The TH-D72A was not run and stays at its
2026-12-10 bench. Full per-step tables are in the sheet's "Results, 2026-12-24".

| Radio | Step | Result |
| --- | --- | --- |
| IC-7100 | 1.1, 1.3, 1.4 | Pass; `IcomReleaseValidator` 16 of 16 |
| IC-7100 | 2.1 to 2.5 levels and power | Pass: `L AF 0.5` reads `0.501961`; `L RFPOWER 50` gives `RPRT -1` and leaves the power unchanged; `powerControl` exact |
| IC-7100 | 3.2 memory, 8 gain levels, 10.1 DATA, 10.3 AGC | Pass (14074000 USB; PKTUSB 3000 then USB 2400; AGC 2, 5, 3) |
| IC-7100 | 7.1 PTT unkey | Pass: from a cancelled task, and behind 20 queued polls (unkey 0.083 s) |
| IC-7600 | 1.1 to 1.4 | Pass; `frequencyUnderPolling` 60 tunes in 16.5 s with 40 poll rounds, no failure; validator 15 of 15 |
| IC-7600 | 2.1 to 2.5, 3.1, 8, 10.3 | Pass (`L RFPOWER 50` gives `RPRT -1`; memory 14.074 USB; AGC 2, 5, 3) |
| IC-7600 | 6.1, 6.2 power 0 | `L RFPOWER 0` gives `RPRT 0` and reads `0.000000`; keyed 1 s at minimum power and unkeyed; restored to `1.000000` |
| IC-7600 | 7.1, 7.2 PTT | Pass (unkey 0.081 s with 20 reads queued; `pttControl`) |
| IC-7600 | 9 Sub band | With the restore fix, `07 D2` answers Main after `get_vfo_info Sub` |
| IC-9700 | 1.1, 1.3, 1.4 | Pass. `modeControl` first failed ("Radio rejected mode lsb") with the radio in DV/DR mode; Hamlib 4.7.2 sent the same `26 00 00 00 01` and got the same refusal. Passes in FM. AGC MEDIUM and SLOW are refused in FM (validator now runs AGC in USB) |
| IC-9700 | 2.1 to 2.5, 8 | Pass (`0.501961`; `RPRT -1`; `powerControl` 5/10/25/50% exact; COMP stores coarse steps, 0.25 reads `0.227451`) |
| IC-9700 | 3.2 memory, 10.2 DATA, 10.3 AGC | Pass with the restore fix (446.000 FM; PKTUSB 3000 then USB; AGC 2, 5, 3). Memory read back 445800000 before the fix, with Sub left selected |
| IC-9700 | 9 Sub band | Bug confirmed at `593f108` (after a Sub read `07 D2` answered Sub and `l AF` read the Sub knob); fixed in `9dd7c8e` and re-measured |
| IC-9700 | 7.2 PTT | Keyed and unkeyed through the bridge, seen by the operator |
| IC-9700 (LAN) | 4.1, 4.2 reconnect loop | 8 of 8 and 20 of 20 pass, each ready in under 1 s, each ending `✓ Disconnected` |
| IC-9700 (LAN) | 4.3, 4.4 cable pulls | Not run (owner's decision) |
| K2 | 5.1 `AI` restore | Pass: `AI0`, set to `AI2`, left at `AI2` after the bridge disconnected, restored to `AI0` |
| K2 | 5.2 to 5.4 | Pass: connection, frequency, `f`/`m` (7100000 USB 2400); `L RFPOWER 0.04` and `50` give `RPRT -1`; `0.5` reads `0.466667` |
| K2 | `get_dcd` | `RPRT -5` timeout: the real K2 does not answer `BY;`, and Hamlib 4.7.2 `rigctl -m 2021` also prints "Communication timed out". Parity |
| ID-51A Plus | 7.3 `ID51Validator` | 4 of 4: frequency, mode (FM, D-STAR), S-meter S0, PTT keyed and unkeyed and seen by the operator (the tool's "did it transmit?" prompt had no stdin over ssh) |
| ID-51A Plus | 7.5 `dump_state`, `dump_caps` | Pass: 5 W high power (`1000 5000`), `Max power: 5 W` |

Known limits found:

- The bench K2's Prolific USB-serial adapter works only at one stop bit (6 of 6 clean at 8-N-1, 6 of 6
  garbled at 8-N-2), so all K2 steps ran with `K2_STOP_BITS=1`; the K2's real 8-N-2 was not
  exercised. Not a library failure.
- The IC-9700 refuses a Main tune to the band Sub is on, and refuses mode sets in DV/DR mode.
- A TM-D710GP was connected through the control-head COM jack and answered only `ID`, `FV` and `TY`;
  it was not benched and stays `.definition`.
- Not benched: 3.3 (IC-7600 front-panel channel read; no tool), 6.3, 7.4 (TH-D72A).

## Bench run 2026-12-25 (v1.7.0 candidate)

**Result: no radio's status changes.** The IC-7100, IC-7600, IC-9700 (USB and LAN), K2, ID-51A Plus and
TH-D72A were run against [BENCH_RUN_SHEET_v1.7.0](BENCH_RUN_SHEET_v1.7.0.md) on branch
`bench/v170-driver` over `ssh test-mac` with the operator present, with Hamlib 4.7.2 (Homebrew) for
comparison. Of 51 rows, 41 passed, 3 failed (1.5, 6.4, 8.17; each since fixed, retest pending), 2
were partial and 5 were not run. Per-step results are in the sheet.

| Radio | Step | Result |
| --- | --- | --- |
| IC-7100 | Bridge reads on VFO B, `I` split, health monitor, `c` / `get_ctcss_sql` / `b` | Pass: no `07` select, the radio stays on VFO B |
| IC-7100 | Memory sets (bank D channel 90), `getMemoryChannel(1, bank: .a)`, `M WFM 0`, `L RFPOWER 0` | Pass; the first write stored 50.122 not 50.125 because the dial was being turned |
| IC-7100 | 1.5 IF shift | Fail: `14 04` NAKed. Fixed after the bench (refused, nothing sent); retest pending |
| IC-7100 | 8.17 CI-V transceive on, polling | Fail: 22 of 132 polls failed on collisions with the radio's own frames. Transaction retry added; idle polling clean (84 polls); dial-turn retest pending |
| IC-7100 | `h currVFO 0` | No `07`, but a `0E D3` SET was sent. Fixed after the bench; retest pending |
| IC-7600 | `07 D2` at connect, bridge reads on Sub, `I` split, `s`, `i` / `x`, health monitor | Pass |
| IC-7600 | Memory sets (channel 90), unsolicited updates with transceive on in its menu | Pass; scope refused |
| IC-7600 | 1.5 IF shift | Fail as the IC-7100; same fix, retest pending |
| IC-9700 (USB) | Unsolicited updates, commands while listening, `ptt-latency`, scope, Doppler, SAT transmit | Pass. Scope needs CI-V USB baud 115200 (4.1 sweeps/s; NAK at 19200). Validator group for Sub band off failed on radio state and was not rerun |
| IC-9700 (USB) | `getMemoryChannel(1, band: .vhf144)` | Failed first (the record is 67 bytes, one block); fixed and re-read on the radio |
| IC-9700 (LAN) | Unsolicited updates, commands while listening, scope (29.5 sweeps/s), stop / cancel / disconnect | Pass |
| IC-9700 (LAN) | 6.4 auto-reconnect after a cable pull | Fail: never reconnected in 5 minutes. Plain UDP socket per attempt written after the bench; retest pending (6.5 not run) |
| K2 | Memory and `memoryChannelCount()` refusals, bridge levels, `--stop-bits 1` | Pass |
| ID-51A Plus | `ID51Validator` | 4 of 4; the operator confirmed it transmitted. No echo frames, no timeouts, no transceive frames |
| TH-D72A | `THD72Validator` | 6 of 6; the operator confirmed it keyed |
| TH-D72A | Memory export (channels 1-8), import refused, `get_dcd` on bands A and B, mode list and bandwidths | Pass; the mode list equals Hamlib model 2033. The control band is now set at connect (`BC 0`); retest pending |

Not run: IC-7600 front-panel channel read (6.1), TM-D710GP (6.6), IC-7100 `H 1` channel write (7.5),
IC-7600 `S 1 VFOA` (8.13), the 5-minute polls. Open findings and the retests still needed are listed
in the sheet.

## Bench run 2026-12-30 (v1.7.0 candidate, operator retests)

**Result: no radio's status changes.** The retests left open on 2026-12-25 to 29 were run on the
bench Mac with the operator at the radios, against
[BENCH_RUN_SHEET_v1.7.0](BENCH_RUN_SHEET_v1.7.0.md) ("Rechecked on 2026-12-30"), with Hamlib 4.7.2
(Homebrew) for comparison. Nothing was keyed. Five defects were found and fixed the same day and
rechecked on the radio.

| Radio | Step | Result |
| --- | --- | --- |
| IC-7100 | 8.17 dial turn with CI-V Transceive on, polling | Pass: 850 polls, no errors, 244 frequency and 5 mode events, one `FC` jam absorbed by the retry |
| IC-7100 | Front-panel SPLIT then `s`, `i`, `x` | Pass: `1 VFOA`, the TX VFO name stays the last one set |
| IC-7100 | CI-V link | Frequency replies arrived corrupted for part of the day (Hamlib's `rigctl` failed the same way); clean after the USB cable was reconnected. Cause not found |
| IC-7600 | Front-panel SPLIT then `s`, `i`, `x` | Pass: `1 Main` |
| IC-9700 (USB) | `sat-tx --uplink-band` refusal | Pass: refused with no PTT frame sent |
| IC-9700 (USB) | Banded memory write (144 MHz channel 99, scratch) | Tone types 0-3 written and read back. Cross tone types 6-9 are rejected by the radio (`FA`); the library now refuses them unsent |
| IC-9700 (LAN) | 6.4 / 6.5 cable pull | Not run (skipped by the owner) |
| ID-51A Plus | VFO B receiver settings, `\get_dcd`, VFO-targeted writes from the other band | Pass. `R None` was refused (taken as a VFO name); fixed and rechecked |
| TH-D72A | Control band at connect, split, `THD72Validator` gate and power restore | Pass; `VMC 0,0` answers `?` |
| TH-D72A | `\dump_state` against Hamlib model 2033 | Function masks advertised RIT / XIT and `TIME` was missing; fixed and rechecked. `\get_parm` added a stray `RPRT 0`; fixed |

Bench mistake recorded in the sheet: IC-9700 144 MHz memory channel 9 was erased by a tool bug
(since fixed).
