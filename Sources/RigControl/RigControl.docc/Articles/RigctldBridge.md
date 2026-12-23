# The rigctld TCP bridge

Drive a SwiftRigControl-backed app from WSJT-X, fldigi, JS8Call,
or any Hamlib-compatible client over a local TCP socket.

## Overview

``RigControlServer`` is a TCP server that speaks the Hamlib
`rigctld` text protocol. From the client's perspective it looks
identical to standalone `rigctld` connected to a real radio —
which means every Hamlib-savvy amateur radio tool (WSJT-X,
fldigi, JS8Call, `rigctl`, custom Hamlib clients) Just Works
against a SwiftRigControl-backed app.

This is the integration path of choice for amateur radio
operators using SwiftRigControl-backed apps to do digital modes:
no need to teach WSJT-X about SwiftRigControl — the bridge
makes the connection look like generic Hamlib.

## Starting the bridge

```swift
import RigControl

let rig = try RigController(
    radio: .Icom.ic7600(),
    connection: .serial(path: "/dev/cu.SLAB_USBtoUART", baudRate: 19200)
)
try await rig.connect()

// Listen on 127.0.0.1:4532, the standard rigctld port, so only apps on
// this Mac can connect. Leave out `listenAddress` to listen on every
// interface, as `rigctld` does without `-T`.
let server = RigControlServer(rigController: rig,
                              listenAddress: RigControlServer.loopbackAddress)
try await server.start(port: 4532)

print("rigctld bridge listening on 127.0.0.1:4532")
```

The server has no authentication: anyone who can reach the port can key
the transmitter. Bind it to loopback unless another host needs it.

Multiple Hamlib clients can connect to the same `RigControlServer`
simultaneously — complete rigctld requests are serialized across handlers
that share a ``RigController``, including separate server instances. Direct
library calls are not covered by the rigctld request queue.

## Pointing WSJT-X at the bridge

In **WSJT-X → File → Settings → Radio**:

- **Rig**: `Hamlib NET rigctl`
- **Network Server**: `127.0.0.1:4532`
- **PTT Method**: `CAT`
- Click **Test CAT** — the indicator turns green when the
  bridge replies correctly.

WSJT-X will then read frequency / mode / PTT from your app and
push frequency changes back when the operator double-clicks a
decoded signal.

## Pointing fldigi at the bridge

In **fldigi → Configure → Rig Control → Hamlib**:

- **Use Hamlib**: ✓
- **Rig**: `Hamlib NET rigctl (#2)`
- **Device**: `127.0.0.1:4532`
- Click **Initialize**.

## Manual testing with `rigctl`

Install Hamlib (`brew install hamlib`), then:

```bash
rigctl -m 2 -r localhost:4532

Rig command: f          # query frequency
14230000
Rig command: F 14210000 # set frequency to 14.210 MHz
RPRT 0
Rig command: m          # query mode
USB
2400
Rig command: q          # quit
```

`-m 2` tells `rigctl` to use the `NET rigctl` model — i.e. talk
to a remote rigctld over TCP rather than a local serial port.
`-r localhost:4532` is the address.

## Supported commands

The bridge covers the standard Hamlib client surface:

| Category    | Commands                                                                  |
| ----------- | ------------------------------------------------------------------------- |
| Frequency   | `f`, `F`, `i`, `I`                                                        |
| Mode        | `m`, `M`, `x`, `X`                                                        |
| PTT         | `t`, `T`                                                                  |
| DCD/squelch | `\get_dcd` (per-model/link availability; band A)                         |
| Tuning step | `N`, `n`, `\set_ts`, `\get_ts`                                        |
| Repeater    | `R`, `r`, `O`, `o` (direction and Hz magnitude are separate)              |
| Tone values | `C`, `c`, `D`, `d`, `\set_ctcss_sql`, `\get_ctcss_sql`, `\set_dcs_sql`, `\get_dcs_sql` |
| VFO         | `v`, `V`                                                                  |
| Split       | `s`, `S`, `k`, `K`                                                        |
| RIT / XIT   | `j`, `J`, `z`, `Z`                                                        |
| Levels      | `l`, `L` for AF, RF, SQL, PREAMP, ATT, RFPOWER, AGC, NB, NR, IFFILTER, KEYSPD, CWPITCH, STRENGTH, RAWSTR, SWR, ALC, RFPOWER_METER, RFPOWER_METER_WATTS, COMP_METER, VD_METER, ID_METER |
| Functions   | `u`, `U` for SBKIN, FBKIN, FAGC, SQL, DSQL, NB, NR, RIT, XIT              |
| Memory      | `E`, `e`, `H`, `h`                                                        |
| Parameters  | `P`, `p`, `\set_clock`, `\get_clock`                                      |
| Power conversion | `2` / `\power2mW`, `4` / `\mW2power`                                |
| Antenna     | `Y`, `y`                                                                  |
| Scan        | `g`                                                                       |
| CW          | `b`, `\stop_morse`                                                        |
| Power state | `\set_powerstat`, `\get_powerstat`                                        |
| Info        | `\dump_state`, `\dump_caps` (`1`), `\chk_vfo`, `\get_info` (`_`), `\get_vfo_info`, `\get_vfo_list` |

### v1.1 additions

| Category           | Tokens                                                                     |
| ------------------ | -------------------------------------------------------------------------- |
| VFO operations     | `G` / `\vfo_op` with `CPY`, `XCHG`, `FROM_VFO`, `TO_VFO`, `MCL`, `UP`, `DOWN`, `BAND_UP`, `BAND_DOWN`, `TUNE`, `TOGGLE` |
| Function toggles   | Extended `u` / `U` for COMP, VOX, TONE, TSQL, LOCK, TUNER, ANF, MN, SATMODE, MON, AFC, BC, NB2, APF, REV, DUAL_WATCH, DIVERSITY, MUTE, SCOPE, RESUME, VSC |
| Secondary levels   | Extended `l` / `L` for MICGAIN, COMP, MONITOR_GAIN, VOXGAIN, VOXDELAY, IF_SHIFT |

`IFFILTER` (filter selection, 1-3) and `IF_SHIFT` are
SwiftRigControl tokens. Hamlib's own `IF` level is IF shift in Hz;
the bridge passes it through as such on radios whose Hamlib backend
declares it.

### Unreleased (planned v1.6.0)

Not in v1.5.0, on `main` only:

- `\get_modes` and `\get_mode_bandwidths`.
- `w` / `\send_cmd` and `W` / `\send_cmd_rx` raw passthrough,
  **off by default**: they answer `RPRT -11` unless the app creates
  the server with `allowsRawCommands: true`. Raw bytes bypass every
  check in the library, including PTT tracking.
- A client that stops reading replies is disconnected after
  ``RigControlServer/clientSendTimeout`` (2 s), as rigctld does.

## Capability gating

If the radio doesn't support an operation, the bridge returns a
non-zero `RPRT` code rather than crashing. WSJT-X handles this
gracefully — it stops attempting the operation after a few
NAKs. Custom clients should check the `RPRT` code.

## More information

See `Documentation/NETWORK_CONTROL.md` in the repo for the full
protocol reference and per-command response formats.

## Topics

### Related API

- ``RigControlServer``
- ``RigController``
