# v1.6.0 bench run sheet

Do these in order; each block is short and leaves the radio as it found it.
Everything in v1.6.0 is mock-, fixture- or harness-tested only. This sheet is the short list of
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
  keep the output short.
- **rigctld steps.** These use two terminals (over ssh, run A in the background with `&` and stop it
  with `kill -INT %1`, never `kill -9`, so the radio is closed properly):
  - **Terminal A** runs the bridge: `cd Tools/SwiftRigControlTools && swift run RigctldEmulator -r <MODEL> -s <PORT> -b <CI-V baud>`.
  - **Terminal B** runs Hamlib's client: `rigctl -m 2 -r localhost:4532 <command>`.
  - Stop the bridge with Ctrl-C before running a suite on the same radio, since only one program
    can open the port.
- **Rounding.** A 0..1 level goes out as the nearest 0..255 code, so `0.5` is code 128 and reads back
  `0.501961`. Before v1.6.0 it was code 127 and read `0.498039`.

## 1. Receive-path regression on the Icom radios (U)

The single-`FE`-preamble change (Hamlib `1d925e133`) touches the receive loop of every USB Icom.
Well-formed frames should take the same path as before, so this is a smoke test that nothing else
moved.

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
| 2.3 (U) | B: `rigctl -m 2 -r localhost:4532 l RFPOWER` and note it as PORIG, then `L RFPOWER 50` and `l RFPOWER` | `L RFPOWER 50` prints `RPRT -1`; the radio is not touched (the next `l RFPOWER` still prints PORIG). Before v1.6.0 this asked for full power |
| 2.4 (U) | B: `rigctl -m 2 -r localhost:4532 L RFPOWER 0.5 l RFPOWER`, then `L RFPOWER <PORIG>` | `l RFPOWER` prints `0.501961`; the front-panel power shows about 50% (50 W on a 100 W radio). Put PORIG back |
| 2.5 (U) | Stop A. `swift test --filter IC7600HardwareTests/powerControl 2>&1 \| grep -E 'Power set\|passed\|failed'`; then the same on `IC7100HardwareTests` and `IC9700HardwareTests` | Passes, and the line for the **50 W** step reads exactly `Power set to 50W`. The test's own check allows ±5 W and would pass a 49, so read the printed value. The suite puts the original power back |

Each run of 2.1-2.4 on a radio costs a few seconds. A failure of 2.3 (a value other than `RPRT -1`,
or the power changing) blocks the release: it is the safety fix of this digest.

## 3. Icom memory channels (`1A 00`) (U)

Writes a scratch channel and clears it afterwards. Pick an empty channel; 99 is the default and is
overridden with `MEMORY_TEST_CHANNEL`. Stop A first.

| # | Command | Pass looks like |
| --- | --- | --- |
| 3.1 (U) | `swift test --filter IC7600HardwareTests/memoryWriteReadClear` | Reads back 14 074 000 Hz USB; the channel is cleared at the end. The IC-7600 is the only bench radio with a real `1A 00` layout (`IcomMemoryContentLayout.ic7600`; the other layout is the IC-7300MK2's) |
| 3.2 (U) | `swift test --filter IC7100HardwareTests/memoryWriteReadClear`, and `IC9700HardwareTests/memoryWriteReadClear` | Same result. These use the emulated path (`08`, `08`, `03`/`04`, `07`) on the selected bank or band, which is unchanged; the radio is left in VFO mode on the channel |
| 3.3 | Program a channel on the IC-7600 front panel (frequency, mode, tone, name), then read it back through the library. **There is no command-line tool for this**: `MemoryHardwareChecks` reads only what it wrote, and the bridge's `h` is refused on Icom (their Hamlib memory rows declare no fields) | Frequency, mode, filter, tone and name decode; a blank channel throws `commandFailed`. Without a tool, record this as **not benched** and defer it (see the release gate) |

## 4. IC-9700 over LAN (the unkey-after-reconnect and late-answer window)

Needs the radio's network user and password set in its menu. The hand-written shell loop in 4.1 and
4.2 (and the `stty` / `printf` recipe in 5.1) has not been run yet: try it once with the bridge
stopped, and fix the recipe before trusting a pass or a fail from it.

```bash
export ICOM_LAN_USER=…  ICOM_LAN_PASSWORD=…
cd Tools/SwiftRigControlTools && swift build
```

| # | Command | Pass looks like |
| --- | --- | --- |
| 4.1 (U) | **Recipe not yet run; check it before relying on it.** `for i in 1 2 3 4 5 6 7 8; do .build/debug/RigctldEmulator -r IC-9700 -l <radio-ip> & pid=$!; sleep 6; rigctl -m 2 -r localhost:4532 f m; kill -INT $pid; wait $pid; done` | Each pass prints the front-panel frequency and mode, and the bridge prints `✓ Disconnected`. No pass waits 20 s, times out, or prints a login error. This is the `5e30a4cdb` fix: the receive tracker drops packets addressed to another client |
| 4.2 (U) | **Recipe not yet run; check it before relying on it.** The same with `sleep 1` in place of `sleep 6`, so each restart lands inside the previous session's tail | Same result, or a clean connect timeout followed by success on the next pass; never a wrong reply |
| 4.3 | A: `.build/debug/RigctldEmulator -r IC-9700 -l <radio-ip> --auto-reconnect`. B: `rigctl -m 2 -r localhost:4532 f m`. Pull the radio's network cable for 90 s, plug it back, and wait for A to print the reconnect (2-4 minutes after the pull, as in v1.5.0 step 3.6). Then, at once, B: `rigctl -m 2 -r localhost:4532 f m f m f m` | After the reconnect, every `f` prints a frequency and every `m` a mode. A reply that is an `FB`-style failure, or a value one command behind, means a late ACK/NAK was taken as the next reply (the v1.6.0 fix). Repeat the pull two or three times |
| 4.4 🔴 | As 4.3, but key first: `rigctl -m 2 -r localhost:4532 T 1`, then pull the cable (as v1.5.0 step 3.8). Keep the radio on a dummy load at 10 W or less. Unkey it by hand after about 15 s unless you are deliberately waiting for the reconnect | After the reconnect the library unkeys the radio (`T 0` not needed), and the next `f m f m` right after the reconnect read correctly: the unkey's own ACK must not be read as the answer to `f`. **Be ready to unkey by hand** |

## 5. Elecraft K2: AI restore, and the RFPOWER refusal

The K2 runs at 4800 baud, 8-N-2. If its USB-serial adapter garbles replies, add `K2_STOP_BITS=1` to the
suite runs and `-C stop_bits=1` to the bridge, as in v1.5.0.

| # | Command | Pass looks like |
| --- | --- | --- |
| 5.1 (U) | **Recipe not yet run; check it before relying on it.** Put the K2 in a known non-zero AI mode with no library involved: `stty -f $K2_SERIAL_PORT 4800 cs8 cstopb raw -echo; printf 'AI2;' > $K2_SERIAL_PORT`. Then A: `swift run RigctldEmulator -r K2 -s $K2_SERIAL_PORT -b 4800` and Ctrl-C it after the `f m` of 5.3. Then read AI back: `printf 'AI;' > $K2_SERIAL_PORT & head -c 4 < $K2_SERIAL_PORT` | Prints `AI2;`: connect read `AI;` before sending `AI0;`, and disconnect sent `AI2;` back. Through v1.5.0 it left the K2 in `AI0`. If `stty` settings are lost when the port closes, do the same read from `screen $K2_SERIAL_PORT 4800,cs8,cstopb` (a K2 in AI2 prints `IF…;` lines as you turn the dial) |
| 5.2 (U) | `swift test --filter K2HardwareTests/connection`, and `…/frequencyControl` | Pass: the connect-time `AI;` read does not upset the K2's replies |
| 5.3 (U) | A running on the K2. B: `rigctl -m 2 -r localhost:4532 f m \get_dcd` | The front-panel frequency and mode, and `0` or `1` for DCD (unchanged: the K2 keeps `BY`) |
| 5.4 (U) | B: `rigctl -m 2 -r localhost:4532 l RFPOWER` and note it as KORIG, then `L RFPOWER 0.04`, `L RFPOWER 50`, `L RFPOWER 0.5`, `l RFPOWER`, and `L RFPOWER <KORIG>` | `L RFPOWER 0.04` and `L RFPOWER 50` print `RPRT -1` and change nothing (below the 0.05 minimum, above 1.0; `kenwood.c:4020`, `level_gran_elecraft.h:28`). `0.5` is accepted and `l RFPOWER` reads about 0.5. Put KORIG back |

## 6. Power at its minimum (operator, dummy load)

| # | Command | Pass looks like |
| --- | --- | --- |
| 6.1 🔴 | **Dummy load connected.** A on the IC-7600: `swift run RigctldEmulator -r IC-7600 -s $IC7600_SERIAL_PORT -b 19200`. B: `rigctl -m 2 -r localhost:4532 l RFPOWER` (note as PORIG), `L RFPOWER 0`, `l RFPOWER` | `L RFPOWER 0` prints `RPRT 0`, and the radio gets `14 0A 00 00` (it was raised to 0.05 before). The front panel shows the radio's own minimum power. `l RFPOWER` reports what the radio says, not a floored `0.050000` |
| 6.2 🔴 | Still on the dummy load: B: `rigctl -m 2 -r localhost:4532 T 1; sleep 1; rigctl -m 2 -r localhost:4532 T 0`. Then `L RFPOWER <PORIG>` | Keys at minimum power and unkeys within 2 s. Watch the radio. Put the power back |
| 6.3 🔴 | The same on the IC-7100 and IC-9700 (optional: the code path is shared, and 6.1 is the new part) | As 6.1 |

## 7. PTT regression (operator, dummy load)

The v1.5.0 PTT fixes must still hold with the new receive path. These are the v1.5.0 steps 1.1, 1.2,
2.1 and 3.2 again.

| # | Command | Pass looks like |
| --- | --- | --- |
| 7.1 🔴 | `swift test --filter IC7100HardwareTests/unkeyFromACancelledTask` and `…/unkeyBehindQueuedPolls`; the same on `IC7600HardwareTests` | Each prompts, keys, and unkeys within 2 s; tests pass |
| 7.2 🔴 | `swift test --filter IC7600HardwareTests/pttControl`, and `IC9700HardwareTests/pttControl` | Prompt, short key, unkeyed |
| 7.3 🔴 **(tool keys without asking)** | Optional, as time allows: `cd Tools/SwiftRigControlTools && swift run THD72Validator`, and `ID51Validator`. Nothing in `[Unreleased]` changes the TH-D72A or ID-51A Plus code paths; this is only a check that the shared bridge and queue changes did not move them | All pass. The TH-D72 cannot report PTT, so watch the radio key and unkey |
| 7.4 (U) | Optional, receive only (the ID-51A Plus passed `ID51Validator` on 2026-12-10, so this is the check for the 5 W `maxPower` change). A: `swift run RigctldEmulator -r ID-51 -s $ID51_SERIAL_PORT -b 9600`. B: `rigctl -m 2 -r localhost:4532 \dump_state` | The TX range lines end `1000 5000` (1 W low, 5 W high in mW), not `1000 100000`. `\dump_caps` shows `Max power: 5 W`. Frequency and mode reads (`f m`) are unchanged |

## Not on the bench

K3, K3S, K4 (`IC` squelch, `RA` in dB, `NB$`, `PCnnnr`), the QMX and QCX/QDX, the FTX-1, the IC-7300MK2
memory layout, the IC-R75 `PBT_IN`/`PBT_OUT` in Hz, and Yaesu newcat `RFPOWER` are all on radios nobody
here owns. They stay "definition-only, mock-tested" in the verification table.

## After the bench

- Record the results in `Documentation/RADIO_VERIFICATION_STATUS.md`.
- Update the README's "Last bench run" badge with the date.
- If every step on a radio passes, its "Hardware" status covers v1.6.0.

## Release gate

**Must pass before tagging v1.6.0:**

- **Section 2 (levels and power) on the IC-7100, IC-7600 and IC-9700.** In particular 2.3 (`L RFPOWER 50`
  is refused and nothing is sent) and 2.5 (`setPower(50)` reads back exactly 50). These are the
  safety fix and the visible rounding change.
- **Section 1 (receive-path regression) on all three Icom radios.** The `FE` preamble change touches
  hardware-verified radios; any `invalidResponse` or timeout there blocks.
- **Section 7.1 and 7.2 (PTT unkey).** A failure of a PTT step blocks the release, as in v1.5.0.
- **Step 4.1 and 4.3 (IC-9700 LAN reconnects)**, and **4.4** if the owner can pull the cable on a dummy load.
- **Step 5.1 (K2 `AI` restore).**
- **Step 6.1 (IC-7600 `L RFPOWER 0`).**

**Can be deferred** (documented, not blocking): 3.3 (no tool exists for a front-panel channel read), 6.3,
7.3, and any step on a radio that was not available that day.

**On failure:**

1. Stop and note the step, the radio, the console output and the date.
2. A fix that is small and has a mock test goes onto `main` before the tag, and the affected block is re-run.
3. If the fix is not small, or the failing code is a port that is mock-tested only and not on a
   verified radio's path, document it as a known limit under the CHANGELOG entry (replace "Mock-tested
   only" with what the bench showed), open a GitHub issue, and tag without it only if the failure
   does not affect the safety rows above.
4. A failure in section 1, 2.3, 2.5 or 7 is never deferred: fix it or hold the tag.
