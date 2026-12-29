# Network Control (rigctld Protocol)

SwiftRigControl provides a rigctld-compatible server for its implemented radio operations over TCP/IP networks. Command availability depends on the model, direction and transport; the catalog-wide parity work is ongoing.

> API reference: the [DocC catalog](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/). This guide covers the how-to.

Receiver-setting commands (since v1.5.0) include tuning steps (`N/n`), repeater
direction/offset (`R/r`, `O/o`), CTCSS/DCS values (`C/c`, `D/d`, and long SQL
commands) and DCD (`\get_dcd`). Explicit setting VFO tokens are retained.
See [receiver-setting units, availability and exceptions](RECEIVER_SETTINGS_PARITY_2026-11-30.md)
before choosing tone-enable or receiver-targeting behavior. Successful setting
getters return only their value in the default protocol; extended replies
include the field label and RPRT status.

## Table of Contents
- [Overview](#overview)
- [Quick Start](#quick-start)
- [Protocol Modes](#protocol-modes)
- [Command Reference](#command-reference)
- [Server API](#server-api)
- [Client Examples](#client-examples)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)

## Overview

The rigctld protocol is Hamlib's standard network protocol for remote rig control. It provides:

- **TCP/IP Access**: Control radios over a trusted local network (see the security note below)
- **Multi-Client Support**: Multiple simultaneous client connections
- **Protocol Compatibility**: Compatible with Hamlib's rigctl and other clients
- **Two Response Modes**: Default (minimal) and Extended (verbose with return codes)

> **Security:** by default `RigControlServer` listens on every network
> interface, and it has no authentication or allow-list. Anyone who can reach
> the port can key the transmitter (`T 1`), change frequency and mode, write
> memory channels (`H`), change radio parameters, menu items and the
> clock. Raw CAT bytes (`w`/`W`, new in v1.6.0) are
> refused unless the app passes `allowsRawCommands: true`; once enabled,
> any client can send the radio anything (see [Raw Commands](#raw-commands)).
> Hamlib's `rigctld` also listens on every interface by default; its
> `-T` option restricts the address, as `listenAddress:` does here (pass
> `RigControlServer.loopbackAddress` when only apps on this Mac need it; see
> [Server API](#server-api)). Otherwise run it only on a network you trust,
> block the port at the firewall for other hosts, and do not forward it to the
> internet. For remote operation, use a VPN or an SSH tunnel to a trusted host
> instead.

### Architecture

```
┌──────────────┐         ┌────────────────┐         ┌──────────────┐
│   rigctl     │◄───────►│ RigControlServer│◄───────►│ RigController │
│  (Client)    │  TCP    │   (rigctld)     │  Swift  │              │
└──────────────┘  4532   └────────────────┘   API   └──────┬───────┘
                                                             │
                                                             ▼
                                                      ┌──────────────┐
                                                      │  Radio       │
                                                      │  (CI-V/CAT)  │
                                                      └──────────────┘
```

## Quick Start

### Starting a rigctld Server

```swift
import RigControl

// Create rig controller
let rig = try RigController(
    radio: RadioDefinition.Icom.ic7600(),
    connection: .serial(path: "/dev/cu.usbserial-0", baudRate: 19200)
)

try await rig.connect()

// Create and start rigctld server
let server = RigControlServer(rigController: rig)
try await server.start(port: 4532)

print("rigctld server listening on port 4532")

// Server runs until stopped
// ... your application logic ...

await server.stop()
```

### Using the Test Tool

SwiftRigControl includes a ready-to-use test tool, `RigctldEmulator`, in the
separate `Tools/SwiftRigControlTools` package (build it there with
`swift build --product RigctldEmulator`; the paths below are relative to
that directory). With no `-r`, it uses the IC-7600 definition.

```bash
# Run with the in-memory dummy radio (no serial connection)
.build/debug/RigctldEmulator -r DUMMY

# Drive it with Hamlib's own network client
rigctl -m 2 -r localhost:4532 f

# VFO-argument mode, like rigctld -o
.build/debug/RigctldEmulator -r DUMMY -o
rigctl -m 2 -r localhost:4532 f VFOA

# Connect to real radio
.build/debug/RigctldEmulator -s /dev/cu.usbserial-0 -b 19200 -r IC-7600

# Use custom port
.build/debug/RigctldEmulator -r DUMMY -p 4533
```

### Connecting Clients

Once the server is running, connect using any rigctld-compatible client:

```bash
# Using Hamlib's rigctl
rigctl -m 2 -r localhost:4532

# Using telnet
telnet localhost 4532

# Using netcat
nc localhost 4532
```

## Protocol Modes

Replies follow Hamlib rigctld's framing. Hamlib is tracked at upstream
master; the last measurement was against `814b01163` (82 of 128 framings
match, 42 differ only by a feature the Swift dummy lacks, 4 differ; see
[bridge parity](BRIDGE_PARITY_2026-12-22.md)).

### Default Protocol

Getters print only their values. Commands without output (setters) end
with `RPRT 0`. Errors always print `RPRT <code>`.

```
Client: f\n
Server: 14230000\n

Client: m\n
Server: USB\n
Server: 2400\n

Client: F 14074000\n
Server: RPRT 0\n
```

### Extended Response Protocol

Prefix any command with `+` for a labeled reply, or with `;`, `|` or `,` to
use that character as the separator:

```
Client: +f\n
Server: get_freq:\n
Server: Frequency: 14230000\n
Server: RPRT 0\n

Client: +F 14074000\n
Server: set_freq: 14074000\n
Server: RPRT 0\n

Client: ;m\n
Server: get_mode:;Mode: USB;Passband: 2400;RPRT 0\n
```

`\set_ext_response 1` (a SwiftRigControl extension) answers every later
command on the connection as if it carried `+`.

*New in v1.6.0:* a line that fails to parse still gets the
extended header when it carried a prefix (`+F abc` answers `set_freq: abc`,
then `RPRT -1`), as rigctld does.

`H` (`\set_channel`) reads its channel fields from the following lines. In
default mode nothing is printed until the final `RPRT`. *New in
v1.6.0:* in extended mode the header comes first and each field is prompted
for (`Bank Num: `, `Freq: `, ...), as in Hamlib's `rigctl_prepare_channel`,
and the first value that does not parse ends the command with `RPRT -1`.

*New in v1.6.0:* a client that stops reading replies is
disconnected once a reply has waited 2 seconds to be sent
(`RigControlServer.clientSendTimeout`, Hamlib's
`RIGCTLD_SEND_TIMEOUT_SECONDS`), so one stalled client cannot hold the radio.

### VFO Mode

Like rigctld, each connection starts with VFO arguments off: `\chk_vfo`
answers `0` and commands take no VFO token. A client may switch its own
connection with `\set_vfo_opt 1`; then each VFO-capable command takes a
leading VFO (`f VFOA`, `F VFOB 7074000`). Start every connection in VFO mode,
as `rigctld -o` does, with `RigControlServer(rigController:vfoMode: true)`.

Untargeted frequency and mode commands act on the VFO last selected with
`V` (or reported by the radio). A VFO token reaches frequency and mode;
levels, functions and RIT/XIT return `RPRT -12` (VFO not targetable) for a
VFO other than the current one.

## Command Reference

### Frequency Commands

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Get Frequency | `f` | `\get_freq` | None | Returns frequency in Hz |
| Set Frequency | `F` | `\set_freq` | `<hz>` | Sets frequency in Hz |

**Examples:**
```
f                    # Get: 14230000
F 14230000          # Set to 14.230 MHz
\set_freq 7074000   # Set to 7.074 MHz
```

### Mode Commands

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Get Mode | `m` | `\get_mode` | None | Returns mode and passband |
| Set Mode | `M` | `\set_mode` | `<mode> [passband]` | Sets operating mode |

**Supported Modes:** LSB, USB, CW, CWR, AM, AMN, AMS, FM, FMN, WFM, RTTY, RTTYR, PKTLSB (DATA-LSB), PKTUSB (DATA-USB), PKTFM (DATA-FM), PKTFMN, PKTAM, PSK, PSKR, C4FM, D-STAR, P25, DPMR, NXDN-VN, NXDN-N, DCR. Hamlib's dashed spellings (`CW-R`, `RTTY-R`, `USB-D`, `LSB-D`, `FM-D`, `AM-D`) are accepted too. Whether a mode can be set depends on the radio.

**Examples:**
```
m                    # Get: USB\n2400
M USB 2400          # Set USB with 2400 Hz passband
\set_mode CW 500    # Set CW with 500 Hz passband
```

### VFO Commands

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Get VFO | `v` | `\get_vfo` | None | Returns current VFO |
| Set VFO | `V` | `\set_vfo` | `<vfo>` | Selects VFO |

**VFO Names:** VFOA, VFOB, Main, Sub (`V` accepts them case-insensitively; replies print `Main`/`Sub` as Hamlib does)

**Examples:**
```
v                    # Get: VFOA
V VFOB              # Select VFO B
\set_vfo MAIN       # Select main VFO
```

### PTT Commands

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Get PTT | `t` | `\get_ptt` | None | Returns PTT state (0/1) |
| Set PTT | `T` | `\set_ptt` | `<state>` | Sets PTT (0=off, 1=on) |

**Examples:**
```
t                    # Get: 0
T 1                 # Enable PTT
\set_ptt 0          # Disable PTT
```

### Level Commands (DSP Controls)

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Get Level | `l` | `\get_level` | `<name>` | Gets level value (AGC, etc.) |
| Set Level | `L` | `\set_level` | `<name> <value>` | Sets level value |

**Supported Levels:**
- **AGC**: Automatic Gain Control speed
  - Hamlib enum values: 0=OFF, 1=SUPERFAST, 2=FAST, 3=SLOW, 5=MID, 6=AUTO
  - Availability is model-specific; IC-703/IC-706MKIIG accept FAST/SLOW only.
  - Superfast (1) maps independently on IC-R75; unsupported models reject it.
    USER (4) is not represented by the public API and is rejected.
  - X6200 supports OFF/FAST/SLOW/AUTO. X6100 currently accepts OFF/FAST only;
    its conflicting published codes 2/3 remain unavailable.

- **NB**: Noise Blanker (impulse noise suppression)
  - Hamlib float 0.0-1.0: 0 turns the blanker off, any other value enables it
    at that fraction of full scale (the library's 0-255 level)
  - An enabled blanker whose radio reports no level reads as 1.000000

- **NR**: Noise Reduction (continuous noise suppression)
  - Hamlib float 0.0-1.0, written as the level alone where the radio has a
    separate NR level (Icom: nearest code on the 0-255 scale, so 0.5 is 128)

- **IFFILTER**: IF filter selection (a SwiftRigControl token; Hamlib's `IF`
  level is IF shift in Hz and is passed through as such where the model
  declares it)
  - Values: 1=FIL1 (wide), 2=FIL2 (medium), 3=FIL3 (narrow)
  - Requires a radio with IF filter selection (for example the IC-7600)

Other named levels include `AF`, `RF`, `SQL`, `PREAMP`, `ATT`, `RFPOWER`,
`MICGAIN`, `COMP`, `MONITOR_GAIN`, `VOXGAIN`, `KEYSPD`, `CWPITCH`, `IF_SHIFT`
(a SwiftRigControl token) and the read-only meters `STRENGTH`, `RAWSTR`,
`SWR`, `ALC`, `RFPOWER_METER`, `RFPOWER_METER_WATTS`, `COMP_METER`,
`VD_METER` and `ID_METER`. 0..1 levels whose nearest 0-255 code is out of
range get `RPRT -1` and nothing is sent.

On every radio in the catalog, a level the radio's Hamlib backend does not
declare is refused as rigctld refuses it: `L` answers `RPRT -11` and `l`
answers `RPRT -1`, with nothing sent to the radio, and `\dump_state` reports
Hamlib's level masks. The named levels above are therefore served only where
that radio's backend declares them (for example the K2 serves no `AF`, `RF`,
`NR`, `NB` or `RAWSTR` through the bridge). The library API is not gated by
this. One deliberate difference: a level Hamlib declares that the library
does not serve on that radio can be excluded, and is then neither reported
in `\dump_state` nor accepted. Today that is the QRP Labs QCX/QDX's
`VOXDELAY`, `SLOPE_LOW`, `SLOPE_HIGH`, `BKIN_DLYMS` and `METER` (Hamlib
gives it the TS-480's level list); the (tr)uSDX declares no levels in
Hamlib, so every `l` / `L` on it is refused.

**Examples:**
```
l AGC               # Get current AGC: 2 means FAST
L AGC 2             # Set fast AGC
L AGC 5             # Set medium AGC, if supported
\get_level AGC      # Get AGC (long form)

l NB                # Get NB: 0.000000 (off) up to 1.000000
L NB 0              # Disable noise blanker
L NB 0.5            # Enable NB at half scale
\set_level NB 0.25  # Long form

l NR                # Get NR level: 0.000000 to 1.000000
L NR 0.3            # Set NR level

l IFFILTER          # Get IF filter: 1, 2, or 3
L IFFILTER 1        # Select FIL1 (wide filter)
L IFFILTER 3        # Select FIL3 (narrow filter for weak signals)
\set_level IFFILTER 3  # Long form
```

### Split Operation Commands

Kenwood status reads use IF's split flag (TS-990 uses TB); transmit VFO B
alone does not establish split. Yaesu FT-based reads compare TX with the
selected receive VFO where VS is available. Malformed ST/FT replies fail;
the FT-891 alone enables its documented ST2 (+5 kHz split) status through
the preset's offset-split quirk. Explicit TX-target handling remains part
of the [ongoing split audit](SPLIT_STATUS_PARITY_2026-11-30.md).

The current split setter accepts an omitted TX argument or B/Sub when
enabling the legacy route; explicit A/Main reverse split is not implemented
and returns an error before I/O, except on Icom radios, where `S 1 VFOA` is a
reverse split as in Hamlib (select VFO B or Sub, then `0F 01`; on the IC-9700,
IC-9100 and IC-910H it turns split on). Under `vfo_opt=1`, only A/Main receive
prefixes are accepted for this setter; other prefixes, including `currVFO`,
are rejected rather than discarded. Disabling split validates a supplied
TX name but rejoins RX/TX through the model's existing path. TS-990 uses
`CB0; TB1;` to enable and `TB0;` to disable, preserving receive selection
on disable. This does not establish model-wide RX/TX targeting parity.

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Get Split | `s` | `\get_split_vfo` | None | Returns split state and TX VFO |
| Set Split | `S` | `\set_split_vfo` | `<enable> [txvfo]` | Enables/disables split |
| Get Split Freq | `i` | `\get_split_freq` | None | Returns TX frequency |
| Set Split Freq | `I` | `\set_split_freq` | `<hz>` | Sets TX frequency |
| Get Split Mode | `x` | `\get_split_mode` | None | Returns TX mode |
| Set Split Mode | `X` | `\set_split_mode` | `<mode> [passband]` | Sets TX mode |
| Get Split Freq+Mode | `k` | `\get_split_freq_mode` | None | TX frequency, mode and passband |
| Set Split Freq+Mode | `K` | `\set_split_freq_mode` | `<hz> <mode> [passband]` | Sets both; K3/K3S/K4 use one verified transaction |

**Examples:**
```
s                    # Get split: 0 VFOB
S 1 VFOB            # Enable split, TX on VFO B
I 14235000          # Set TX frequency
X LSB 2400          # Set TX mode to LSB
```

While the cached split is off (after `S 0`, or an `s` that read off), `i` and
`x` answer `0` (`x` with an empty mode and width 0) with no CAT traffic, as
rigctld does; K3 / K3S still read the radio. On Icom, FT-847, FT-817/818 and
Jupiter radios `s` reports the TX VFO the Hamlib backend reports (for example
`Sub` on an IC-7600 with Main selected and split on).

### Information Commands

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Dump Caps | `1` | `\dump_caps` | None | Returns radio capabilities |
| Dump State | N/A | `\dump_state` | None | Returns radio state info |
| Check VFO | N/A | `\chk_vfo` | None | Checks if VFO mode is on |
| Set Lock Mode | N/A | `\set_lock_mode` | `<n>` | Sets the server-wide mode lock (shared by all clients, never sent to the radio) |
| Get Lock Mode | N/A | `\get_lock_mode` | None | Returns the mode lock (0 = unlocked). Hamlib clients query it before every mode change |
| Set VFO Option | N/A | `\set_vfo_opt` | `<0|1>` | Turns VFO-argument mode on or off for this connection |
| Get Info | `_` | `\get_info` | None | Radio description |
| Get VFO Info | N/A | `\get_vfo_info` | `<vfo>` | Frequency, mode, passband, split and satellite mode of one VFO |
| Get VFO List | N/A | `\get_vfo_list` | None | The radio's VFO names |
| Get Modes | N/A | `\get_modes` | None | New in v1.6.0. Supported modes, then each mode's Normal/Narrow/Wide passband (Narrow and Wide print 0) |
| Mode Bandwidths | N/A | `\get_mode_bandwidths` | `<mode>` | New in v1.6.0. Normal/Narrow/Wide passband of one mode |
| Client Version | N/A | `\client_version` | `<text>` | Accepted and ignored |
| Transceive | `A` / `a` | `\set_trn` / `\get_trn` | — | Deprecated in Hamlib; answers `RPRT -18` |

The tables in this reference are not exhaustive: the bridge also serves RIT/XIT
(`J/j`, `Z/z`), functions (`U/u`), parameters (`P/p`), memory (`E/e`, `H/h`),
VFO operations and scan (`G`, `g`), Morse (`b`), antennas, clock and power
status. Other Hamlib commands the bridge does not implement (for example DTMF,
voice memory, streaming, password) are recognised and answered `RPRT -11`.

### Raw Commands

*New in v1.6.0; not in v1.5.0.*

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Send Command | `w` | `\send_cmd` | `<cmd>` (rest of the line) | Sends raw CAT bytes and prints the radio's reply |
| Send Command, Read | `W` | `\send_cmd_rx` | `<cmd> <n or terminator>` | As `w`, reading `n` bytes or up to the terminator |

These follow Hamlib's `send_cmd` (`rigctl_parse.c`): Icom commands are hex
(`w xFE xFE x94 xE0 x03`, `FD` appended) and the reply is printed as
`\0xFE\0xFE... <length>`; Kenwood, Elecraft and Yaesu text is sent as typed
(`w FA;`) and each `;`-terminated reply is followed by a NUL byte; other text
radios get a carriage return appended. A command the radio does not answer
prints nothing and succeeds. In extended mode the reply follows `Reply: `.

**Off by default: a deliberate divergence from Hamlib.** Hamlib's `rigctld`
offers these to every client and has no option to turn them off
(`rigctl_parse.c:434-435`). The bridge answers `RPRT -11` and sends nothing
unless the app opts in. Raw commands can key the transmitter without the
library's PTT tracking seeing it, or change any menu setting, bypassing every
check in the library. And `RigControlServer` listens on every interface by
default. WSJT-X, fldigi and JS8Call need only the typed commands.

To serve them to trusted clients, preferably on this Mac only:

```swift
let server = RigControlServer(rigController: rig,
                              listenAddress: RigControlServer.loopbackAddress,
                              allowsRawCommands: true)
try await server.start(port: 4532)
// Clients may now send `w FA;` (Kenwood) or `w xFE xFE x94 xE0 x03` (Icom).
```

Once enabled, the bytes are sent inside the protocol's own transaction lock
(they never interleave with the library's polling) and the state cache is
cleared afterwards.

### Power Conversion Commands

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Power to mW | `2` | `\power2mW` | `<pwr> <freq> <mode>` | Converts normalized power to milliwatts |
| mW to Power | `4` | `\mW2power` | `<mw> <freq> <mode>` | Converts milliwatts to normalized power |

### Protocol Control

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Extended Response | N/A | `\set_ext_response` | `<0\|1>` | Enables/disables extended responses |
| Quit | `q` | `\quit` | None | Closes connection |

## Server API

### RigControlServer

The main server class for rigctld protocol.

```swift
public actor RigControlServer {
    /// Initialize with a rig controller.
    /// listenAddress: a numeric IPv4/IPv6 address to listen on, like
    /// `rigctld -T`; nil (the default) listens on every interface.
    /// allowsRawCommands: new in v1.6.0.
    public init(rigController: RigController, maxClients: Int = 32,
                vfoMode: Bool = false, listenAddress: String? = nil,
                allowsRawCommands: Bool = false)

    /// "127.0.0.1": only apps on this Mac can connect
    public static let loopbackAddress: String

    /// 2 s; new in v1.6.0
    public static let clientSendTimeout: Duration

    /// Start the server on specified port
    /// - Parameter port: TCP port (default: 4532)
    /// - Throws: RigControlServerError if server cannot start
    public func start(port: UInt16 = 4532) async throws

    /// Stop the server and close all connections
    public func stop() async

    /// Check if server is currently running
    public var isRunning: Bool { get }

    /// Current listening port (nil if stopped)
    public var port: UInt16? { get }
}
```

To accept clients on this Mac only, as `rigctld -T 127.0.0.1` does:

```swift
let server = RigControlServer(rigController: rig,
                              listenAddress: RigControlServer.loopbackAddress)
try await server.start(port: 4532)
```

The address must be numeric (`127.0.0.1`, `::1`, or one of this Mac's own
addresses); host names are not resolved. An address the server cannot bind
makes `start(port:)` throw `RigControlServerError.cannotBind`.

### Error Handling

```swift
public enum RigControlServerError: Error {
    /// Server is already running
    case alreadyRunning

    /// Cannot bind to port (may be in use)
    case cannotBind(port: UInt16)

    /// Connection closed by client
    case connectionClosed

    /// Failed to encode response
    case encodingError
}
```

### Return Codes

Errors print `RPRT <code>` in both modes, with Hamlib's values
(`RigctldProtocol.ReturnCode`):

| Code | Hamlib | Description |
|------|--------|-------------|
| 0 | RIG_OK | Command succeeded |
| -1 | RIG_EINVAL | Invalid parameter |
| -2 | RIG_ECONF | Invalid configuration |
| -3 | RIG_ENOMEM | Out of memory |
| -4 | RIG_ENIMPL | Function not implemented |
| -5 | RIG_ETIMEOUT | Communication timed out |
| -6 | RIG_EIO | I/O error (including not connected) |
| -7 | RIG_EINTERNAL | Internal error |
| -8 | RIG_EPROTO | Protocol error (unexpected reply) |
| -9 | RIG_ERJCTED | Command rejected by the radio |
| -10 | RIG_ETRUNC | Argument truncated (never sent by the bridge) |
| -11 | RIG_ENAVAIL | Not available on this radio |
| -12 | RIG_ENTARGET | VFO not targetable |
| -13 | RIG_BUSERROR | Bus error |
| -14 | RIG_BUSBUSY | Bus collision |
| -18 | RIG_EDEPRECATED | Deprecated command (`set_trn` / `get_trn`) |

## Client Examples

### Python Client

```python
import socket

# Connect to rigctld server
sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
sock.connect(('localhost', 4532))

# Get frequency
sock.send(b'f\n')
freq = sock.recv(1024).decode().strip()
print(f"Frequency: {freq} Hz")

# Set mode
sock.send(b'M USB 2400\n')
response = sock.recv(1024)

# Enable extended responses
sock.send(b'\\set_ext_response 1\n')
sock.recv(1024)

# Get mode with extended response
sock.send(b'\\get_mode\n')
response = sock.recv(1024).decode()
print(response)  # get_mode:\nMode: USB\nPassband: 2400\nRPRT 0\n

sock.close()
```

### Shell Script

```bash
#!/bin/bash

# Connect to rigctld
exec 3<>/dev/tcp/localhost/4532

# Get frequency
echo "f" >&3
read freq <&3
echo "Frequency: $freq Hz"

# Set frequency
echo "F 14230000" >&3
read response <&3

# Get mode
echo "m" >&3
read mode <&3
read passband <&3
echo "Mode: $mode, Passband: $passband Hz"

# Close connection
echo "q" >&3
exec 3<&-
```

### rigctl (Hamlib)

```bash
# Interactive mode
rigctl -m 2 -r localhost:4532

# Execute single command
rigctl -m 2 -r localhost:4532 f

# Set frequency
rigctl -m 2 -r localhost:4532 F 14230000

# Get mode
rigctl -m 2 -r localhost:4532 m
```

## Testing

### Manual Testing

1. **Start the test server** (from `Tools/SwiftRigControlTools`):
   ```bash
   .build/debug/RigctldEmulator -r DUMMY -p 4532
   ```

2. **Connect with netcat:**
   ```bash
   nc localhost 4532
   ```

3. **Try commands:**
   ```
   f                    # Get frequency
   F 14230000          # Set frequency
   m                    # Get mode
   M USB 2400          # Set mode
   \set_ext_response 1  # Enable extended responses
   \get_freq            # Get frequency (extended)
   q                    # Quit
   ```

### Automated Testing

```bash
# Create test script
cat > test_rigctld.sh << 'EOF'
#!/bin/bash
echo "f" | nc localhost 4532           # Test get frequency
echo "F 14230000" | nc localhost 4532  # Test set frequency
echo "m" | nc localhost 4532           # Test get mode
echo "M USB 2400" | nc localhost 4532  # Test set mode
EOF

chmod +x test_rigctld.sh
./test_rigctld.sh
```

### Unit Testing

```swift
import Testing
@testable import RigControl

@Suite struct RigctldProtocolExamples {
    @Test func commandParsing() throws {
        let parser = RigctldCommandParser()

        // Test frequency commands
        #expect(try parser.parse("F 14230000") == .setFrequency(hz: 14230000))
        #expect(try parser.parse("f") == .getFrequency)

        // Test long commands
        #expect(try parser.parse("\\set_freq 14230000") == .setFrequency(hz: 14230000))
    }

    @Test func responseFormatting() {
        // Test default protocol
        let freq = RigctldResponse.frequency(14230000)
        #expect(freq.formatDefault() == "14230000\n")

        // Test extended protocol
        let mode = RigctldResponse.mode("USB", passband: 2400, command: .getMode)
        let extended = mode.formatExtended()
        #expect(extended.contains("get_mode:"))
        #expect(extended.contains("RPRT 0"))
    }
}
```

## Troubleshooting

### Server Won't Start

**Error: "Cannot bind to port 4532"**

- Port may already be in use by another rigctld instance
- Check with: `lsof -i :4532`
- Kill existing process or use different port: `.build/debug/RigctldEmulator -p 4533`

### No Response from Server

- Verify server is running: `nc -zv localhost 4532`
- Check firewall settings
- Try connecting with verbose netcat: `nc -v localhost 4532`

### Commands Return RPRT -5 or RPRT -6

**Timeout (-5) or I/O error (-6)** - Usually means:
- Radio is not connected
- Serial port path is incorrect
- Baud rate mismatch
- Radio is powered off

Check radio connection:
```swift
try await rig.connect()
let freq = try await rig.frequency(vfo: .a, cached: false)
print("Radio is responding: \(freq) Hz")
```

### Commands Return RPRT -11

**Not Available** - The radio doesn't support this operation:
- Check radio capabilities: `\dump_caps`
- Verify feature is available for your radio model

### Extended Responses Not Working

Ensure you've enabled extended mode:
```
\set_ext_response 1
```

This setting is per-connection and resets when disconnecting.

## Performance Considerations

### Multiple Clients

The server supports multiple simultaneous connections. Each client:
- Has its own command parser and response formatter
- Maintains independent extended/default protocol mode
- Shares the same RigController instance (thread-safe via actors)

At most `maxClients` clients are served at once (default 32, the same as
Hamlib `rigctld -N`). A connection that arrives at the limit is closed
straight away; connected clients are not affected.

```swift
let server = RigControlServer(rigController: rig, maxClients: 4)
```

### Latency

Typical command latency depends on:
- Network latency (< 1ms on localhost, varies on network)
- Radio communication speed (20-100ms for Icom CI-V at 19200 baud)
- Command complexity

### Throughput

The server can handle:
- 100+ commands/second on localhost
- Limited primarily by radio communication speed
- CI-V protocol: ~10-50 commands/second depending on baud rate

## Advanced Usage

### Custom Radio Models

```swift
// Define custom radio (see ADDING_RADIOS.md)
let customRadio = RadioDefinition(
    manufacturer: .icom,
    model: "Custom Radio",
    defaultBaudRate: 115200,
    capabilities: customCapabilities(),
    protocolFactory: { transport in createCustomProtocol(transport) }
)

let rig = try RigController(
    radio: customRadio,
    connection: .serial(path: "/dev/cu.custom", baudRate: 115200)
)

let server = RigControlServer(rigController: rig)
try await server.start()
```

### Multiple Radios

Run separate servers for multiple radios:

```swift
// Radio 1
let rig1 = try RigController(
    radio: RadioDefinition.Icom.ic7600(),
    connection: .serial(path: "/dev/cu.IC7600", baudRate: 19200)
)
let server1 = RigControlServer(rigController: rig1)
try await server1.start(port: 4532)

// Radio 2
let rig2 = try RigController(
    radio: RadioDefinition.Icom.ic9700(),
    connection: .serial(path: "/dev/cu.IC9700", baudRate: 115200)
)
let server2 = RigControlServer(rigController: rig2)
try await server2.start(port: 4533)
```

### Integration with Web Services

```swift
import Vapor

func routes(_ app: Application) throws {
    // Start rigctld server
    let server = RigControlServer(rigController: globalRig)
    try await server.start()

    // HTTP endpoint for frequency
    app.get("frequency") { req async throws -> String in
        let freq = try await globalRig.frequency(vfo: .a, cached: false)
        return "\(freq)"
    }
}
```

## References

- [Hamlib rigctld Documentation](https://github.com/Hamlib/Hamlib/wiki/rigctld)
- [SwiftRigControl API Documentation](../README.md)
- [Bridge parity evidence](BRIDGE_PARITY_2026-12-22.md)
- [Contributing Guidelines](../CONTRIBUTING.md)

## Support

For issues, questions, or contributions:
- GitHub Issues: https://github.com/jjones9527/SwiftRigControl/issues

## License

SwiftRigControl is available under the GNU Lesser General Public License v3.0 or later. See [COPYING.LESSER](../COPYING.LESSER).
