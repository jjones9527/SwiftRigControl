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
  - Watch the bytes on the wire with the bridge's debug output, or compare against
    `rigctl -m <model> -u` for the filter lines.
  - Stop A before running a suite on the same radio; only one program can open the port.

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

## Not on this sheet

The FT-100 / FT-817 family, Ten-Tec (Orion, Orion II, Eagle, Jupiter), IC-92D, IC-9100 / IC-910H and
X6100 changes are for radios we do not own; they stay definition-only and mock-tested. This includes
the wave-3 Kenwood HF and Yaesu newcat memory content, the Jupiter frequency read-back and the
IC-9100 findings.

## After the bench

- Record the results in `Documentation/RADIO_VERIFICATION_STATUS.md`.
- Tick the matching boxes in ROADMAP 5.10.7 and replace "Mock-tested only" in CHANGELOG with what
  the bench showed.
