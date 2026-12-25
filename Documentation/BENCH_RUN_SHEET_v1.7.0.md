# v1.7.0 bench run sheet

**Status: not yet run.** The radios were disconnected after the v1.6.0 bench on 2026-12-24;
everything below is mock-tested only until this sheet is run.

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
| 1.1 (U) | IC-7100 on VFO B, IC-7600 on Sub, IC-9700 on Sub: A running; B: `rigctl -m 2 -r localhost:4532 f m` | `f` and `m` send a plain `03` / `04` read with no `07` select; the radio stays on VFO B / Sub | |
| 1.2 (U) | IC-7600 with Sub selected before connecting: start A, then B `f` | The `07 D2` read at connect reports Sub; the radio stays on Sub | |
| 1.3 (U) | rigctld `I` (split TX frequency) on the IC-7100 and IC-7600 | Writes the other VFO (exchange, write, exchange: `07 B0`, `05`, `07 B0`); VFO A and the display are as before | |
| 1.4 🔴 **(tool keys without asking)** | ID-51A Plus (the definition now has `echoesCommands: true`), low power, dummy load: `cd Tools/SwiftRigControlTools && swift run ID51Validator` with `RIGCONTROL_PTT_CONFIRM=ID-51` and `RIGCONTROL_PTT_OBSERVED=ID-51` | 4 of 4 pass: frequency, mode, S-meter, PTT | |
| 1.5 (U) | IF shift 50% on the IC-7100 and IC-7600: `L IF_SHIFT`-style set through the library or bridge, then read | Sends code 128, reads 50, the knob is centred; values outside 0-100 are refused | |
| 1.6 (U) | K2: `setMemoryChannel` through the library (after wave 3 also `getMemoryChannel`) | Refused with `unsupportedOperation`; no bytes sent | |

## 2. Wave 2: Icom link and echo handling

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 2.1 (U) | IC-7100, IC-7600, IC-9700 (USB) and the ID-51A Plus: run each radio's validator (`IcomReleaseValidator ic7100 $IC7100_SERIAL_PORT --no-prompt`, then `ic7600`, `ic9700`; `ID51Validator` for the ID-51) and a 5-minute poll at the default interval | Every non-skipped group passes; no `.busy` errors and no retries logged | |
| 2.2 (U) | ID-51A Plus over its cable (no echo): reads and writes through the bridge | Commands complete without waiting out a timeout | |

## 3. Wave 2: bridge reads the current VFO

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 3.1 (U) | IC-7100 on VFO B, IC-7600 and IC-9700 on Sub: `printf '\get_dcd\n' \| nc -w 1 localhost 4532`, with the squelch open and then closed | Only `15 01` is sent (no `07`); reads 1 with the squelch open, 0 closed; the radio stays on VFO B / Sub | |
| 3.2 (U) | TH-D72A on band B: `\get_dcd` | Sends `BY 1` (band B) | |
| 3.3 (U) | IC-7100 on VFO B: `rigctl -m 2 -r localhost:4532 c` and `get_ctcss_sql` with no VFO token | No `07` sent; the radio stays on VFO B | |
| 3.4 🔴 | IC-7100 on VFO B, CW mode, dummy load, operator present (it keys): `b` (send_morse) | The mode check sends no `07`; the radio stays on VFO B | |
| 3.5 (U) | IC-7100 `h currVFO 0` (emulated get_channel) | Prints the radio's actual tone and tone-squelch values (not 0); no `07` sent | |
| 3.6 (U) | `y 2` on the IC-7100 and IC-9700 (via `nc`) | `RPRT -11` | |
| 3.7 (U) | Health monitor, 5 s heartbeat, one minute: IC-7100 on VFO B, then IC-7600 on Sub | The radio never leaves VFO B / Sub: no display flicker, no relay click; the probe is a plain read with no `07` | |

## 4. Wave 2: filter widths over the bridge

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 4.1 (U) | IC-7100, IC-7600, IC-9700, K2, ID-51A Plus, TH-D72A: compare the filter lines of `\dump_state` and `\get_modes` with `rigctl -m <model> -u` (Hamlib 4.7.2; model numbers as in the catalog) | The filter lines are equal | |
| 4.2 (U) | `rigctl -m 2 -r localhost:4532 M USB 0 m` against our bridge on the IC-7100 | `m` reports the radio's normal width (2400 in USB), not 3000 | |

## 5. Wave 2: memory channel sets and K2 channel count

Use a scratch channel the operator names. Never clear channels: leave `clearingUnlistedChannels`
unset. Record the channel's original contents first and put them back afterwards.

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 5.1 (U) | IC-7600 (full records): export a small range holding one known scratch channel and one blank channel | The scratch channel is in the set; the blank one is in `skipped` | |
| 5.2 (U) | Change the scratch channel on the radio, then import the saved set | The channel is restored (frequency, mode, filter, tone, name) | |
| 5.3 (U) | Export the same range again and `diff(to:ignoring:)` it against the first export (ignore fields the radio normalises, for example the filter) | The diff is empty | |
| 5.4 (U) | IC-7100 (frequency and mode only): repeat 5.1-5.3 | Same results; a set holding a name, tone or offset fails for that channel on import; the radio is left in VFO mode | |
| 5.5 (U) | K2: `exportMemoryChannels(1...5)`, `importMemoryChannels` and `getMemoryChannel(1)` (memory content read/write is refused on every Elecraft radio) | Each refused with `unsupportedOperation` before any I/O; no bytes sent | |
| 5.6 (U) | K2: `memoryChannelCount()` | Returns 0 | |

## 6. Carried over from v1.6.0 (not run then)

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 6.1 (U) | v1.6.0 3.3: program a channel on the IC-7600 front panel (frequency, mode, tone, name), then read it back through the library (`getMemoryChannel`, or an `exportMemoryChannels` of that channel: this now serves as the tool the v1.6.0 sheet lacked) | Frequency, mode, filter, tone and name decode; a blank channel throws `commandFailed` | |
| 6.2 🔴 | v1.6.0 6.3: `L RFPOWER 0` on the IC-7100 and IC-9700, dummy load (optional; the code path is shared) | The radio gets `14 0A 00 00`; `l RFPOWER` reports what the radio says, not a floored `0.050000`; restore the power | |
| 6.3 🔴 **(tool keys without asking)** | v1.6.0 7.4: TH-D72A, dummy load: `cd Tools/SwiftRigControlTools && swift run THD72Validator` (reads `THD72_SERIAL_PORT`; PC PORT on, Menu 350). The radio cannot report PTT, so watch it | 6 of 6 pass | |
| 6.4 🔴 | v1.6.0 4.3: IC-9700 LAN: `RigctldEmulator -r IC-9700 -l "$IC9700_LAN" --auto-reconnect`; B `rigctl -m 2 -r localhost:4532 f m`; pull the radio's network cable for 90 s, plug it back, wait for A to print the reconnect (2-4 minutes), then at once `f m f m f m`. Repeat two or three times | After the reconnect every `f` prints a frequency and every `m` a mode; no `FB`-style failure and no value one command behind | |
| 6.5 🔴 | v1.6.0 4.4: as 6.4 but key first (`T 1`), on a dummy load at 10 W or less; unkey by hand after about 15 s unless waiting for the reconnect | After the reconnect the library unkeys the radio, and the next `f m f m` reads correctly. **Be ready to unkey by hand** | |
| 6.6 (U) | TM-D710GP, connected through the **PC jack on the radio body** (the control-head COM jack answers only `ID`, `FV` and `TY`), 9600 baud: connect and read frequency and mode | Answers beyond `ID` / `FV` / `TY`; record what works. Nothing is claimed for this radio until it does | |

## 7. Wave 3: handheld memory export and bridge mode lists

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 7.1 (U) | TH-D72A (PC PORT on, Menu 350): the operator stores channel 5 as 145.500 MHz FM, shift +, offset 600 kHz, tone 88.5 Hz on, name "RPTR", and leaves channel 6 blank. Run `exportMemoryChannels(5...6)` and capture the raw `ME 005` reply | Channel 5 = frequency 145_500_000, mode FM, name "RPTR", tone 88.5, duplex offset 600_000; channel 6 is in `skipped`. Record the mode digit (offset 46), the tone number (offset 25) and whether the tone index is 0- or 1-based | |
| 7.2 (U) | TH-D72A: `importMemoryChannels` of the set from 7.1 | Refused with `unsupportedOperation` before any I/O (Hamlib's TH-D72 write is a stub) | |
| 7.3 (U) | IC-7100, IC-7600, IC-9700, K2, ID-51A Plus, TH-D72A: `printf '\get_modes\n' \| nc -w 1 localhost 4532` through `rigctl -m 2` (our bridge), and `rigctl -m <model> -u` or `\get_modes` for the same radio | The mode list is equal (for example `0x1401dbf` for the IC-7100, `0xc8e` for the K2) | |
| 7.4 (U) | IC-9700 (not in DV / DR): `M PKTUSB 0`; IC-7100: `M WFM 0` | Both answer `RPRT 0` even though the mode list omits them. Put the IC-9700 and IC-7100 back on their previous mode | |
| 7.5 (U) | IC-7100, from `nc`: `H 1`, then `<freq> USB 2400 f` on one line. Use a scratch channel the operator names (write its original contents down first) | Two replies: the `H` reply, then the frequency. **This WRITES a memory channel.** Put it back afterwards by importing the saved export of that channel (or re-entering it on the front panel) | |

## 8. Wave 4: unsolicited updates, scope, Doppler, banked memory, bridge levels and split

Several rows change the radio's VFO, split or SAT state. Each says how to put it back; note the
starting state first. Rows 8.1-8.9 and 8.17 call library API: run them with `Bench170`
(`listen`, `scope`, `doppler`, `mem-read`, `ptt-latency`, `sat-tx`; see Setup).

| # | Do | Pass looks like | Result |
| --- | --- | --- | --- |
| 8.1 (U) | IC-9700, USB then LAN: `setFunction(.civTransceive, enabled: true)`, `startUnsolicitedUpdates()`, then turn the dial and change mode with no commands running | `frequencyChanged` and `modeChanged` events arrive for each change. Restore the CI-V transceive menu setting afterwards | |
| 8.2 (U) | IC-9700 while listening: poll `frequency()` and `isPTTEnabled()` for a minute while turning the dial | No `invalidResponse` or `commandFailed`; every poll returns | |
| 8.3 🔴 | IC-9700 while listening, dummy load, 10 W or less: key and unkey | The unkey lands promptly (no more than about 20 ms of added wait) | |
| 8.4 (U) | IC-9700 over USB: `startSpectrumScope()` for 30 s. Count sweeps per second, check amplitudes per sweep, compare edges with the display in Center and Fixed (and Scroll-F if settable); show the Sub scope; run commands meanwhile | Each sweep has 475 amplitudes; edges match the display; `.sub` sweeps appear with the Sub scope shown; commands still succeed. Record sweeps per second | |
| 8.5 (U) | IC-9700 over LAN: `startSpectrumScope()` for 30 s; then `stopSpectrumScope()`; repeat and end by cancelling the reading task; repeat and end with `disconnect()` | Single-division frames reassemble into sweeps. `stopSpectrumScope()`, cancellation and `disconnect()` each send `27 11 00`; after the stop the port goes quiet | |
| 8.6 (U) | IC-7100: `startUnsolicitedUpdates()` and `startSpectrumScope()`. IC-7600: `startUnsolicitedUpdates()` with transceive off, then on in the radio's menu, and `startSpectrumScope()`. ID-51A Plus: `startUnsolicitedUpdates()` | IC-7100 throws `unsupportedOperation` for both. IC-7600 updates work only with transceive on in its menu; scope is refused. ID-51A Plus: record whether it sends transceive frames at all | |
| 8.7 (U) | IC-9700 with SAT off: `prepareSatelliteOperation()`; then `applyDopplerCorrection` for a known pair at range rate 0; then the tracker at 1 Hz over a simulated pass | SAT shows on the display; Main shows the downlink and Sub the uplink with Main still selected; the tracker moves both within the update policy. Turn SAT off afterwards | |
| 8.8 🔴 | IC-9700 in SAT mode, dummy load, low power: transmit; then retune the uplink while transmitting | It transmits on Sub; the uplink retune neither unkeys nor glitches. Turn SAT off afterwards | |
| 8.9 (U) | IC-7100 `getMemoryChannel(1, bank: .a)`; IC-9700 `getMemoryChannel(1, band: .vhf144)`; capture the raw `1A 00` reply for each | Each returns the stored channel (read only). No writes unless the operator names a scratch channel | |
| 8.10 (U) | Bridge levels: K2 `L AF 0.5` and `l AF`, then `l STRENGTH`; ID-51 `L RF 0.5`; IC-7100 `\dump_state` | K2 `L AF 0.5` answers `RPRT -11` and `l AF` answers `RPRT -1` with nothing on the wire; `l STRENGTH` still reads. ID-51 `L RF 0.5` answers `RPRT -11`. The IC-7100 level lines are `0x1000ff74637fff` / `0x10007000637fff` | |
| 8.11 (U) | Bridge split, each starting from split off. IC-9700 with Main selected: `S 1 VFOA`. Put back: `S 0 VFOA` and reselect Main | `RPRT 0`; SPLIT on; selection unchanged | |
| 8.12 (U) | IC-7100 on VFO A: `S 1 VFOA`, then `s`. Put back: `S 0 VFOA` and `V VFOA` | `RPRT 0`; the radio is on VFO B with SPLIT on; `s` answers `1` / `VFOA` | |
| 8.13 (U) | IC-7600 with Main selected: `S 1 VFOA`. Put back: `S 0 VFOA` and select Main | `RPRT 0`; the radio is on Sub with SPLIT on | |
| 8.14 (U) | IC-7600: `S 1 VFOB`, then `s`. Put back: `S 0 VFOA` and select Main | `s` answers `1` / `Sub` | |
| 8.15 (U) | IC-7100: `V VFOB`, then `s`. Put back: `V VFOA` | `s` answers `0` / `VFOB` | |
| 8.16 (U) | IC-7100, IC-7600 or IC-9700: `S 0 VFOA`, then `i` and `x` (watch the wire); then `S 1 VFOB` and `i`. Put back: `S 0 VFOA` | `i` answers `0`; `x` answers an empty line then `0`; no CAT traffic for either. After `S 1 VFOB`, `i` reads VFO B's frequency | |
| 8.17 (U) | IC-7100 with CI-V transceive on in the menu, no wave-4 API started: poll frequency and mode while turning the dial | Unchanged behaviour: every command succeeds | |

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
