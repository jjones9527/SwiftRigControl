# v1.7.0 bench run sheet

**Status: run on 2026-12-25** over `ssh test-mac` with the operator at the radios, on branch
`bench/v170-driver` (PR #119). Of 51 rows, 41 passed, 3 failed (1.5, 6.4, 8.17; each since fixed, retest pending), 2 were
partial (2.1, 3.1) and 5 were not run (6.1, 6.5, 6.6, 7.5, 8.13). Findings are listed below the tables.

**Operator retests closed on 2026-12-30** on the bench Mac itself, with the operator at the radios
(see "Rechecked on 2026-12-30" at the end): the TH-D72A, ID-51A Plus, IC-7600, IC-9700 and IC-7100
items all ran. Five defects were found and fixed that day (TH-D72 `dump_state` masks and `TIME`,
the `get_parm` reply, `R None`, IC-9700 cross-tone memory writes). The IC-9700 LAN cable pull
(6.4, 6.5) was skipped by the owner and is the one item not run.

This sheet lists the changes since v1.6.0 that reach a **hardware-verified** radio (IC-7100,
IC-7600, IC-9700 USB and LAN, K2, ID-51A Plus, TH-D72A), plus the v1.6.0 items that were not run.
The reasoning behind each row is in CHANGELOG `[Unreleased]` and in ROADMAP 5.10.7. The v1.6.0
sheet is [BENCH_RUN_SHEET_v1.6.0](BENCH_RUN_SHEET_v1.6.0.md); this sheet does not repeat what it
already covered.

Two kinds of step:

- **(U) Unattended.** Receive only: nothing keys the transmitter. These can run over `ssh test-mac`
  with nobody at the radio. A few change a setting or write a scratch memory channel; each says how
  it is put back.
- 🔴 **(Operator)** keys the transmitter. Connect a dummy load, set the power to 10 W or less, and
  be at the radio.

Record each step as pass or fail with the date in the Result column. A failure goes into a GitHub
issue with the console output.

## Setup (once)

- **Bench Mac.** Reach it with `ssh test-mac` and build a scratch checkout of the release candidate
  there (clone, `swift build`, then `cd Tools/SwiftRigControlTools && swift build`). Hamlib 4.7.2
  `rigctl` is at `/opt/homebrew/bin/rigctl` for byte comparisons.
- **Unattended versus operator.** Receive-only checks may run unattended over ssh. Anything that
  keys the transmitter needs the operator at the radio and a dummy load.
- **PTT confirmation without a terminal.** Set `RIGCONTROL_PTT_CONFIRM=<radio>` (the operator agrees
  to key) and `RIGCONTROL_PTT_OBSERVED=<radio>` (the operator saw it key). The value must name the
  radio, for example `IC-7600` or a comma list such as `IC-7600,K2`; case, spaces and hyphens are
  ignored, and there is no `all`. These replace the 2026-12-24 workaround of running the test bundle
  directly with `echo y |`.
- **Ports.** They move between sessions. Find them by diffing `ls /dev/cu.*` before and after
  plugging in, and by the USB serial numbers in `ioreg -r -c IOSerialBSDClient`. As a starting
  point only, on 2026-12-24 they were: IC-9700 `/dev/cu.usbserial-142220` (19200), IC-7100
  `/dev/cu.usbserial-14610`, IC-7600 `/dev/cu.usbserial-141320`, K2 `/dev/cu.usbserial-14240`,
  ID-51 `/dev/cu.usbserial-AI03LPZZ` (9600). `SLAB_USBtoUART` is a RIGtalk that only echoes; do not
  mistake it for the K2.
  `export IC7100_SERIAL_PORT=…` (and `IC7600_`, `IC9700_`, `K2_`, `THD72_`, `ID51_SERIAL_PORT`) in
  each ssh session.
- **K2.** On its Prolific adapter it answers correctly only with ONE stop bit (garbled at 8-N-2).
- **IC-9700.** It must not be in DV/DR mode (it refuses mode sets there). It refuses a Main tune to
  the band Sub is on; swap the bands with `07 B0`. AGC is fixed in FM, so run AGC checks in USB.
  Take the LAN address and credentials from the operator at bench time; do not write them into this
  sheet or a log.
- **K2 `get_dcd`.** The real K2 does not answer `BY;`, so `get_dcd` times out, as Hamlib does.
- **COMP.** On the Icoms it is stored in coarse steps (0.25 reads back 0.227451); compare with
  tolerance.
- **rigctld steps** use two terminals (over ssh, run A in the background with `&` and stop it with
  `kill -INT %1`, never `kill -9`):
  - **A** runs the bridge: `cd Tools/SwiftRigControlTools && swift run RigctldEmulator -r <MODEL> -s <PORT> -b <baud>`
    (`IC-7100`, `IC-7600`, `IC-9700`, `ID-51`, `K2`).
  - **B** runs Hamlib's client: `rigctl -m 2 -r localhost:4532 <command> […]`. Long commands have no
    backslash on the `rigctl` line (`get_dcd`, `dump_state`). To see the bridge's own reply, use
    `printf '\get_dcd\n' | nc -w 1 localhost 4532`.
  - Watch the bytes on the wire by adding `--trace` to A (every write and read is printed to stderr
    as `TX` / `RX` hex), or compare against `rigctl -m <model> -u` for the filter lines.
  - Stop A before running a suite on the same radio; only one program can open the port.
- **Library rows** (1.5, 1.6, 3.7, 5.x, 6.1, 7.1, 7.2, 8.1-8.9, 8.17) run through the bench driver,
  which traces the wire and prints `PASS` / `FAIL` / `RECORD` lines:
  `cd Tools/SwiftRigControlTools && swift run Bench170 <subcommand> --radio <MODEL> (--serial <PORT> [--baud N] | --lan <host>)`.
  Subcommands: `id`, `ifshift`, `refusals`, `health`, `mem-export`, `mem-import --confirm-write`,
  `mem-read`, `listen`, `scope`, `doppler`, and the two that key (`ptt-latency`, `sat-tx`; both
  refuse without `RIGCONTROL_PTT_CONFIRM=<radio>`). `swift run Bench170 --help` lists the options;
  `HardwareValidation/README.md` maps subcommands to rows. LAN credentials come from
  `ICOM_LAN_USER` / `ICOM_LAN_PASSWORD` in the environment.

## 1. Wave 1 (carried from ROADMAP 5.10.7)

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 1.1 (U) | IC-7100 on VFO B, IC-7600 on Sub, IC-9700 on Sub: A running; B: `rigctl -m 2 -r localhost:4532 f m` | `f` and `m` send a plain `03` / `04` read with no `07` select; the radio stays on VFO B / Sub Pass 2026-12-25: IC-7100 on VFO B and IC-7600 on Sub send plain reads, no `07`; IC-9700 with Sub selected sends `25 00` / `26 00` / `15 01`, no `07`. The IC-9700 `25 00` read answers Main, not Sub (Findings). |
| 1.2 (U) | IC-7600 with Sub selected before connecting: start A, then B `f` | The `07 D2` read at connect reports Sub; the radio stays on Sub Pass 2026-12-25: IC-7600: `07 D2` at connect reports Sub; the radio stays on Sub. |
| 1.3 (U) | rigctld `I` (split TX frequency) on the IC-7100 and IC-7600 | Writes the other VFO (exchange, write, exchange: `07 B0`, `05`, `07 B0`); VFO A and the display are as before Pass 2026-12-25: IC-7600 and IC-7100: `0F` read, `0F 01`, `07 B0`, `05`, `07 B0`. `I` leaves split on, as Hamlib does. |
| 1.4 🔴 **(tool keys without asking)** | ID-51A Plus (the definition now has `echoesCommands: true`), low power, dummy load: `cd Tools/SwiftRigControlTools && swift run ID51Validator` with `RIGCONTROL_PTT_CONFIRM=ID-51` and `RIGCONTROL_PTT_OBSERVED=ID-51` | 4 of 4 pass: frequency, mode, S-meter, PTT Pass 2026-12-25: ID-51A Plus: `ID51Validator` 4 of 4; the operator confirmed it transmitted. |
| 1.5 (U) | IF shift 50% on the IC-7100 and IC-7600: `L IF_SHIFT`-style set through the library or bridge, then read | Sends code 128, reads 50, the knob is centred; values outside 0-100 are refused Fail 2026-12-25: IC-7100 and IC-7600 NAK `14 04`; the library throws `invalidResponse`. Hamlib has no IF shift level for either radio. See Findings. Fixed after the bench: refused with `unsupportedOperation`, nothing sent; retest pending. |
| 1.6 (U) | K2: `setMemoryChannel` through the library (after wave 3 also `getMemoryChannel`) | Refused with `unsupportedOperation`; no bytes sent Pass 2026-12-25: K2: refusals sent 0 bytes; `memoryChannelCount()` 0. |

## 2. Wave 2: Icom link and echo handling

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 2.1 (U) | IC-7100, IC-7600, IC-9700 (USB) and the ID-51A Plus: run each radio's validator (`IcomReleaseValidator ic7100 $IC7100_SERIAL_PORT --no-prompt`, then `ic7600`, `ic9700`; `ID51Validator` for the ID-51) and a 5-minute poll at the default interval | Every non-skipped group passes; no `.busy` errors and no retries logged Partial 2026-12-25: IC-7600 15 pass / 0 fail / 2 skip, IC-7100 16/0/2 (`--no-prompt`); IC-9700 5 pass, 1 fail (Sub band off, `07 D1` NAK; radio state), not rerun (radio now at 115200 and the validator has no baud option); ID-51 4/4 (row 1.4). The 5-minute polls were not run. |
| 2.2 (U) | ID-51A Plus over its cable (no echo): reads and writes through the bridge | Commands complete without waiting out a timeout Pass 2026-12-25: ID-51A Plus: no echo frames, replies about 40 ms, no timeouts. |

## 3. Wave 2: bridge reads the current VFO

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 3.1 (U) | IC-7100 on VFO B, IC-7600 and IC-9700 on Sub: `printf '\get_dcd\n' \| nc -w 1 localhost 4532`, with the squelch open and then closed | Only `15 01` is sent (no `07`); reads 1 with the squelch open, 0 closed; the radio stays on VFO B / Sub Partial 2026-12-25: squelch open: only `15 01`, reads 1, on IC-7100 and IC-7600 (IC-9700 on Sub sent `15 01` in row 1.1). The squelch-closed half was not run. |
| 3.2 (U) | TH-D72A on band B: `\get_dcd` | Sends `BY 1` (band B) Pass 2026-12-25: TH-D72A: band A sends `BY 0`; after `V VFOB` it sends `BY 1`. The bridge used its believed band and did not read `BC` at connect. Connecting to a TH-D72 now sends `BC 0` (band A), so band B needs `V VFOB` first. Changed 2026-12-26 (mock-tested, retest pending): with split on, PTT keys band B (`BC 1`) and `getSplit` returns the state set through `setSplit`; check `S 1 VFOB`, `s` and `VMC 0,0`. |
| 3.3 (U) | IC-7100 on VFO B: `rigctl -m 2 -r localhost:4532 c` and `get_ctcss_sql` with no VFO token | No `07` sent; the radio stays on VFO B Pass 2026-12-25: IC-7100: `c` and `get_ctcss_sql` send only `1B 00` / `1B 01`. |
| 3.4 🔴 | IC-7100 on VFO B, CW mode, dummy load, operator present (it keys): `b` (send_morse) | The mode check sends no `07`; the radio stays on VFO B Pass 2026-12-25: IC-7100 on VFO B, CW, 10% on a dummy load: mode read then `17`, `RPRT 0`, no `07`; stays on VFO B. |
| 3.5 (U) | IC-7100 `h currVFO 0` (emulated get_channel) | Prints the radio's actual tone and tone-squelch values (not 0); no `07` sent Pass 2026-12-25: IC-7100 sends no `07`, but the trace shows `TX 0E D3` (a SET) during the read; see Findings. |
| 3.6 (U) | `y 2` on the IC-7100 and IC-9700 (via `nc`) | `RPRT -11` Pass 2026-12-25: IC-7100 and IC-9700 answer `RPRT -11`. |
| 3.7 (U) | Health monitor, 5 s heartbeat, one minute: IC-7100 on VFO B, then IC-7600 on Sub | The radio never leaves VFO B / Sub: no display flicker, no relay click; the probe is a plain read with no `07` Pass 2026-12-25: 60 s at 5 s: IC-7100 11 plain `03` reads, IC-7600 11 (plus one `07 D2` read at connect); no `07` select. |

## 4. Wave 2: filter widths over the bridge

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 4.1 (U) | IC-7100, IC-7600, IC-9700, K2, ID-51A Plus, TH-D72A: compare the filter lines of `\dump_state` and `\get_modes` with `rigctl -m <model> -u` (Hamlib 4.7.2; model numbers as in the catalog) | The filter lines are equal Pass 2026-12-25: K2, IC-7600, IC-7100, IC-9700 and ID-51A Plus equal Hamlib (mode list and bandwidths). TH-D72A equal too: the earlier fail was a measurement artifact (`rigctl -m 2 -u` printed netrigctl's own static caps); rechecked on the real radio with `rigctl -m 2 -r localhost:4533 1` and `\get_modes` / `\dump_state`: AM FM FMN, widths AM 9 kHz, FM 14 kHz, FMN 7 kHz, equal to `rigctl -m 2033`. |
| 4.2 (U) | `rigctl -m 2 -r localhost:4532 M USB 0 m` against our bridge on the IC-7100 | `m` reports the radio's normal width (2400 in USB), not 3000 Pass 2026-12-25: IC-7100 `M USB 0` then `m` reads USB 2400. |

## 5. Wave 2: memory channel sets and K2 channel count

Use a scratch channel the operator names. Never clear channels: leave `clearingUnlistedChannels`
unset. Record the channel's original contents first and put them back afterwards.

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 5.1 (U) | IC-7600 (full records): export a small range holding one known scratch channel and one blank channel | The scratch channel is in the set; the blank one is in `skipped` Pass 2026-12-25: IC-7600 channel 90 (written by import, as 29.600 FM BENCH tone 88.5); blank channel 91 in `skipped`. |
| 5.2 (U) | Change the scratch channel on the radio, then import the saved set | The channel is restored (frequency, mode, filter, tone, name) Pass 2026-12-25: IC-7600 channel 90 changed to 28.400 USB, re-imported. |
| 5.3 (U) | Export the same range again and `diff(to:ignoring:)` it against the first export (ignore fields the radio normalises, for example the filter) | The diff is empty Pass 2026-12-25: IC-7600: re-export diff is empty. Channel 90 left programmed. |
| 5.4 (U) | IC-7100 (frequency and mode only): repeat 5.1-5.3 | Same results; a set holding a name, tone or offset fails for that channel on import; the radio is left in VFO mode Pass 2026-12-25: IC-7100 bank D ch 90 (bank A ch 90/91 hold real repeaters): import, export, change, re-import, diff empty; ch 91 skipped; set with name/tone/offset fails with `unsupportedOperation`; radio left in VFO mode. The first write stored 50.122 not 50.125 because the dial was being turned during the VFO-based write. Ch 90 left at 50.122 USB. |
| 5.5 (U) | K2: `exportMemoryChannels(1...5)`, `importMemoryChannels` and `getMemoryChannel(1)` (memory content read/write is refused on every Elecraft radio) | Each refused with `unsupportedOperation` before any I/O; no bytes sent Pass 2026-12-25: K2: all refused, 0 bytes. |
| 5.6 (U) | K2: `memoryChannelCount()` | Returns 0 Pass 2026-12-25: K2: returns 0. |

## 6. Carried over from v1.6.0 (not run then)

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 6.1 (U) | v1.6.0 3.3: program a channel on the IC-7600 front panel (frequency, mode, tone, name), then read it back through the library (`getMemoryChannel`, or an `exportMemoryChannels` of that channel: this now serves as the tool the v1.6.0 sheet lacked) | Frequency, mode, filter, tone and name decode; a blank channel throws `commandFailed` Not run as specified (no channel programmed from the front panel). Covered only indirectly: rows 5.1-5.3 exported and decoded a library-written IC-7600 channel; a blank channel was skipped, not thrown. |
| 6.2 🔴 | v1.6.0 6.3: `L RFPOWER 0` on the IC-7100 and IC-9700, dummy load (optional; the code path is shared) | The radio gets `14 0A 00 00`; `l RFPOWER` reports what the radio says, not a floored `0.050000`; restore the power Pass 2026-12-25: IC-7100 and IC-9700: `14 0A 00 00`, `l RFPOWER` reads 0.000000; no keying. Restored (IC-7100 0.749, IC-9700 1.0). |
| 6.3 🔴 | v1.6.0 7.4: TH-D72A, dummy load: `cd Tools/SwiftRigControlTools && RIGCONTROL_PTT_CONFIRM=TH-D72A swift run THD72Validator` (reads `THD72_SERIAL_PORT`; PC PORT on, Menu 350; the validator now keys only when `RIGCONTROL_PTT_CONFIRM=TH-D72A` is set, and sends PTT off if keying fails part-way; without it the PTT test is skipped). The radio cannot report PTT, so watch it | 6 of 6 pass Pass 2026-12-25: TH-D72A: `THD72Validator` 6 of 6 with the operator present; the operator confirmed it keyed. Power test ends on a 5 W request; operator to check the level. |
| 6.4 🔴 | v1.6.0 4.3: IC-9700 LAN: `RigctldEmulator -r IC-9700 -l "$IC9700_LAN" --auto-reconnect`; B `rigctl -m 2 -r localhost:4532 f m`; pull the radio's network cable for 90 s, plug it back, wait for A to print the reconnect (2-4 minutes), then at once `f m f m f m`. Repeat two or three times | After the reconnect every `f` prints a frequency and every `m` a mode; no `FB`-style failure and no value one command behind Fail 2026-12-25: cable pulled 13:57:15, replugged about 13:59; `--auto-reconnect` never reconnected in 5 minutes (handshake timeouts to 14:04), while a fresh process connected at once. See Findings. Fix written after the bench (plain sockets per attempt); retest pending. |
| 6.5 🔴 | v1.6.0 4.4: as 6.4 but key first (`T 1`), on a dummy load at 10 W or less; unkey by hand after about 15 s unless waiting for the reconnect | After the reconnect the library unkeys the radio, and the next `f m f m` reads correctly. **Be ready to unkey by hand** Not run: skipped because 6.4 failed. |
| 6.6 (U) | TM-D710GP, connected through the **PC jack on the radio body** (the control-head COM jack answers only `ID`, `FV` and `TY`), 9600 baud: connect and read frequency and mode | Answers beyond `ID` / `FV` / `TY`; record what works. Nothing is claimed for this radio until it does Not run: TM-D710GP skipped. |

## 7. Wave 3: handheld memory export and bridge mode lists

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 7.1 (U) | TH-D72A (PC PORT on, Menu 350): the operator stores channel 5 as 145.500 MHz FM, shift +, offset 600 kHz, tone 88.5 Hz on, name "RPTR", and leaves channel 6 blank. Run `exportMemoryChannels(5...6)` and capture the raw `ME 005` reply | Channel 5 = frequency 145_500_000, mode FM, name "RPTR", tone 88.5, duplex offset 600_000; channel 6 is in `skipped`. Record the mode digit (offset 46), the tone number (offset 25) and whether the tone index is 0- or 1-based Pass 2026-12-25: TH-D72A: existing channels 1-8 (none blank) decode frequency, mode, tone, offset, name. Tone index is 0-based; shift 1 is +, 2 is -; mode digit 0 is FM. The blank-to-skipped path was not exercised; operator to confirm one channel on the display. |
| 7.2 (U) | TH-D72A: `importMemoryChannels` of the set from 7.1 | Refused with `unsupportedOperation` before any I/O (Hamlib's TH-D72 write is a stub) Pass 2026-12-25: TH-D72A: refused with `unsupportedOperation`, 0 bytes. |
| 7.3 (U) | IC-7100, IC-7600, IC-9700, K2, ID-51A Plus, TH-D72A: `printf '\get_modes\n' \| nc -w 1 localhost 4532` through `rigctl -m 2` (our bridge), and `rigctl -m <model> -u` or `\get_modes` for the same radio | The mode list is equal (for example `0x1401dbf` for the IC-7100, `0xc8e` for the K2) Pass 2026-12-25: equal to Hamlib on K2, IC-7600, IC-7100, IC-9700 and ID-51A Plus (AM FM D-STAR); TH-D72A passes as in row 4.1. |
| 7.4 (U) | IC-9700 (not in DV / DR): `M PKTUSB 0`; IC-7100: `M WFM 0` | Both answer `RPRT 0` even though the mode list omits them. Put the IC-9700 and IC-7100 back on their previous mode Pass 2026-12-25: IC-9700 `M PKTUSB 0` `RPRT 0` (restored USB); IC-7100 `M WFM 0` `RPRT 0` (restored PKTUSB FIL1). |
| 7.5 (U) | IC-7100, from `nc`: `H 1`, then `<freq> USB 2400 f` on one line. Use a scratch channel the operator names (write its original contents down first) | Two replies: the `H` reply, then the frequency. **This WRITES a memory channel.** Put it back afterwards by importing the saved export of that channel (or re-entering it on the front panel) Not run: no scratch channel was named; the row writes a memory channel. |

## 8. Wave 4: unsolicited updates, scope, Doppler, banked memory, bridge levels and split

Several rows change the radio's VFO, split or SAT state. Each says how to put it back; note the
starting state first. Rows 8.1-8.9 and 8.17 call library API: run them with `Bench170`
(`listen`, `scope`, `doppler`, `mem-read`, `ptt-latency`, `sat-tx`; see Setup).

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 8.1 (U) | IC-9700, USB then LAN: `setFunction(.civTransceive, enabled: true)`, `startUnsolicitedUpdates()`, then turn the dial and change mode with no commands running | `frequencyChanged` and `modeChanged` events arrive for each change. Restore the CI-V transceive menu setting afterwards Pass 2026-12-25: IC-9700 USB: 443 `frequencyChanged` + 4 `modeChanged` in 45 s; LAN: 370 + 5 in 30 s. Transceive restored off. |
| 8.2 (U) | IC-9700 while listening: poll `frequency()` and `isPTTEnabled()` for a minute while turning the dial | No `invalidResponse` or `commandFailed`; every poll returns Pass 2026-12-25: IC-9700 USB: 308 polls, no errors, 317 events; LAN: 218 polls, no errors. |
| 8.3 🔴 | IC-9700 while listening, dummy load, 10 W or less: key and unkey | The unkey lands promptly (no more than about 20 ms of added wait) Pass 2026-12-25: IC-9700 `ptt-latency` at 10% on a dummy load: key 40/23/15 ms, unkey 32/27/31 ms; PTT off at the end. |
| 8.4 (U) | IC-9700 over USB: `startSpectrumScope()` for 30 s. Count sweeps per second, check amplitudes per sweep, compare edges with the display in Center and Fixed (and Scroll-F if settable); show the Sub scope; run commands meanwhile | Each sweep has 475 amplitudes; edges match the display; `.sub` sweeps appear with the Sub scope shown; commands still succeed. Record sweeps per second Pass 2026-12-25: IC-9700 USB at 115200: 475 amplitudes, 4.1 sweeps/s, no errors in 209 polls; the operator confirmed the Center display (+/-10 kHz) and Fixed edges 144.000-144.500; `.sub` sweeps appear with the Sub scope shown. At 19200 the radio NAKs `27 11 01`. Scroll-F not checked. |
| 8.5 (U) | IC-9700 over LAN: `startSpectrumScope()` for 30 s; then `stopSpectrumScope()`; repeat and end by cancelling the reading task; repeat and end with `disconnect()` | Single-division frames reassemble into sweeps. `stopSpectrumScope()`, cancellation and `disconnect()` each send `27 11 00`; after the stop the port goes quiet Pass 2026-12-25: IC-9700 LAN: 29.5 sweeps/s, 475 amplitudes each; stop, cancel and disconnect each send `27 11 00`; quiet after. |
| 8.6 (U) | IC-7100: `startUnsolicitedUpdates()` and `startSpectrumScope()`. IC-7600: `startUnsolicitedUpdates()` with transceive off, then on in the radio's menu, and `startSpectrumScope()`. ID-51A Plus: `startUnsolicitedUpdates()` | IC-7100 throws `unsupportedOperation` for both. IC-7600 updates work only with transceive on in its menu; scope is refused. ID-51A Plus: record whether it sends transceive frames at all Pass 2026-12-25: IC-7100 refuses both; IC-7600 transceive off gave no events in 95 s, on gave 663 `frequencyChanged` + 9 `modeChanged` in 30 s (attributed to `.sub`), scope refused; ID-51A Plus sends no transceive frames (0 bytes while the dial was turned). |
| 8.7 (U) | IC-9700 with SAT off: `prepareSatelliteOperation()`; then `applyDopplerCorrection` for a known pair at range rate 0; then the tracker at 1 Hz over a simulated pass | SAT shows on the display; Main shows the downlink and Sub the uplink with Main still selected; the tracker moves both within the update policy. Turn SAT off afterwards Pass 2026-12-25: IC-9700: SAT on, Main 145.900 / Sub 435.100 with Main still selected; 20-step pass applied; SAT off; Main 144.170 / Sub 445.800 restored. Display not watched. |
| 8.8 🔴 | IC-9700 in SAT mode, dummy load, low power: transmit; then retune the uplink while transmitting | It transmits on Sub; the uplink retune neither unkeys nor glitches. Turn SAT off afterwards Pass 2026-12-25: Rerun with both bands checked safe (SAT, uplink 435.091 LSB, 10%): key 28 ms, 2 uplink retunes while keyed (PTT stayed on), unkey 30 ms, SAT off. An earlier run keyed by mistake (see Findings). |
| 8.9 (U) | IC-7100 `getMemoryChannel(1, bank: .a)`; IC-9700 `getMemoryChannel(1, band: .vhf144)`; capture the raw `1A 00` reply for each | Each returns the stored channel (read only). No writes unless the operator names a scratch channel Pass 2026-12-25: IC-7100 bank A ch 1 (444.125 FM, tone, +5 MHz); IC-9700 ch 1 (146.745 FM `VE2RAO Aylmer`, -600 kHz) after a fix; first IC-9700 read failed (67-byte record). |
| 8.10 (U) | Bridge levels: K2 `L AF 0.5` and `l AF`, then `l STRENGTH`; ID-51 `L RF 0.5`; IC-7100 `\dump_state` | K2 `L AF 0.5` answers `RPRT -11` and `l AF` answers `RPRT -1` with nothing on the wire; `l STRENGTH` still reads. ID-51 `L RF 0.5` answers `RPRT -11`. The IC-7100 level lines are `0x1000ff74637fff` / `0x10007000637fff` Pass 2026-12-25: K2 `L AF` `RPRT -11`, `l AF` `RPRT -1` with no wire traffic, `STRENGTH` reads; ID-51 `L RF 0.5` `RPRT -11`; IC-7100 level lines match. |
| 8.11 (U) | Bridge split, each starting from split off. IC-9700 with Main selected: `S 1 VFOA`. Put back: `S 0 VFOA` and reselect Main | `RPRT 0`; SPLIT on; selection unchanged Pass 2026-12-25: IC-9700 `S 1 VFOA` `RPRT 0` (`0F 01`), selection unchanged, restored. Not in DV/DR (in DR it answered `RPRT -9`). |
| 8.12 (U) | IC-7100 on VFO A: `S 1 VFOA`, then `s`. Put back: `S 0 VFOA` and `V VFOA` | `RPRT 0`; the radio is on VFO B with SPLIT on; `s` answers `1` / `VFOA` Pass 2026-12-25: IC-7100: `07 01`, `0F 01`, `s` answers 1 / VFOA; get_vfo VFOB. Operator visual not checked. |
| 8.13 (U) | IC-7600 with Main selected: `S 1 VFOA`. Put back: `S 0 VFOA` and select Main | `RPRT 0`; the radio is on Sub with SPLIT on Not run. |
| 8.14 (U) | IC-7600: `S 1 VFOB`, then `s`. Put back: `S 0 VFOA` and select Main | `s` answers `1` / `Sub` Pass 2026-12-25: IC-7600: `s` answers 1 / Sub. |
| 8.15 (U) | IC-7100: `V VFOB`, then `s`. Put back: `V VFOA` | `s` answers `0` / `VFOB` Pass 2026-12-25: IC-7100: `V VFOB`, `s` answers 0 / VFOB. Operator visual not checked. |
| 8.16 (U) | IC-7100, IC-7600 or IC-9700: `S 0 VFOA`, then `i` and `x` (watch the wire); then `S 1 VFOB` and `i`. Put back: `S 0 VFOA` | `i` answers `0`; `x` answers an empty line then `0`; no CAT traffic for either. After `S 1 VFOB`, `i` reads VFO B's frequency Pass 2026-12-25: IC-7600 only: `i` 0, `x` blank then 0, no traffic; after `S 1 VFOB`, `i` reads Sub 14200000. |
| 8.17 (U) | IC-7100 with CI-V transceive on in the menu, no wave-4 API started: poll frequency and mode while turning the dial | Unchanged behaviour: every command succeeds Fail 2026-12-25: IC-7100 transceive on, polling only: 508 polls gave 20 `busy` and 51 `invalidResponse`; traced run (132 polls): 5 `busy`, 1 `commandFailed`, 16 `invalidResponse`, from CI-V collisions with transceive frames. See Findings. Transaction retry added; idle polling clean on IC-7100 (84 polls) and IC-9700 (62 polls); dial-turn retest pending. |

## Findings (2026-12-25)

Status is as of the end of the day; "fixed" means changed on the branch and not yet re-benched
unless it says so.

- **IC-9700 banked memory record is 67 bytes**, one block, not the 114 the code expected; the first `getMemoryChannel` failed. Fixed (`IC-9700 banked memory record has one channel block`); re-read passes. Fixed 2026-12-26 (mock-tested, retest pending): `MemoryChannel.crossToneMode` carries the IC-9700 split tone types (6-9), read and write.
- **IF shift `14 04` is NAKed by the IC-7100 and IC-7600** (row 1.5); the library threw `invalidResponse`. Hamlib has no `RIG_LEVEL_IFSHIFT` for either radio (it uses PBT in/out). Fixed (`Icom: refuse IF shift before I/O where 14 04 does not exist`); retest pending.
- **`h` emulation sent `0E D3`** (scan resume on, a SET) during a read on the IC-7100. Fixed (`Icom: never send 0E D3 to read scan resume`); retest pending.
- **Bridge tool startup read moved the IC-7100 off VFO B.** The `RigctldEmulator` startup read used an explicit VFO A. Fixed in the tool: with `--trace` it now sends nothing at start (`RigctldEmulator --trace: no startup VFO A read`).
- **IC-9700 scope over USB needs 115200 baud** (with CI-V USB Port set to Unlink from REMOTE). At 19200 the radio NAKs `27 11 01`. USB gives 4.1 sweeps/s (11 divisions take about 240 ms at 115200) against 29.5 over LAN. Fixed: documented (`Docs: IC-9700 scope over USB needs CI-V USB baud 115200`).
- **IC-9700 `25 00` reads Main with Sub selected**, while plain `03` answers Sub; `25 01` is the Main other VFO. The bridge `f` with no VFO token therefore reads Main when Sub is selected. Same bytes as Hamlib; recorded, no change.
- **IC-7100 transceive collisions (row 8.17).** Our commands collide with the radio's transceive frames: garbled echo gives `invalidResponse`, a `FC FC FC FC FC` jam in the reply gives `busy`, a transceive frame taken as the reply to `07 00` gives `commandFailed`. Hamlib `icom_transaction` (`frame.c:662-688` at `ba5c3640c`) retries the transaction 3 times with a 100 ms pause. Fixed (`Icom: retry a failed CI-V exchange as Hamlib's icom_transaction does`); idle polling is clean on the IC-7100 (84 polls) and IC-9700 (62 polls); the dial-turn retest is pending. A trailing `FC` jam with no frame after it still ended as a timeout; fixed 2026-12-26 (mock-tested, retest pending): treated as a collision at once.
- **LAN auto-reconnect stuck after the cable pull (row 6.4).** One handshake timed out at the probe step after 10.7 s, then every attempt (about every 33 s) timed out at the socket step until 14:04, although the radio answered ping at 14:01 and a fresh process connected at once. Fixed, cause inferred (`Icom LAN: plain BSD UDP sockets, so a reconnect after a cable pull can succeed`); retest pending (rows 6.4 and 6.5).
- **TH-D72A bridge mode and filter tables.** Not a defect: the earlier report came from `rigctl -m 2 -u` printing netrigctl's own static caps. The manifests already had the radio, and the bridge matches Hamlib model 2033 (rows 4.1, 7.3). Closed.
- **TH-D72A control band.** Hamlib sets the band at open; we did not. Fixed (`TH-D72/D74/D75: establish the control band at connect; v reads BC`); retest pending. TM-D710/TM-V71 and TH-F6A/F7E did not read the control band at connect; fixed 2026-12-26 (mock-tested, retest pending).
- **`THD72Validator` has no `RIGCONTROL_PTT_CONFIRM` gate** and keys without asking (row 6.3). Fixed 2026-12-26 (retest pending): it keys only with `RIGCONTROL_PTT_CONFIRM=TH-D72A`. Its power level is now put back (`Tools: sat-tx uplink-band guard, THD72Validator power restore, IcomReleaseValidator --baud`); retest pending.
- **`THD72Protocol.getSplit` parses `BC n,m` but the radio answers `BC n`** (Hamlib `thd72.c:315-330` has the same inconsistency). Fixed 2026-12-26 (mock-tested, retest pending): `getSplit` returns the state set through `setSplit`.
- **TH-D72 `dump_state` differs from Hamlib** in TX range modes (ours include AM), 7 RX ranges against 2, low-power floor 1 W against 50 mW, and tuning steps (ours have 100 kHz, lack 8.33 kHz). Fixed 2026-12-26 (mock-tested, retest pending): Hamlib's own ranges and steps (`HamlibRangeManifest`), in rigctld's order.
- **Hamlib keeps receiving after a hard LAN receive error** where we end the socket's stream. Still open (2026-12-26 only made LAN reads end at a collision byte).
- **TH-D72A port only echoes with the TNC on.** The TNC must be off for CAT.
- **TH-D72A tone index is 0-based** in the standard 42-tone table (12 = 100.0, 15 = 110.9, 16 = 114.8, 18 = 123.0, 21 = 136.5); shift 1 is +, 2 is -; mode digit 0 is FM.
- **ID-51A Plus sends no transceive frames** on the data cable (0 bytes while the dial was turned).
- **IC-9700 RF power is per band.** In SAT the 70 cm transmit band read 100% and was set to 10% for the test, then restored to 100%.
- **Bench procedure mistake at 13:51.** A Doppler setup step with a swapped pair (downlink 435.1 on Main) failed ("Radio rejected frequency 435100000") and left SAT on with the earlier pair (Main 145.903 / Sub 435.091 LSB). The next command in the same chain, `sat-tx`, ran anyway and keyed for about 5 s on Sub, 435.091 MHz LSB (the 70 cm port, not the port with the dummy load), at the 100% setting, with no modulation source. The operator was told. This was a mistake in how the bench commands were chained, not a library defect. Rule adopted: each keying step is its own command, run only after reading back the transmit band. Fixed: `Bench170 sat-tx` now needs `--uplink-band` and refuses to key unless the SAT transmit band reads inside it; retest pending. Row 8.8 was rerun properly with both bands checked.
- **K2 needs `--stop-bits 1`** on its Prolific adapter (4800 baud).
- **The operator's app listens on port 4532**, so from 14:10 the bench bridge used port 4533. That app also holds the IC-7600 port from about 14:10.

## Retests still needed (operator)

Helpers, ports, the K2 stop-bit flag and the safety rules: [`Scripts/bench/README.md`](../Scripts/bench/README.md).

Pruned 2026-12-29: items that passed on the receive-only rechecks (2026-12-27, -28, -29, below)
are gone. None of these key the transmitter except where marked. Grouped by what each needs.

**Hands on the radio**

- IC-9700 LAN, physical cable pull (6.4, 6.5, waves 6 and 8): **skipped for v1.7.0 by the owner
  on 2026-12-30**; not run. Pull for less than the liveness timeout and the session stays
  connected; for longer, the loss reason is socket error, auto-reconnect recovers, and a command
  meanwhile fails at once (RPRT -6) instead of waiting out the timeout.

**Optional**

- `sudo pfctl` on the bench Mac to rehearse the LAN loss without pulling the cable.

**No radio here**

- TM-V71 / TH-F6A: raw reply to `AI`; `MN 005` on an unnamed channel; TH-F6A `MR 0,005` tone field.
- TM-D710GP (PC jack unverified), K3 / KX3, CHIRP export: see ROADMAP.

## Rechecked after the fixes (2026-12-25, read only, no operator)

- IC-9700 LAN with the plain-socket layer: 5 connect / read / close cycles in a row, then 152 polls in 20 s with no errors.
- 1.5 on the IC-7100: `ifShift()` and `setIFShift(50)` refused with `unsupportedOperation`, 0 bytes sent.
- `h currVFO 0` on the IC-7100: 54 frames, all reads; no `0E` and no `14 04` frame.

## Rechecked on 2026-12-27 (receive only, no operator, main at `5ed6070`)

PTT read 0 before and after every step. Nothing keyed. ID-51 and TH-D72A were not connected.

- 1.5 on the IC-7600: PASS. `ifShift()` and `setIFShift(50)` refused, 0 bytes sent.
- IC-7100 and IC-7600 `X`: PASS. `X LSB 2400` sends `0F 01` first, then writes the mode on the
  other VFO; `s` then prints `1 VFOB` (IC-7100) / `1 Sub` (IC-7600). A repeated `S 1` sends
  nothing. Split was turned off again and the modes were unchanged.
- IC-7600 cold `s` / `x` / `i`: `0 Main`, empty mode and `0`, `0`; byte for byte what rigctl 4.7.2
  prints on the same radio.
- IC-9700 USB: `16 5A` is read at connect. Cold `s` prints `0 currVFO`, as rigctl 4.7.2 does.
  `S 0 VFOA` sends `16 5A` once (the double read in the audit is the simulator). `S 1 Sub` turns
  satellite mode on; `V VFOA` / `V VFOB` send `07 D0` / `07 D1`; `I` / `X` answer RPRT -1 with
  nothing sent. With satellite mode already on, a cold `s` / `i` / `x` matches rigctl 4.7.2.
- IC-9700 in-session `i` / `x` in satellite mode: FAIL as merged (`i` printed Main's frequency,
  `x` RPRT -8), fixed the same day and rechecked: `i` 435091292, `x` `LSB 0` then `LSB 2400`,
  `s` after `S 0 VFOA` `0 Main`, the same as rigctl 4.7.2 on the radio.
- IC-9700 LAN: PASS. Connect and 22 `f` / `m` polls in 45 s, no errors (new receive-error path).
- IC-9700 memory export, channels 1 to 30: PASS, 30 channels read. None uses a cross tone type.
- IC-7100 `listen --poll`: 88 polls, no errors. No dial was turned, so 8.17 is still open.
- K2: PASS for `t`, `f`, `m`, `s`, `i`, `v` through the bridge at one stop bit (`-C stop_bits=1`).
  The first attempt passed `--stop-bits 1`, which is the `Bench170` flag; the bridge ignored it,
  ran at the K2's 8-N-2 and the replies came back garbled, as this adapter always does at two stop
  bits (see the v1.5.0 and v1.6.0 sheets). `m` printed
  `USB 2400` where rigctl 4.7.2 printed `USB 1600`; fixed the same day and rechecked: `m` sends
  `MD;` `K22;` `FW;` `K20;` and prints `USB 1600` (FL2, `FW160040`), as rigctl does. The bridge
  now refuses an unknown option and accepts `--stop-bits 1`.
- Side effect: the IC-9700 was on a 444.100 MHz D-STAR DUP+ channel (memory or DR mode). `V VFOA`
  put it in VFO mode, and a later `F 444100000` set VFO A to 444.100 MHz. Its earlier VFO A
  frequency was not recorded. Press MEMO or DR on the radio to go back.

## Not on this sheet

The FT-100 / FT-817 family, Ten-Tec (Orion, Orion II, Eagle, Jupiter), IC-92D, IC-9100 / IC-910H and
X6100 changes are for radios we do not own; they stay definition-only and mock-tested. This includes
the wave-3 Kenwood HF and Yaesu newcat memory content, the Jupiter frequency read-back and the
IC-9100 findings. Wave 4 adds, with the same status: the IC-9100 / IC-910H Hamlib-following VFO
selects, split and passband changes; the IC-746 family split-TX exchange wrap; TS-570 / TS-850
split-channel writes; KX2 / KX3 antenna selection; TH-D74 / TH-D75 PTT and step rounding; the
Jupiter port flush; and CSV import and export of memory channel sets (no real CHIRP export has been
compared).

## After the bench

- Record the results in `Documentation/RADIO_VERIFICATION_STATUS.md`.
- Tick the matching boxes in ROADMAP 5.10.7 and replace "Mock-tested only" in CHANGELOG with what
  the bench showed.

## Rechecked on 2026-12-28 (receive only, no operator, branch `wave8/integration` at `9816827`)

PTT read 0 before and after every step. Nothing keyed. IC-9700 over USB only.

- IC-9700 satellite mode, wave 8 item 1: PASS. Starting state: satellite mode off, Main
  444.100000 USB 3000. `S 1 Sub` turned satellite mode on (Main 145.902920 USB 2400, Sub
  435.091292 LSB). In one session: `X USB 0` sent `07 D1, 03, 03, 04, 1A 03, 1A 06, 06 01,
  1A 03 28, 1A 06 00 00, 07 D0, 03, 03`, all ACKed, and `x` then read `USB`; `I 435091292` sent
  `05 92 12 09 35 04` on Sub and `i` read it back; `X LSB 0` restored Sub to LSB 2400. Main read
  145.902920 USB 2400 before and after. `V VFOB` then `M LSB 0` sent `04, 1A 03, 1A 06, 06 00,
  1A 03 28, 1A 06 00 00` with no select, as Hamlib; `V VFOA` `m` read Main unchanged. `S 0 VFOA`
  turned satellite mode off (`16 5A 00`, `0F 00`); the radio was back at 444.100000 USB 3000.

## Rechecked on 2026-12-29 (receive only, no operator, main at `7bcd32d`)

PTT read 0 before and after every step. Nothing keyed. Includes the #841 server queue change.

- IC-7100 `Bench170 listen --enable-transceive --poll`, 30 s: PASS for polling (172 polls, no
  `invalidResponse` / `commandFailed`). `civTransceive` is refused on the IC-7100, and no one
  turned the dial, so no events arrived; that half stays an operator retest.
- K2 `setIFFilter` (wave 7): PASS. Starting at FL4 (`FW160040`); `.filter1`, `.filter2`, `.filter3`
  each set and read back through the library; the extended reply after FL3 was `FW170030`. The
  radio was put back on FL4 with the same extended form (`K22;` `FW00004;` `K20;`) and read
  `FW160040` again.
- Bridge smoke on IC-7100, IC-7600, IC-9700 (USB) and K2: `f`, `m`, `s`, `t`, `l STRENGTH` all
  answered; `t` 0 on each. IC-9700 LAN: 10 polls in 20 s, all answered, no errors.


## Rechecked on 2026-12-30 (receive only, main at `b52da15`, then with the same day's TH-D72 fixes)

Nothing keyed. PTT read 0 before and after on the Icoms and the K2 (the TH-D72A cannot report
PTT; `RIGCONTROL_PTT_CONFIRM` was unset).

- Bridge smoke (`t`, `f`, `m`, `s`, `t`) on the IC-7600, IC-9700 (USB, 115200) and K2
  (`-C stop_bits=1`): PASS.
- **IC-7100 link fault (cleared later the same day, cause not found).** With CI-V Transceive ON (set by the operator for 8.17), before
  and after a power cycle, frequency replies arrive corrupted: `03` answers
  `FE FE E0 88 03 00 40 02 06 00` with no `FD` (the dial is at 7.234.000, so `23 07` became
  `02 06`), often followed by `FC FC FC FC FC`. Short replies (`1C 00`, `04`, `FB`) are intact.
  Hamlib 4.7.2 `rigctl -m 3070 f` fails the same way on the same port (timed out, then bus
  collision on `25 00`), so this is not the library. No other process on the bench Mac had a
  radio port open, and 10 s of passive listening saw 0 bytes. The sources are unchanged since the
  2026-12-29 recheck (172 clean polls). The fault survived a power cycle and was gone after the radio was turned off and its USB
  cable unplugged and reconnected (below).
- TH-D72A control band at connect (wave 6): PASS. Connect sends `BC 0` only; no `ID` / `AI`.
- TH-D72A split (waves 5 and 6): PASS. `S 1 VFOB` sends `VMC 0,0` and `VMC 1,0`, the radio
  answers `?` to both (so `VMC 0,0` is not accepted), then `BC 1`; RPRT 0 and `s` prints
  `1 VFOB`. `S 1 VFOA` answers RPRT -1 with nothing sent. `S 0 VFOA` sends `BC 0`; `s` prints
  `0 VFOA`.
- TH-D72A `\dump_state` against `rigctl -m 2033 dump_state` (4.7.2) on the radio: ranges, tuning
  steps and filters identical. FAIL as merged on two masks, fixed the same day and rechecked:
  get / set func was `0x81008430` (RIT and XIT left at the capability default) and is now
  `0x8430` as Hamlib; get parm was `0x2` and is now `0x22` (APO | TIME). Set parm stays `0x2`
  against Hamlib's `0x22`, on purpose: `thd72_set_parm` refuses TIME.
- TH-D72A `\get_parm TIME` (new): PASS. `RT` answers `RT 20261230101614` and the bridge prints
  36974; rigctl 4.7.2 read 36817 six seconds after our 36811 on the earlier pass. `\get_parm APO`
  prints 0, as rigctl. `\set_parm TIME 100` and `J 100` answer RPRT -11 with nothing sent.
- `\get_parm` reply framing: FAIL as merged (the value was followed by a stray `RPRT 0`), fixed
  the same day and rechecked: the value alone, as rigctld 4.7.2 prints for its dummy rig.
  `\get_parm ?` prints `APO TIME ` and `\set_parm ? 0` prints `APO ` then `RPRT 0`.
- `THD72Validator` without `RIGCONTROL_PTT_CONFIRM`: PASS, 5/5 with the PTT test skipped (the
  gate holds); power read 5 W before and was restored to 5 W. Afterwards VFO A 144.390000 FM,
  split off, as at the start.
- ID-51A Plus (`/dev/cu.usbserial-AI03LPZZ`, 9600). Starting state: band B selected, 145.030000
  FM, tone 88.5, DCS 023, shift none, offset 600 kHz; band A 444.400000 D-STAR, shift +, offset
  5 MHz. PTT read 0 before and after every session.
  - Wave 5: PASS. After `V VFOB`, `C 885` sends `1B 00 00 08 85`, `D 23` `1B 02 00 00 23`, `R +`
    `0F 12`, `O 600000` `0D 00 60 00`; each ACKed and read back, with no `07` select.
  - Wave 6: PASS. `V VFOB` then `\get_dcd` sends `15 01` and prints 0.
  - Wave 8: PASS. With B selected, `F VFOA 145500000` sends `07 D0`, `05 00 00 50 45 01`,
    `07 D1`; `f` still reads B 145030000 and `f VFOA` reads 145500000. `M VFOA FM 0` sends
    `07 D0`, `06 05 01`, `07 D1`.
  - Wave 9: PASS. On A, `C VFOB 885` sends `07 D1`, `1B 00 00 08 85`, `07 D0`; `f` still reads
    A. `c VFOB` routes the same way. `dcd(vfo: .b)` (library call) was not run.
  - `R None`: FAIL as merged (RPRT -1 with nothing sent: `None` was taken as a VFO name), fixed
    the same day and rechecked: `R None` and `\set_rptr_shift None` send `0F 10`.
  - Bench procedure mistake: `M VFOA FM 0` was sent before band A's mode had been read, so
    band A went from D-STAR to FM. Put back with `M VFOA D-STAR 0` (`06 17 01`) and read back
    D-STAR 6000. Band A's frequency was put back to 444.400000 and B's shift to none; the end
    state matches the starting state above.
- IC-7600 front-panel SPLIT (wave 6, operator at the radio, nothing keyed): PASS. Starting state
  10.147.130 PKTUSB 3000, split off. `V VFOA` sent `07 D0`; `s` printed `0 Main`. With SPLIT
  pressed on the panel, `s` re-read `0F` (`0F 01`) and printed `1 Main`: the TX VFO name stayed
  the last one set. In that state `i` read Sub 14.164.190 (`07 D1`, `03`, `07 D0`), `x` read
  LSB 2400 (`07 B0`, `04`, `1A 06`, `07 B0`) and `f` still read Main. With SPLIT pressed again,
  `s` read `0F 00` and printed `0 Main`; frequency and mode as at the start. PTT 0 throughout.
- IC-9700 `sat-tx --uplink-band` refusal (operator present, dummy load on the 430 MHz port):
  PASS. Starting state Main 444.100000 D-STAR DUP+, satellite mode off. `doppler --seconds 3
  --leave-sat-on` turned satellite mode on (Main 145.902920, Sub 435.091292). `sat-tx
  --uplink-band vhf144` with `RIGCONTROL_PTT_CONFIRM=IC-9700` answered "refused: Sub (transmit)
  reads 435.091292 MHz, not in --uplink-band vhf144; not keying" and sent no `1C` frame at all.
  `U SATMODE 0` turned satellite mode off; the radio read 444.100000 D-STAR, `0F 12`, PTT 0.
- IC-9700 cross tone types 6 to 9 (`crossToneMode`), 144 MHz band channel 99 as scratch (blank
  before; owner's permission): FAIL as merged, fixed the same day and rechecked. The radio
  answered `FA` to all four cross-tone `setMemoryChannel(_:band:)` writes. Raw trials on channel
  99 only: a byte-for-byte copy of channel 8's record (tone type 7) was `FA`, in memory mode and
  in VFO mode, with the echo intact; 114-byte, no-select-byte and no-name layouts were `FA`; the
  copy with the tone-type nibble set to 0, 1, 2 or 3 was stored and 4 to 9 were `FA`. So the
  radio reports types 6 to 9 but takes only 0 to 3 in a write, as its manual's `1A 00` table
  lists. The library now refuses a cross tone before any I/O. Recheck with `Bench170 mem-cross`:
  the four cross modes refused with nothing sent; no tone, TONE 110.9, TSQL 88.5 and DTCS 023
  channels (146.520 FM, DUP- 600 kHz, name SCRATCH, blank call sign fields) each written and
  read back; channel 99 blanked again (`1A 00 01 00 99 FF`, `FB`). First bench run of the
  IC-9700 banded write. Side effect: the raw trial sent `07`, so the radio is in VFO mode
  (444.100000 FM); press MEMO or DR to go back.
- **Bench procedure mistake: 144 MHz memory channel 9 was erased.** The first version of
  `mem-cross` restored a blank scratch channel by sending `1A 00 01 <ch> FF` and encoded the
  channel number wrongly (`(n % 100) / 10 << 4` is `(n % 100) / 160` in Swift), so the blank
  write went to channel 09 instead of 99 and the radio acknowledged it. Channels 8 and 10 hold
  Ottawa repeaters, so channel 9 very likely held one too; its contents were not read first and
  no copy exists on the bench Mac (the 2026-12-27 export is the 430 MHz band). The operator was
  told. Fixed in the tool (parenthesised, and the encoding is checked before anything is sent).
- IC-7100 after the USB cable was unplugged and reconnected: the link is clean. `listen --poll`,
  12 s: 70 polls, no errors, no `FC` bytes, frequency replies intact (`03 00 40 23 07 00`).
- IC-7100 dial turn with CI-V Transceive ON (8.17 and wave 5, operator at the radio): PASS.
  `Bench170 listen --poll --seconds 150` while the dial was turned and the mode changed: 850
  polls, no errors; 244 `frequencyChanged` and 5 `modeChanged` events; 250 transceive frames on
  the wire and one `FC` jam, absorbed by the transaction retry.
- IC-7100 front-panel SPLIT (wave 6, operator at the radio, nothing keyed): PASS. Starting state
  7.095.900 LSB 2400, split off. `V VFOA` sent `07 00`; `s` printed `0 VFOA`. With SPLIT pressed
  on the panel, `s` re-read `0F` (`0F 01`) and printed `1 VFOA`: the TX VFO name stayed the last
  one set. In that state `i` read VFO B 14.300.000 (`07 01`, `03`, `07 00`), `x` read LSB 2400
  (`07 B0`, `04`, `1A 06`, `07 B0`; the same as `m VFOB`) and `f` still read VFO A. With SPLIT
  pressed again, `s` read `0F 00` and printed `0 VFOA`; frequency and mode as at the start.
  PTT 0 throughout.

Left for after v1.7.0: the IC-9700 LAN cable pull (skipped by the owner), `dcd(vfo: .b)` on the
ID-51 as a library call, and the radios the bench does not have.
