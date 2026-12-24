# v1.6.0 bench run sheet

Do these in order; each block is short and leaves the radio as it found it.
Before the bench of 2026-12-24 everything in v1.6.0 was mock-, fixture- or harness-tested only;
the results are in "Results, 2026-12-24" below. This sheet is the short list of
changes that reach a **hardware-verified** radio (IC-7100, IC-7600, IC-9700, ID-51A Plus, K2,
TH-D72A) and so need a real check. The reasoning behind each row is in
[PARITY_STATUS_2026-12-22](PARITY_STATUS_2026-12-22.md), "Bench checks before v1.6.0", and in
CHANGELOG `[Unreleased]`. The v1.5.0 checks are in [BENCH_RUN_SHEET_v1.5.0](BENCH_RUN_SHEET_v1.5.0.md);
this sheet re-runs only the ones the new code could break.

Two kinds of step:

- **(U) Unattended.** Receive only: nothing keys the transmitter. These can run over `ssh test-mac`
  with nobody at the radio. A few change a setting (AF level, power, a scratch memory channel); each
  says how it is put back.
- 🔴 **(Operator)** keys the transmitter, or sets power to its minimum. Connect a dummy load, set
  the power to 10 W or less, and be at the radio.
  Steps marked **(tool keys without asking)** transmit as soon as they reach PTT, with no prompt.

Record each step as pass or fail with the date. A failure goes into a GitHub issue with the console
output.

## Results, 2026-12-24

**Release gate met**, with the two stated exceptions: 4.3 and 4.4 (cable pulls) were not run, by the
owner's decision, and 3.3, 6.3 and 7.4 are deferred. Everything below was measured on real radios on
the MacBook Air bench (run over `ssh test-mac`). Sections 2 and 8 on the IC-9700 ran at `593f108`;
everything else ran at `70c1eb1` (`593f108` plus the Icom VFO restore fix `9dd7c8e` and the docs and
validator commit).

### IC-9700 (USB `/dev/cu.usbserial-142220`, 19200; LAN)

| Step | Result |
| --- | --- |
| 1.1 connection, modeControl | Pass. The first modeControl run failed with "Radio rejected mode lsb": the radio was in DV/DR mode on 444.100. Hamlib 4.7.2 `rigctl -m 3081` sent the identical `26 00 00 00 01` and got the same refusal. Passed once the radio was in FM |
| 1.3 commandAfterACancelledCommand | Pass |
| 1.4 IcomReleaseValidator | DATA modes, exclusive port and power-state pass. AGC MEDIUM and SLOW were refused in FM; the validator now runs AGC in USB, then pass |
| 2.1 `L AF 0.5` | Reads `0.501961` |
| 2.2 restore | Reads ORIG `0.188235` |
| 2.3 `L RFPOWER 50` | `RPRT -1`; power unchanged (1) |
| 2.4 `L RFPOWER 0.5` | Reads `0.501961`; restored |
| 2.5 powerControl | Pass (5, 10, 25 and 50% read back exactly) |
| 3.2 memoryWriteReadClear | Pass with the restore fix (446.000 FM read back). Failed before it, with Sub left selected: read back 445800000 |
| 4.1 LAN loop | 8 of 8 pass, each ready in under 1 s, each ending `✓ Disconnected` |
| 4.2 LAN loop x20 | 20 of 20 pass |
| 4.3, 4.4 cable pulls | **Not run** (owner's decision) |
| 7.2 PTT | Keyed and unkeyed through the bridge (`L RFPOWER 0.05`, `T 1` then `t` 1, `T 0` then `t` 0, power restored), seen by the operator. The suite test's `y/N` prompt cannot be answered through `swift test` over ssh (see Setup) |
| 8 gain levels | MICGAIN, COMP, VOXGAIN and MONITOR_GAIN each read `0.501961` after `0.5`; `L MONITOR_GAIN 1.5` gives `RPRT -1`; all restored. Setting `0.25` read `0.25098` on mic, VOX and monitor and `0.227451` on COMP (the radio stores COMP in coarse steps) |
| 9 Sub band | Bug confirmed at `593f108` and fixed (see section 9) |
| 10.2 DATA mode | Pass on 144.200: `m` gave PKTUSB 3000, then USB |
| 10.3 AGC | Reads 2, 5, 3 |

Radio rule found: the IC-9700 refuses a Main tune to the band Sub is on ("Radio rejected frequency
144174000 Hz" with Sub on 145.030). The bands were swapped with `07 B0` for those steps.

### IC-7100 (`/dev/cu.usbserial-14610`, 19200), all at `70c1eb1`

| Step | Result |
| --- | --- |
| 1.1, 1.3 | Pass |
| 1.4 IcomReleaseValidator | 16 of 16 |
| 2.1, 2.2 | `L AF 0.5` reads `0.501961`; restored (ORIG `0.003922`) |
| 2.3 | `RPRT -1`; power unchanged (`0.74902`) |
| 2.4, 2.5 | `0.501961`, then restored; powerControl pass |
| 3.2 memoryWriteReadClear | Pass (14074000 USB) |
| 7.1 PTT unkey | unkeyFromACancelledTask pass; unkeyBehindQueuedPolls pass (unkey 0.083 s with 20 reads queued) |
| 8 gain levels | Pass, same values as the IC-9700 (COMP at 0.25 reads `0.227451`) |
| 10.1 DATA mode | Pass (PKTUSB 3000, then USB 2400) |
| 10.3 AGC | Reads 2, 5, 3 |
| 6.3 | Not run (optional) |

### IC-7600 (`/dev/cu.usbserial-141320`, 19200), all at `70c1eb1`

| Step | Result |
| --- | --- |
| 1.1 | Pass |
| 1.2 frequencyUnderPolling | Pass: 60 tunes in 16.5 s with 40 poll rounds alongside, no failures |
| 1.3 | Pass |
| 1.4 IcomReleaseValidator | 15 of 15 |
| 2.1 to 2.4 | Pass (AF ORIG `0.47451`; `L RFPOWER 50` gives `RPRT -1`) |
| 2.5 powerControl | Pass |
| 3.1 memoryWriteReadClear | Pass |
| 3.3 front-panel channel read | Not benched (no tool) |
| 6.1 `L RFPOWER 0` | `RPRT 0`; reads `0.000000`; restored to `1.000000` |
| 6.2 key at minimum power | Keyed 1 s at minimum power, unkeyed, pass |
| 7.1 PTT unkey | Both pass (unkey 0.081 s with 20 reads queued) |
| 7.2 pttControl | Pass |
| 8 gain levels | Pass |
| 9 Sub band | With the fix, `07 D2` answers `00` (Main) after `\get_vfo_info Sub` |
| 10.3 AGC | Reads 2, 5, 3 |

### Elecraft K2 (`/dev/cu.usbserial-14240`, Prolific adapter, 4800)

The adapter only works at **one stop bit**: 6 of 6 clean runs at 8-N-1, dropped or garbled replies in
6 of 6 at 8-N-2. Everything ran with `--stop-bits 1`, `K2_STOP_BITS=1` and `-C stop_bits=1`. Step
10.4 is therefore recorded as the adapter's limit, not a library failure.

| Step | Result |
| --- | --- |
| 5.1 AI restore | Pass: (a) `AI0`, (b) `AI2`, (d) after the bridge disconnected `AI2`, (e) back to `AI0` |
| 5.2 | connection and frequencyControl pass |
| 5.3 | `f` 7100000 and `m` USB 2400 pass. `get_dcd` gives `RPRT -5` (timeout): the real K2 does not answer `BY;` at all (also sent directly), and Hamlib 4.7.2 `rigctl -m 2021 … get_dcd` also prints "Communication timed out". Parity; the sheet's expectation of `0` or `1` was wrong |
| 5.4 `L RFPOWER` | Pass: `0.04` and `50` give `RPRT -1`, unchanged `0.266667`; `0.5` reads `0.466667`; restored |
| 10.4 8-N-2 | Not possible through this adapter (see above) |

### ID-51A Plus (`/dev/cu.usbserial-AI03LPZZ`, 9600)

| Step | Result |
| --- | --- |
| 7.3 ID51Validator | 4 of 4: frequency, mode (FM and D-STAR), S-meter S0, PTT ("keyed true, unkeyed true", seen by the operator). The tool printed FAIL for PTT only because its "did it transmit?" prompt had no stdin over ssh |
| 7.5 `dump_state`, `dump_caps` | Pass: `144000000 148000000 0x1ff 1000 5000 0x3 0x3`, `430000000 450000000 0x1ff 1000 5000 0x3 0x3`, `Max power: 5 W` |

### Not run

- **TH-D72A, 7.4** (optional, deferred). Its last bench is 2026-12-10.
- **TM-D710GP**: not benched. It was connected through the control-head COM jack and answered only
  `ID`, `FV` and `TY`; nothing is claimed for it.
- **3.3** (no tool), **6.3** (optional), **4.3 and 4.4** (owner's decision).

## Setup (once)

On the Mac with the radios (or over `ssh test-mac`), clone and build once. Run the bench from
`main`, or from the release-candidate commit if one is named.

```bash
git clone https://github.com/jjones9527/SwiftRigControl.git ~/Developer/SwiftRigControl
cd ~/Developer/SwiftRigControl
brew install hamlib               # Hamlib's rigctl, used as terminal B's client
swift build && (cd Tools/SwiftRigControlTools && swift build)
ioreg -r -c IOSerialBSDClient | grep -E 'IOCalloutDevice|IOTTYBaseName'   # find each radio's port
ls /dev/cu.usbserial*
export IC7100_SERIAL_PORT=/dev/cu.usbserial-XXXX   # and IC7600_, IC9700_, K2_, THD72_, ID51_SERIAL_PORT
```

Each new terminal (and each `ssh` session) needs the `export` lines again.

- **Hardware suites.** `swift test --filter <Suite>/<test>`. The suites run their tests one at a
  time, and PTT tests ask `y/N` first. Add `2>&1 | grep -E '✓|✗|Test run|passed|failed'` over ssh to
  keep the output short, but never on a PTT test: the grep hides the prompt. A PTT test that prints
  `Skipping PTT test` (answer not `y`) still reports passed, so it doesn't count.
- **PTT prompt over ssh.** The PTT tests' `y/N` prompt gets no stdin under `swift test` when run over
  ssh, so it reports `Skipping PTT test`. Answer it by running the test bundle directly (after a
  `swift build --build-tests`; `<toolchain>` is the toolchain's directory):

  ```bash
  T=$PWD/.build/out/Products/Debug/RigControlTests.xctest/Contents/MacOS/RigControlTests
  P=$(xcrun --show-sdk-platform-path)/Developer
  export DYLD_FRAMEWORK_PATH=$P/Library/Frameworks:$PWD/.build/out/Products/Debug
  export DYLD_LIBRARY_PATH=$P/usr/lib:$PWD/.build/out/Products/Debug
  echo y | <toolchain>/usr/libexec/swift/pm/swiftpm-testing-helper --test-bundle-path "$T" \
    --filter IC7600HardwareTests/pttControl "$T" --testing-library swift-testing
  ```
  From the next release, `RIGCONTROL_PTT_CONFIRM=<radio>` (for example `IC-7600`) replaces this
  workaround, and `RIGCONTROL_PTT_OBSERVED=<radio>` answers the "did it transmit" questions. The
  recipe above stays: it is what the 2026-12-24 run used.
- **rigctld steps.** These use two terminals (over ssh, run A in the background with `&` and stop it
  with `kill -INT %1`, never `kill -9`, so the radio is closed properly):
  - **Terminal A** runs the bridge: `cd Tools/SwiftRigControlTools && swift run RigctldEmulator -r <MODEL> -s <PORT> -b <CI-V baud>`.
    `<MODEL>` is `IC-7100`, `IC-7600`, `IC-9700`, `ID-51` or `K2` (case-insensitive); any other name
    now stops with an error instead of running as an IC-7600.
  - **Terminal B** runs Hamlib's client: `rigctl -m 2 -r localhost:4532 <command> [<command> …]`.
    Several commands on one line run in order in one connection, one answer per line (`m` prints
    the mode, then the passband).
  - On the `rigctl` command line, long commands have **no backslash**: `get_dcd`,
    `get_vfo_info Sub`, `dump_state` (`'\get_dcd'` prints `Command '\get_dcd' not found!`).
  - `rigctl` never prints `RPRT`. A refused set prints `Invalid parameter` after a page of Hamlib
    debug text; a set that worked prints nothing. To see the bridge's own reply, send the line
    with `nc`: `printf 'L RFPOWER 50\n' | nc -w 1 localhost 4532` prints `RPRT -1`.
  - `rigctl -m 2` does not pass every command through: it splits `get_vfo_info` into its own
    `V`/`f`/`m` calls and answers `dump_caps` from its own NET rigctl caps. Where the bridge's own
    answer matters (7.5 and section 9), the step uses `nc`.
  - A read right after a write in the same `rigctl` line may come from the controller's 0.5 s cache
    (`M PKTUSB 0 m` sends no read). Steps that check the radio read in a separate `rigctl` call.
  - Stop the bridge with Ctrl-C before running a suite on the same radio, since only one program
    can open the port.
- **Rounding.** A 0..1 level goes out as the nearest 0..255 code, so `0.5` is code 128 and reads back
  `0.501961`. Before v1.6.0 it was code 127 and read `0.498039`.

## 1. Receive-path regression on the Icom radios (U)

The single-`FE`-preamble change (Hamlib `1d925e133`) touches the receive loop of every serial Icom,
the ID-51A Plus included (its check is 7.3). Well-formed frames should take the same path as before,
so this is a smoke test that nothing else moved.

| # | Command | Pass looks like |
| --- | --- | --- |
| 1.1 (U) | `swift test --filter IC7100HardwareTests/connection`, then `…/modeControl`; the same with `IC7600HardwareTests` and `IC9700HardwareTests` | All pass; no `invalidResponse`, no timeout |
| 1.2 (U) | `swift test --filter IC7600HardwareTests/frequencyUnderPolling` | 60 tunes with polling, no tune error, every readback matches (as v1.5.0 step 2.6) |
| 1.3 (U) | `swift test --filter IC7100HardwareTests/commandAfterACancelledCommand`, and the same on `IC7600HardwareTests` and `IC9700HardwareTests` (145 MHz) | 15 reads and 15 tunes after a cancelled command; none fails |
| 1.4 (U) | `cd Tools/SwiftRigControlTools && swift run IcomReleaseValidator ic7100 $IC7100_SERIAL_PORT --no-prompt`, then `ic7600 $IC7600_SERIAL_PORT` and `ic9700 $IC9700_SERIAL_PORT` | Every non-skipped group passes (DATA modes, AGC, exclusive port, power-state probe). `--no-prompt` skips PTT |

## 2. Levels and power: the nearest-code change (U)

Covers `L AF 0.5`, the rounding fix and the new refusal of out-of-range levels. Run on the IC-7100,
IC-7600 and IC-9700 in turn, with A connected to the radio:

```bash
cd Tools/SwiftRigControlTools && swift run RigctldEmulator -r IC-7100 -s $IC7100_SERIAL_PORT -b 19200   # then IC-7600, IC-9700 (-b = the radio's CI-V baud)
```

| # | Command | Pass looks like |
| --- | --- | --- |
| 2.1 (U) | B: `rigctl -m 2 -r localhost:4532 l AF` and note it as ORIG, then `L AF 0.5 l AF` | `l AF` prints `0.501961` (code 128; was `0.498039`). The AF knob reading on the radio moves to about 50% |
| 2.2 (U) | B: `rigctl -m 2 -r localhost:4532 L AF <ORIG> l AF` | Prints ORIG again: a value read back and sent again sets the same code |
| 2.3 (U) | B: `rigctl -m 2 -r localhost:4532 l RFPOWER` and note it as PORIG, then `L RFPOWER 50` and `l RFPOWER` | `L RFPOWER 50` prints `Invalid parameter` (the bridge answered `RPRT -1`); the radio is not touched (the next `l RFPOWER` still prints PORIG). Before v1.6.0 this asked for full power |
| 2.4 (U) | B: `rigctl -m 2 -r localhost:4532 L RFPOWER 0.5 l RFPOWER`, then `L RFPOWER <PORIG>` | `l RFPOWER` prints `0.501961`; the front-panel power shows about 50% (50 W on a 100 W radio). Put PORIG back |
| 2.5 (U) | Stop A. `swift test --filter IC7600HardwareTests/powerControl`; then the same with `IC7100HardwareTests` and `IC9700HardwareTests` | Passes. Every step reads back exactly what it set (`✓ Power set to 50%`): the test now fails on a 49. The values are percent of rated output (of the selected band's maximum on the IC-9700). The test puts the original power back |

Each run of 2.1-2.4 on a radio costs a few seconds. A failure of 2.3 (anything but `Invalid parameter`,
or the power changing) blocks the release: it is the safety fix of this digest.

2.1-2.4 were run on 2026-12-24 against simulated IC-7100, IC-7600 and IC-9700 radios on a pty (Hamlib
4.7.2 `rigctl`): `L AF 0.5` sent `14 01 01 28` and read `0.501961`, `L RFPOWER 50` sent nothing,
`L RFPOWER 0.5` sent `14 0A 01 28`. Then run on the real radios the same day (see Results).

## 3. Icom memory channels (`1A 00`) (U)

Writes a scratch channel and clears it afterwards. Pick an empty channel; 99 is the default and is
overridden with `MEMORY_TEST_CHANNEL`. Stop A first.

| # | Command | Pass looks like |
| --- | --- | --- |
| 3.1 (U) | `swift test --filter IC7600HardwareTests/memoryWriteReadClear` | Reads back 14 074 000 Hz USB; the channel is cleared at the end. The IC-7600 is the only bench radio with a real `1A 00` layout (`IcomMemoryContentLayout.ic7600`; the other layout is the IC-7300MK2's) |
| 3.2 (U) | `swift test --filter IC7100HardwareTests/memoryWriteReadClear`, and `IC9700HardwareTests/memoryWriteReadClear` | Same result. These use the emulated path (`08`, `08`, `03`/`04`, `07`) on the selected bank or band, which is unchanged; the radio is left in VFO mode on the channel |
| 3.3 | Program a channel on the IC-7600 front panel (frequency, mode, tone, name), then read it back through the library. **There is no command-line tool for this**: `MemoryHardwareChecks` reads only what it wrote, and the bridge's `h` is refused on Icom (their Hamlib memory rows declare no fields) | Frequency, mode, filter, tone and name decode; a blank channel throws `commandFailed`. Without a tool, record this as **not benched** and defer it (see the release gate) |

## 4. IC-9700 over LAN (the unkey-after-reconnect and late-answer window)

Needs the radio's network user and password set in its menu. The loop below works in zsh and bash.
It starts the bridge, waits until it listens (up to 20 s), reads `f m`, stops it with SIGINT (the
bridge then closes the LAN session properly) and starts the next one at once. It was run on
2026-12-24 against the repo's fake IC-9700 network server (`IcomLANFakeServer`, started as
`Scripts/hamlib-icom-lan-diff.py` starts it): 8 passes in zsh and in bash, each connecting, reading
`f`, and printing `✓ Disconnected` (that fake radio does not answer the mode read, so its passes end
`Protocol error`); with a wrong password a pass prints `authenticationFailed` and the loop goes on. Then run against the
real radio the same day: 8 of 8 and 20 of 20 passes (see Results). If you interrupt the loop, stop the bridge it left with
`pkill -INT RigctldEmulator`.

```bash
export ICOM_LAN_USER=…  ICOM_LAN_PASSWORD=…  IC9700_LAN=<radio-ip>
cd Tools/SwiftRigControlTools && swift build
for i in $(seq 1 8); do
  .build/debug/RigctldEmulator -r IC-9700 -l "$IC9700_LAN" > /tmp/lan-$i.log 2>&1 &
  pid=$!; t=0
  while ! nc -z localhost 4532 2>/dev/null && kill -0 $pid 2>/dev/null && [ $t -lt 100 ]; do sleep 0.2; t=$((t+1)); done
  echo "pass $i ready after $((t/5)) s: $(rigctl -m 2 -r localhost:4532 f m 2>&1 | tail -n 3 | tr '\n' ' ')"
  kill -INT $pid; wait $pid; tail -n 1 /tmp/lan-$i.log
done
```

| # | Command | Pass looks like |
| --- | --- | --- |
| 4.1 (U) | Run the loop above | Each pass prints the front-panel frequency, mode and passband, ready after a few seconds, then `✓ Disconnected`. No pass waits 20 s, prints an error or a login failure. Each new session starts while the radio may still be sending to the one just closed: this is the `5e30a4cdb` fix (the receive tracker drops packets addressed to another client) |
| 4.2 (U) | The same loop with `$(seq 1 20)` | Same result, or a clean connect failure followed by success on the next pass; never a wrong reply. (The earlier `sleep 1` variant is dropped: a SIGINT that lands before the bridge listens kills it before its signal handler exists, with no LAN teardown, and the radio then refuses logins for tens of seconds) |
| 4.3 | A: `.build/debug/RigctldEmulator -r IC-9700 -l "$IC9700_LAN" --auto-reconnect`. B: `rigctl -m 2 -r localhost:4532 f m`. Pull the radio's network cable for 90 s, plug it back, and wait for A to print the reconnect (2-4 minutes after the pull, as in v1.5.0 step 3.6). Then, at once, B: `rigctl -m 2 -r localhost:4532 f m f m f m` | After the reconnect, every `f` prints a frequency and every `m` a mode. A reply that is an `FB`-style failure, or a value one command behind, means a late ACK/NAK was taken as the next reply (the v1.6.0 fix). Repeat the pull two or three times |
| 4.4 🔴 | As 4.3, but key first: `rigctl -m 2 -r localhost:4532 T 1`, then pull the cable (as v1.5.0 step 3.8). Keep the radio on a dummy load at 10 W or less. Unkey it by hand after about 15 s unless you are deliberately waiting for the reconnect | After the reconnect the library unkeys the radio (`T 0` not needed), and the next `f m f m` right after the reconnect read correctly: the unkey's own ACK must not be read as the answer to `f`. **Be ready to unkey by hand** |

## 5. Elecraft K2: AI restore, and the RFPOWER refusal

The K2 runs at 4800 baud, 8-N-2. If its USB-serial adapter garbles replies, add `K2_STOP_BITS=1` to the
suite runs and `-C stop_bits=1` to the bridge, as in v1.5.0 (and `--stop-bits 1` to
`Scripts/cat-command.py`). The bench K2's Prolific adapter works only at one stop bit, so every K2 step
on 2026-12-24 used it.

| # | Command | Pass looks like |
| --- | --- | --- |
| 5.1 (U) | From the repo root, bridge stopped. (a) `python3 Scripts/cat-command.py "$K2_SERIAL_PORT" 'AI;'` and note it as AIORIG. (b) `python3 Scripts/cat-command.py "$K2_SERIAL_PORT" 'AI2;' 'AI;'`. (c) A: `swift run RigctldEmulator -r K2 -s $K2_SERIAL_PORT -b 4800`; do 5.3 and 5.4; Ctrl-C A and wait for `✓ Disconnected`. (d) `python3 Scripts/cat-command.py "$K2_SERIAL_PORT" 'AI;'`. (e) Put AIORIG back, e.g. `… 'AI0;'`. With a `K2_STOP_BITS=1` adapter add `--stop-bits 1` | (b) prints `sent AI2;` then `AI2;`. (d) prints `AI2;`: connect read `AI;` before sending `AI0;`, and disconnect wrote `AI2;` back. Through v1.5.0 it left the K2 in `AI0`. `(skipped IF…;)` lines are the K2's auto-info and are fine; `no reply within 2 s` means the port settings are wrong |
| 5.2 (U) | `swift test --filter K2HardwareTests/connection`, and `…/frequencyControl` | Pass: the connect-time `AI;` read does not upset the K2's replies |
| 5.3 (U) | A running on the K2. B: `rigctl -m 2 -r localhost:4532 f m get_dcd` | The front-panel frequency and the mode with its passband. `get_dcd` prints `Communication timed out` (`RPRT -5`): the real K2 does not answer `BY;`, and Hamlib's `rigctl -m 2021 … get_dcd` does the same, so this is parity (the sheet's earlier `0` or `1` was wrong) |
| 5.4 (U) | B: `rigctl -m 2 -r localhost:4532 l RFPOWER` and note it as KORIG, then `L RFPOWER 0.04`, `L RFPOWER 50`, `L RFPOWER 0.5 l RFPOWER`, and `L RFPOWER <KORIG>` | `L RFPOWER 0.04` and `L RFPOWER 50` print `Invalid parameter` and change nothing (below the 0.05 minimum, above 1.0; `kenwood.c:4020`, `level_gran_elecraft.h:28`). `0.5` sends `PC007;` (whole watts of the catalog's 15 W) and `l RFPOWER` prints `0.466667`. Put KORIG back |

5.1, 5.3 and 5.4 were run on 2026-12-24 against a simulated K2 on a pty that starts in `AI0`, sends
`IF…;` frames while in AI2, and answers the bridge's commands: (b) printed `AI2;`, the bridge read
`AI2`, sent `AI0;`, and on Ctrl-C wrote `AI2;`, and (d) printed `AI2;`. `cat-command.py` opens the
port once at 4800 8-N-2, as the library does (exclusive, DTR and RTS de-asserted, input flushed),
so the `stty` settings that macOS drops between opens don't matter, and a read gives up after 2 s.
Then run against the real K2 the same day with one stop bit (see Results): 5.1, 5.2 and 5.4 pass.

## 6. Power at its minimum (operator, dummy load)

| # | Command | Pass looks like |
| --- | --- | --- |
| 6.1 🔴 | **Dummy load connected.** A on the IC-7600: `swift run RigctldEmulator -r IC-7600 -s $IC7600_SERIAL_PORT -b 19200`. B: `rigctl -m 2 -r localhost:4532 l RFPOWER` (note as PORIG), `L RFPOWER 0`, `l RFPOWER` | `L RFPOWER 0` prints nothing (the bridge answered `RPRT 0`), and the radio gets `14 0A 00 00` (it was raised to 0.05 before). The front panel shows the radio's own minimum power. `l RFPOWER` reports what the radio says, not a floored `0.050000` |
| 6.2 🔴 | Still on the dummy load: B: `rigctl -m 2 -r localhost:4532 T 1; sleep 1; rigctl -m 2 -r localhost:4532 T 0`. Then `L RFPOWER <PORIG>` | Keys at minimum power and unkeys within 2 s. Watch the radio. Put the power back |
| 6.3 🔴 | The same on the IC-7100 and IC-9700 (optional: the code path is shared, and 6.1 is the new part) | As 6.1 |

## 7. PTT regression (operator, dummy load)

The v1.5.0 PTT fixes must still hold with the new receive path. 7.1 and 7.2 are the v1.5.0 steps 1.1,
1.2, 2.1 and 3.2 again; 7.3 and 7.4 re-run the two handhelds' validators.

| # | Command | Pass looks like |
| --- | --- | --- |
| 7.1 🔴 | `swift test --filter IC7100HardwareTests/unkeyFromACancelledTask` and `…/unkeyBehindQueuedPolls`; the same on `IC7600HardwareTests` | Each prompts (answer `y`), keys, and unkeys within 2 s; tests pass |
| 7.2 🔴 | `swift test --filter IC7600HardwareTests/pttControl`, and `IC9700HardwareTests/pttControl` | Prompt (answer `y`), short key, unkeyed |
| 7.3 🔴 **(tool keys without asking)** | **ID-51A Plus, required.** Radio on low power, dummy load. `cd Tools/SwiftRigControlTools && swift run ID51Validator` (reads `ID51_SERIAL_PORT`; 9600 baud, address 86h). Why: the ID-51 uses the same Icom receive loop, so the single-`FE` restore (`IcomCIVProtocol+SinglePreamble.swift`) sees every reply it sends, and the 2026-12-24 controller changes (cache invalidation on each frequency, mode and VFO write, the poller baseline, transceive frames no longer cached as VFO A) run on its `RigController` | 4 of 4 pass: frequency, mode (FM and DV), S-meter, PTT. Test 4 keys for 3 s with no prompt, then asks whether you saw TX: answer `y` only if you did |
| 7.4 🔴 **(tool keys without asking)** | **TH-D72A, optional.** Dummy load. `cd Tools/SwiftRigControlTools && swift run THD72Validator` (reads `THD72_SERIAL_PORT`; PC PORT on, Menu 350). `THD72Protocol` is unchanged since v1.5.0. What reaches it is the shared `RigController` code: every `setFrequency`, `setMode` and `selectVFO` now clears the whole frequency and mode cache. The validator reads with `cached: false`, so its bytes on the wire are the same as on 2026-12-10; this checks only that the controller code runs cleanly | 6 of 6 pass. The TH-D72 cannot report PTT, so watch the radio key and unkey |
| 7.5 (U) | Optional, receive only: the 5 W `maxPower` change, which only the bridge reports. A: `swift run RigctldEmulator -r ID-51 -s $ID51_SERIAL_PORT -b 9600`. B: the three commands below | Exactly two lines, `144000000 148000000 0x1ff 1000 5000 0x3 0x3` and `430000000 450000000 0x1ff 1000 5000 0x3 0x3` (1 W low, 5 W high in mW; was `1000 100000`). Then `Max power: 5 W`. Then the radio's frequency, mode and passband |

```bash
printf '\\dump_state\n' | nc -w 1 localhost 4532 | grep ' 1000 '
printf '\\dump_caps\n' | nc -w 1 localhost 4532 | grep 'Max power'
rigctl -m 2 -r localhost:4532 f m
```

`-r ID-51` is new in the emulator: before 2026-12-24 it ran any unknown name as an IC-7600. The bridge
is read with `nc` because `rigctl -m 2 … dump_caps` prints the client's own caps. Run on 2026-12-24
against a simulated ID-51 (address 86h, no echo), and the same day against the ID-51A Plus (see Results).

## 8. Mic gain, compressor, monitor and VOX gain: the nearest-code change (U)

Receive-safe: leave VOX off and do not key. These four levels now round like `AF` and `RFPOWER`
(50% is code 128, was 127), which changes the bytes sent to all three Icoms. Run on the IC-7100,
IC-7600 and IC-9700 in turn, with A connected to the radio as in section 2.

| # | Command | Pass looks like |
| --- | --- | --- |
| 8.1 (U) | B: `rigctl -m 2 -r localhost:4532 l MICGAIN l COMP l VOXGAIN l MONITOR_GAIN` and note the four values as ORIG | Four numbers between 0 and 1 |
| 8.2 (U) | B: `rigctl -m 2 -r localhost:4532 L MICGAIN 0.5 l MICGAIN`, then the same for `COMP`, `VOXGAIN` and `MONITOR_GAIN` | Each read prints `0.501961` (code 128; v1.5.0 sent code 127, `01 27`). The radio's own menu (MIC Gain, COMP, VOX Gain, Monitor) shows about 50%; the IC-7600's COMP may be on a 0-10 scale, so expect the midpoint |
| 8.3 (U) | B: `rigctl -m 2 -r localhost:4532 L MONITOR_GAIN 1.5`, then `l MONITOR_GAIN` | `Invalid parameter`, nothing sent, and `l MONITOR_GAIN` still prints `0.501961` |
| 8.4 (U) | B: `rigctl -m 2 -r localhost:4532 L MICGAIN <ORIG> L COMP <ORIG> L VOXGAIN <ORIG> L MONITOR_GAIN <ORIG>`, then 8.1 again | Each `l` prints its ORIG again |

8.1-8.3 were run on 2026-12-24 against the simulated IC-7100 and IC-9700: each set sent `14 0B`,
`14 0E`, `14 16` or `14 15` with `01 28` and read `0.501961`; `L MONITOR_GAIN 1.5` sent nothing.
The real IC-7100, IC-7600 and IC-9700 gave the same values the same day (see Results).

## 9. IC-9700: does reading the Sub band leave the radio on Sub? (U)

**A diagnosis, not a pass/fail step.** Code reading on 2026-12-24 found that the library selects a
band to read it and does not select the previous one again. The poller reads Main then Sub, so each
tick may end with the radio on Sub. If it does, commands that name no VFO (S-meter, AF/RF gain,
squelch, AGC) read the Sub band. Record exactly what happens; the result decides whether the
restore fix goes into v1.6.0.

**Result, 2026-12-24, real IC-9700 (Main 445.800 FM, Sub 145.030 FM, Main selected).** At `593f108`
the bug was there: after `\get_vfo_info Sub`, `07 D2` answered `01` (Sub), `l AF` read `0.686275`
(the Sub knob; Main was `0.188235`) and `l STRENGTH` read Sub. `f` still read 445800000, so `25 00`
follows the Main band, not the selection. With Sub left selected, `IC9700HardwareTests/memoryWriteReadClear`
read back 445800000 for a 446000000 write. With the restore fix (`9dd7c8e`) the same line gives
`07 D2` = `00`, `l AF` = the Main value and the memory test passes. The section stays as the re-check.

Keep Sub off the 2 m band for sections 1 and 10 on this radio (or swap the bands with `07 B0`): the
IC-9700 refuses a Main tune to the band Sub is on, and those steps tune Main to 144-145 MHz.

Receive only. Before starting, set the radio by hand: VFO mode, not satellite mode; Main = UHF
(for example 444.100 FM), Sub = VHF (for example 145.030 FM); Main band selected (operating focus
on the upper readout). Turn the MAIN AF knob to about 25% and the SUB AF knob to about 75%, so
`l AF` shows which band it reads.

Terminal A: `cd Tools/SwiftRigControlTools && swift run RigctldEmulator -r IC-9700 -s $IC9700_SERIAL_PORT -b 19200 --allow-raw`

| # | Do (terminal B) | No bug | Bug |
| --- | --- | --- | --- |
| 9.1 (U) | `rigctl -m 2 -r localhost:4532 l AF f` | AF ≈ 0.25, `f` = 444100000, focus on Main (baseline) | |
| 9.2 (U) | The `nc` line below, in one go. Watch the focus | Five lines: 145030000, FM, a passband, 0, 0. Then `\0xFE\0xFE\0xE0\0xA2\0x07\0xD2\0x00\0xFD 8` (Main selected), AF ≈ 0.25, an S-meter value, and 444100000. Focus ends on Main | `…\0x07\0xD2\0x01\0xFD 8` (Sub selected), AF ≈ 0.75, and the focus moves to the Sub (VHF) readout and stays. Note the last line too: 444100000 means `f` (`25 00`) still follows the Main band; 145030000 means it follows the selection as well, which is worse |
| 9.3 (U) | Restore: touch the Main readout, or run the second line below | Focus back on Main | |

```bash
printf '\\get_vfo_info Sub\nw xFE xFE xA2 xE0 x07 xD2 xFD\nl AF\nl STRENGTH\nf\n' | nc -w 2 localhost 4532   # 9.2
printf '\\get_vfo_info Main\n' | nc -w 1 localhost 4532                                                       # 9.3
```

Why `nc` and one connection. On the `rigctl` command line, `'\get_vfo_info Sub'` is `Command not
found`, and `get_vfo_info Sub` never reaches the bridge as one command: Hamlib's client splits it
into its own VFO select, `f`, `m` and restore (`rig.c` `rig_get_vfo_info`), so the library's Sub read
(`07 D1`, `03`, `07 D1`, `04`, `1A 06`, `0F`) never runs. Measured with `rigctl` 4.7.2 against a
simulated IC-9700: the bridge got VFO A/B selects (`07 01`, `07 00`), not `07 D1`. On the IC-7600 each
new `rigctl -m 2` connection also reads `f`, which the bridge sends as `07 D0` + `03`, so a second
`rigctl` call would itself put the radio back on Main.

`w xFE xFE xA2 xE0 x07 xD2 xFD` reads the band selection (`07 D2`; `icom.c` `icom_get_vfo`). The
bridge drops the radio's echo and prints only the reply frame and its length. It answers the same
through `rigctl -m 2 … w "xFE xFE xA2 xE0 x07 xD2 xFD"` (Hamlib 4.7.2 and 5.0 clients) on the
IC-9700, whose `rigctl` connection sends no band select.

The whole of 9.1-9.3 was run on 2026-12-24 against a simulated IC-9700 on a pty that keeps the
selected band and a per-band AF. There the library left Sub selected: the `07 D2` reply was `01`,
`l AF` read the Sub value and `f` the Sub frequency, because the simulator answers `25 00` with the
selected band. What the real radio does with `25 00` and with the focus is what this section
measures.

Optional, the same on the IC-7600: `-r IC-7600 -s $IC7600_SERIAL_PORT`, Main = 14.074 USB, Sub = 7.074
LSB, the same AF knob split, and `xA2` → `x7A` in the `nc` line. There `f` itself selects Main
(`07 D0` + `03`) before reading, so the last line of 9.2 always prints the Main frequency and puts the
focus back; the `07 D2` reply, AF and S-meter before it are what show the bug. Simulated the same
way on 2026-12-24: `07 D2` read `01` and AF the Sub value.

For reference, with A stopped, Hamlib restores only when it knows Main was current:
`rigctl -m 3081 -r $IC9700_SERIAL_PORT -s 19200 V Main get_vfo_info Sub l AF` sends `07 D0`, then
`07 D1` … `07 D0`, and `l AF` reads Main (≈ 0.25). Without `V Main` first, Hamlib 4.7.2 and
`814b01163` send `07 D1` and no `07 D0`, and leave Sub selected too (both measured against the
simulator). So a restore fix that matches Hamlib restores the band the library last selected.

The VFO-cache fix of 2026-12-24 (a write or a VFO selection through one VFO name no longer leaves
another name's cached value in place) has no separate step: section 1's suites exercise it.

## 10. Older checks with no recorded result (U)

Three hardware checks have been open in the ROADMAP since v1.2.x, and the v1.5.0 bench did not
cover them. They are not part of the v1.6.0 changes; run them while the radios are connected.

| # | Command | Pass looks like |
| --- | --- | --- |
| 10.1 (U) | **DATA mode on the IC-7100.** A on the IC-7100. B: `rigctl -m 2 -r localhost:4532 F 14074000 M USB 0 M PKTUSB 0`, then `sleep 1; rigctl -m 2 -r localhost:4532 m`; then `… M USB 0`, `sleep 1`, `… m` | The radio shows USB-D and `m` prints `PKTUSB` and a passband; then USB, and `m` prints `USB`. (`m` on the same line as `M` answers from the 0.5 s cache, so it is a separate call) |
| 10.2 (U) | **DATA mode on the IC-9700.** A on the IC-9700, with the radio in a voice mode first (in v1.5.0 the radio refused PKTUSB from DV). B: as 10.1 with `F 144200000` | As 10.1 |
| 10.3 (U) | **AGC on the IC-7100, IC-7600 and IC-9700**, radio in USB. B: `rigctl -m 2 -r localhost:4532 l AGC` and note it as ORIG; then `rigctl -m 2 -r localhost:4532 L AGC 2 l AGC L AGC 5 l AGC L AGC 3 l AGC`; then `L AGC <ORIG>` | Prints `2`, `5`, `3` (Hamlib's FAST, MEDIUM, SLOW), and the radio's AGC indicator shows FAST, MID, SLOW in turn |

| 10.4 (U) | **K2 at its real 8-N-2.** Run 5.2 and 5.3 with no `K2_STOP_BITS=1` and no `-C stop_bits=1` | They pass as they do with one stop bit. If they only pass with one stop bit, record that as the adapter's limit (Hamlib's `rigctl -m 2021` behaved the same way in v1.5.0); it is not a library failure |

10.1-10.3 were run on 2026-12-24 against the simulated radios. `M PKTUSB 0` sent `06 01` + `1A 06 01 01`
on the IC-7100 and `26 00 01 01 01` on the IC-9700, and a later `m` read them back as `PKTUSB`. `L AGC`
2, 5 and 3 sent `16 12 01`, `02` and `03` on all three, as Hamlib's `agc_levels` for each (`ic7100.c:199-204`,
`ic7600.c:161-166`, `ic9700.c:166-172` at `ba5c3640c`).
The real IC-7100 (10.1, 10.3), IC-9700 (10.2, 10.3) and IC-7600 (10.3) passed the same day (see Results).
Step 10.4 on the bench K2: its adapter works at one stop bit only, which is the adapter's limit.

## Not on the bench

K3, K3S, K4 (`IC` squelch, `RA` in dB, `NB$`, `PCnnnr`), the QMX and QCX/QDX, the FTX-1, the IC-7300MK2
memory layout, the IC-R75 `PBT_IN`/`PBT_OUT` in Hz, and Yaesu newcat `RFPOWER` are all on radios nobody
here owns. They stay "definition-only, mock-tested" in the verification table.

## After the bench

- Record the results in `Documentation/RADIO_VERIFICATION_STATUS.md` (done 2026-12-24).
- Update the README's "Last bench run" badge with the date (done with the release commit).
- If every step on a radio passes, its "Hardware" status covers v1.6.0.

## Release gate

**Met on 2026-12-24** (see Results), with 4.3 and 4.4 skipped by the owner and 3.3, 6.3 and 7.4
deferred. **Must pass before tagging v1.6.0:**

- **Section 2 (levels and power) on the IC-7100, IC-7600 and IC-9700.** In particular 2.3 (`L RFPOWER 50`
  is refused and nothing is sent) and 2.5 (`setPower(50)` reads back exactly 50; the test asserts it). These are the
  safety fix and the visible rounding change.
- **Section 1 (receive-path regression) on all three Icom radios.** The `FE` preamble change touches
  hardware-verified radios; any `invalidResponse` or timeout there blocks.
- **Section 7.1 and 7.2 (PTT unkey).** A failure of a PTT step blocks the release, as in v1.5.0.
- **Step 7.3 (`ID51Validator` on the ID-51A Plus).** It is a hardware-verified radio on the changed
  Icom receive loop and controller cache code.
- **Step 4.1 and 4.3 (IC-9700 LAN reconnects)**, and **4.4** if the owner can pull the cable on a dummy load.
- **Step 5.1 (K2 `AI` restore).**
- **Step 6.1 (IC-7600 `L RFPOWER 0`).**
- **Section 8 (gain levels) on the IC-7100, IC-7600 and IC-9700:** each of the four reads back
  `0.501961` after `L … 0.5`, and 8.3 is refused.
- **Section 9 is run and its result recorded.** It is a diagnosis: if it shows the bug (focus left
  on Sub, or levels reading Sub), the restore fix (about 20 lines, matching Hamlib) goes in and
  section 9 is run again before tagging.

**Can be deferred** (documented, not blocking): 3.3 (no tool exists for a front-panel channel read), 6.3,
7.4 (TH-D72A: no change on its protocol path), 7.5, section 10, and any step on a radio that was not
available that day.

**On failure:**

1. Stop and note the step, the radio, the console output and the date.
2. A fix that is small and has a mock test goes onto `main` before the tag, and the affected block is re-run.
3. If the fix is not small, or the failing code is a port that is mock-tested only and not on a
   verified radio's path, document it as a known limit under the CHANGELOG entry (replace "Mock-tested
   only" with what the bench showed), open a GitHub issue, and tag without it only if the failure
   does not affect the safety rows above.
4. A failure in section 1, 2.3, 2.5 or 7 is never deferred: fix it or hold the tag.
