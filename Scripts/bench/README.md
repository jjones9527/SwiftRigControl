# Bench scripts (bench Mac)

Helpers for the operator retests in
[`Documentation/BENCH_RUN_SHEET_v1.7.0.md`](../../Documentation/BENCH_RUN_SHEET_v1.7.0.md)
("Retests still needed (operator)"). Run them on the bench Mac, from a checkout in a directory
named `SwiftRigControl` (the Tools package only builds there).

## Setup

```sh
cd ~/Developer/SwiftRigControl && git pull
cd Tools/SwiftRigControlTools
swift build --product RigctldEmulator && swift build --product Bench170
```

Logs go to `/tmp/bench-v170` (override with `BENCH_LOG_DIR`).

## Safety rules (owner's standing rules)

- **Nothing may transmit unless the operator is present with a dummy load**, and each keying step
  is its own confirmed command. `Bench170 ptt-latency` and `sat-tx` need
  `RIGCONTROL_PTT_CONFIRM=<radio>`; set it only for that one run.
- Before and after every step, read PTT (`t` in the bridge) and confirm 0.
- Mode-set bytes on the IC-7100, IC-7600, IC-9700 and ID-51 are not to be changed.
- Memory channels: the TH-D72A's memories are **read only**; on the IC-7100 only bank D channel 90
  may be written; on the IC-7600 channel 90 is scratch; on the IC-9700 none, unless the operator
  names one.
- Put back anything a step changes (frequency, mode, filter, split, satellite mode). `V VFOA` on
  an IC-9700 in memory or DR mode drops it to VFO mode; the bridge cannot undo that (press MEMO or DR).
- LAN host and credentials come from `ICOM_LAN_HOST`, `ICOM_LAN_USER` and `ICOM_LAN_PASSWORD` in the shell. Never write them
  into a file in the repo or a log.

## Radios and ports (bench Mac, 2026-12-29)

| Radio | Port | Baud | Notes |
|---|---|---|---|
| IC-7100 | `/dev/cu.usbserial-14610` | 19200 | |
| IC-7600 | `/dev/cu.usbserial-141320` | 19200 | |
| IC-9700 | `/dev/cu.usbserial-142220` | 115200 | also over LAN (`ICOM_LAN_HOST`) |
| K2 | `/dev/cu.usbserial-14240` | 4800 | adapter needs **one stop bit**, see below |
| ID-51 | find after plugging in | 9600 | DATA jack, CI-V address 86h |
| TH-D72A | find after plugging in | 9600 | PC PORT on (Menu 350) |

Port numbers follow the USB hub position; after plugging a radio in, compare
`ls /dev/cu.usbserial-*` before and after, or `ioreg -p IOUSB -l | grep -E "USB Product Name|USB Serial"`.

The K2's default stays 8-N-2 (as Hamlib), but the bench adapter garbles 8-N-2, so every K2 run
passes one stop bit: `RigctldEmulator -C stop_bits=1`, `Bench170 --stop-bits 1`,
`rigctl -C stop_bits=1`, tests `K2_STOP_BITS=1`.

## Scripts

- `br.sh MODEL PORT BAUD [bridge args] -- cmd ...`: bridge on TCP 4533 (not 4532, which the
  owner's app may use), one rigctld command at a time, with the wire trace per command.
- `brc.sh ...`: the same, one compact line per command.
- `lan.sh [SECONDS]`: IC-9700 LAN bridge with `--auto-reconnect`, polls `f` / `m` every 2 s
  into `lanloop.log`. Use it for the cable-pull retest.

Examples:

```sh
Scripts/bench/brc.sh IC-7600 /dev/cu.usbserial-141320 19200 -- "f" "m" "s" "t"
Scripts/bench/brc.sh K2 /dev/cu.usbserial-14240 4800 -C stop_bits=1 -- "f" "m" "t"
Scripts/bench/brc.sh ID-51 /dev/cu.usbserial-XXXX 9600 -- "V VFOB" "C 885" "c" "V VFOA" "t"
ICOM_LAN_HOST=... ICOM_LAN_USER=... ICOM_LAN_PASSWORD=... Scripts/bench/lan.sh 120
```

`I` / `X` and other split commands only act in the same bridge session as the `S` that set split,
so put them in one `br.sh` call. Hamlib's own `rigctl` (4.7.2, `/opt/homebrew/bin/rigctl`) is
installed for side-by-side comparison.
