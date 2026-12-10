# v1.5.0 bench run sheet

Do these in order; each block is short and leaves the radio as it found it.
🔴 marks a step that **keys the transmitter**: connect a dummy load, and set the power to 10 W or less.
Steps marked **(tool keys without asking)** transmit as soon as they reach PTT, with no prompt.
Record each step as pass or fail with the date. A failure goes into a GitHub issue with the
console output.

## Setup (once)

On a fresh Mac, clone the repository and build once. Run the bench from `main`, or from the
release-candidate commit if one is named.

```bash
git clone https://github.com/jjones9527/SwiftRigControl.git ~/Developer/SwiftRigControl
cd ~/Developer/SwiftRigControl
brew install hamlib               # Hamlib's rigctl, used as terminal B's client
swift build && (cd Tools/SwiftRigControlTools && swift build)
ls /dev/cu.usbserial*            # find each radio's port
export IC7100_SERIAL_PORT=/dev/cu.usbserial-XXXX   # and IC7600_, IC9700_, K2_, THD72_SERIAL_PORT
```

Each new terminal needs the `export` lines again.

- **Hardware suites.** `swift test --filter <Suite>/<test>`. The suites run their tests one at a time,
  and PTT tests ask `y/N` first.
- **rigctld steps.** These use two terminals:
  - **Terminal A** runs the bridge: `cd Tools/SwiftRigControlTools && swift run RigctldEmulator -r <MODEL> -s <PORT> -b <CI-V baud>`.
  - **Terminal B** runs Hamlib's client: `rigctl -m 2 -r localhost:4532 <command>`.
  - Stop the bridge with Ctrl-C before running a suite on the same radio, since only one program
    can open the port.

## 1. IC-7100 (USB): the PTT path (highest risk: echoes every command)

| # | Command | Pass looks like |
| --- | --- | --- |
| 1.1 🔴 | `swift test --filter IC7100HardwareTests/unkeyFromACancelledTask` | Prompt, key, then unkeyed within 2 s; test passes |
| 1.2 🔴 | `swift test --filter IC7100HardwareTests/unkeyBehindQueuedPolls` | Unkey lands within 2 s while polls are queued; test passes |
| 1.3 | A: `swift run RigctldEmulator -r IC-7100 -s $IC7100_SERIAL_PORT -b 19200` | Prints `rigctld server started on port 4532` |
| 1.4 🔴 | B: `while :; do rigctl -m 2 -r localhost:4532 f m t >/dev/null; done` in one shell; in another: `rigctl -m 2 -r localhost:4532 T 1; sleep 1; time rigctl -m 2 -r localhost:4532 T 0` | Radio keys, then unkeys; `T 0` returns in under 1 s; the poll loop shows no errors |
| 1.5 🔴 **(tool keys without asking)** | `cd Tools/SwiftRigControlTools && swift run IC7100Validator` | All tests pass, including the 200 ms PTT test |

## 2. IC-7600 (USB): PTT, then the new modes and the NR change

| # | Command | Pass looks like |
| --- | --- | --- |
| 2.1 🔴 | `swift test --filter IC7600HardwareTests/unkeyFromACancelledTask` and `…/unkeyBehindQueuedPolls` | As 1.1 and 1.2 |
| 2.2 🔴 | `swift test --filter IC7600HardwareTests/pttControl` | Prompt, short key, unkeyed |
| 2.3 | A: `swift run RigctldEmulator -r IC-7600 -s $IC7600_SERIAL_PORT -b 19200` | Listening |
| 2.4 | B: `rigctl -m 2 -r localhost:4532 F 14070000 M PSK 0 m M PSKR 0 m M PKTUSB 0 m` | The radio shows PSK, then PSK-R, then USB-D; each `m` prints `PSK`, `PSKR`, `PKTUSB` |
| 2.5 | B: `rigctl -m 2 -r localhost:4532 l NR U NR 1 l NR u NR U NR 0` | Both `l NR` values are the same, and `u NR` prints `1`. `U NR 1` switches NR on and leaves its level alone |
| 2.6 | Stop A first. `swift test --filter IC7600HardwareTests/frequencyUnderPolling` | 60 tunes on 14.070-14.109 MHz while frequency, mode and PTT are polled every 20 ms; no tune error, every readback matches, no poll error. Receive only. Through v1.4.1 about one in four failed (MacWinlink gateway browser) |
| 2.7 | `swift test --filter IC7600HardwareTests/commandAfterACancelledCommand` (also `IC7100HardwareTests/…`, and `IC9700HardwareTests/…` at 145 MHz) | 15 reads and 15 tunes, each straight after one cancelled 1-15 ms in; none fails. Receive only |

## 3. IC-9700: USB, then LAN (the biggest untested feature)

| # | Command | Pass looks like |
| --- | --- | --- |
| 3.1 | `swift test --filter IC9700HardwareTests/connection` and `…/modeControl` | Pass |
| 3.2 🔴 | `swift test --filter IC9700HardwareTests/pttControl` | Prompt, short key, unkeyed |
| 3.3 | Set the radio's network user and password in its menu, then A: `ICOM_LAN_USER=… ICOM_LAN_PASSWORD=… swift run RigctldEmulator -r IC-9700 -l <radio-ip>` | Connects; no login error |
| 3.4 | B: `rigctl -m 2 -r localhost:4532 f m`. Then Ctrl-C A, and start it again within 5 s | Values match the front panel, and the restart connects with no 20 s wait |
| 3.5 | B: `rigctl -m 2 -r localhost:4532 f m F 145500000 M FM 0 f m`, then set back the original values with `F`/`M` | The radio follows each step, and the original values are restored |
| 3.6 | Pull the radio's network cable, then plug it back in: first for about 20 s, then for 90 s. Then do the 90 s pull again with `--auto-reconnect` added to A | 20 s: commands time out (about 1 s each) and work again as soon as the link returns, with or without the flag (the radio keeps the session). 90 s without the flag: commands keep failing until A is restarted. 90 s with it: A prints the loss and each reconnect attempt, and commands work again by themselves once the radio's own session timeout has expired, about 2-4 minutes after the pull (measured 2026-12-10); until then the radio ignores every attempt |
| 3.7 | Stop A. Run `rigctl -m 3096 -r <radio-ip> -C net_username=…,net_password=… f m` | Same values as 3.4. This is Hamlib's own network client, for comparison |
| 3.8 🔴 | With A running (and `--auto-reconnect`): `rigctl -m 2 -r localhost:4532 T 1`, then pull the cable. Monitor TX on the USB CI-V port if you can | The IC-9700 does **not** unkey when the link drops (2026-12-10). Unkey it by hand after about 15 s unless you are deliberately waiting for the reconnect, which takes 2-4 minutes; the library unkeys after it. **Watch the radio, and be ready to unkey it by hand** |

## 4. Memory `H` then `h` (a persistent write: use an empty scratch channel)

Pick an empty channel on each radio first; 99 is used below. Run with A connected to the radio.

| # | Command | Pass looks like |
| --- | --- | --- |
| 4.1 | B: `printf 'H 99\n14074000\nUSB\n2400\n' \| nc -w 3 localhost 4532` | `RPRT 0` |
| 4.2 | B: `rigctl -m 2 -r localhost:4532 h 99 1` | Shows 14074000 and USB. The radio's memory list shows channel 99 with the same values |
| 4.3 | Clear channel 99 from the front panel | — |

Do this on the IC-7100, IC-7600 and IC-9700.

## 5. Elecraft K2 (the only Elecraft on the bench)

If the K2's USB-serial adapter garbles replies at the K2's 8-N-2 (Hamlib `rigctl -m 2021` also fails, but works with `-C stop_bits=1`), add `K2_STOP_BITS=1` to the suite and validator runs, and `-C stop_bits=1` to the bridge in 5.3.

| # | Command | Pass looks like |
| --- | --- | --- |
| 5.1 🔴 | `swift test --filter K2HardwareTests` (the whole suite, about 2 minutes; PTT asks first) | All pass |
| 5.2 🔴 **(tool keys without asking)** | `cd Tools/SwiftRigControlTools && swift run K2Validator` | 13/13 |
| 5.3 | A: `swift run RigctldEmulator -r K2 -s $K2_SERIAL_PORT -b 4800`. B: `rigctl -m 2 -r localhost:4532 f m G XCHG f G XCHG S 1 VFOB s S 0 VFOA s` | VFOs swap and swap back; split reads `1 VFOB`, then `0 VFOA` |
| 5.4 🔴 | B: `rigctl -m 2 -r localhost:4532 G TUNE` (sends `SW20;`, HOLD TUNE) | The K2 transmits a tune carrier and, with a KAT2, runs an ATU tune (relays click on a mismatched antenna; into a matched dummy load it may end in about 1 s with no clicks), then returns to receive by itself |

## 6. Kenwood TH-D72A (regression pass: the Kenwood engines now run through the CAT queue)

| # | Command | Pass looks like |
| --- | --- | --- |
| 6.1 🔴 **(tool keys without asking)** | `cd Tools/SwiftRigControlTools && swift run THD72Validator` | All pass. The TH-D72 cannot report PTT, so watch the radio key and unkey |

## After the bench

- Record the results in `Documentation/RADIO_VERIFICATION_STATUS.md`.
- Update the README's "Last bench run" badge with the date.
- If every step on a radio passes, its "Hardware" status covers v1.5.0.
- A failure in sections 1 or 2 (PTT) blocks the release. A failure elsewhere is fixed, or documented as a known limit, before the tag. See "Blocks v1.5.0" in
  [PARITY_STATUS_2026-12-08](PARITY_STATUS_2026-12-08.md).
