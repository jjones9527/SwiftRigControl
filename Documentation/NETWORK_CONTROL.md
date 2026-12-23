# Network Control (rigctld Protocol)

SwiftRigControl provides a rigctld-compatible server for its implemented radio operations over TCP/IP networks. Command availability depends on the model, direction and transport; the catalog-wide parity work is ongoing.

Unreleased receiver-setting commands include tuning steps (`N/n`), repeater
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
> clock. Raw CAT bytes (`w`/`W`) are refused unless the app passes
> `allowsRawCommands: true`; once enabled, any client can send the radio
> anything (see [Raw Commands](#raw-commands)).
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
let rig = RigController(
    radio: RadioDefinition.icomIC7600(),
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

SwiftRigControl includes a ready-to-use test tool:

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
.build/debug/RigctldEmulator -p 4533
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

Replies follow Hamlib rigctld byte for byte (verified against Hamlib
`49d0aeb`; see [bridge parity](BRIDGE_PARITY_2026-12-02.md)).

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

A line that fails to parse still gets the extended header when it carried a
prefix (`+F abc` answers `set_freq: abc`, then `RPRT -1`), as rigctld does.

`H` (`\set_channel`) reads its channel fields from the following lines. In
extended mode the header comes first and each field is prompted for
(`Bank Num: `, `Freq: `, ...), as in Hamlib's `rigctl_prepare_channel`;
in default mode nothing is printed until the final `RPRT`. The first value
that does not parse ends the command with `RPRT -1`.

A client that stops reading replies is disconnected once a reply has waited
2 seconds to be sent (`RigControlServer.clientSendTimeout`, Hamlib's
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

**Supported Modes:** LSB, USB, CW, CWR, AM, FM, FMN, WFM, RTTY, RTTYR, PKTLSB (DATA-LSB), PKTUSB (DATA-USB), PKTFM (DATA-FM)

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

**VFO Names:** VFOA, VFOB, MAIN, SUB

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
  - Values: 0=OFF, 1-255=enabled with level
  - Level control available on IC-9700, IC-7100, IC-705
  - IC-7600, IC-7300, IC-7610 support on/off only (level ignored)

- **NR**: Noise Reduction (continuous noise suppression)
  - Values: 0=OFF, 1-255=enabled with level
  - Level control available on all modern Icom radios

- **IF**: IF (Intermediate Frequency) Filter selection
  - Values: 1=FIL1 (wide), 2=FIL2 (medium), 3=FIL3 (narrow)
  - Available on IC-7600, IC-7300, IC-7610, IC-9700, and other modern radios
  - Each mode has independent filter settings

**Examples:**
```
l AGC               # Get current AGC: 2 means FAST
L AGC 2             # Set fast AGC
L AGC 5             # Set medium AGC, if supported
\get_level AGC      # Get AGC (long form)

l NB                # Get NB state: 0 (off) or 1-255 (level)
L NB 0              # Disable noise blanker
L NB 5              # Enable NB with level 5
\set_level NB 10    # Enable NB with level 10 (long form)

l NR                # Get NR state: 0 (off) or 1-255 (level)
L NR 0              # Disable noise reduction
L NR 8              # Enable NR with level 8
\set_level NR 15    # Enable NR with level 15 (long form)

l IF                # Get IF filter: 1, 2, or 3
L IF 1              # Select FIL1 (wide filter)
L IF 2              # Select FIL2 (medium filter)
L IF 3              # Select FIL3 (narrow filter for weak signals)
\set_level IF 3     # Select narrow filter (long form)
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
and returns an error before I/O. Under `vfo_opt=1`, only A/Main receive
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

### Information Commands

| Command | Short | Long | Parameters | Description |
|---------|-------|------|------------|-------------|
| Dump Caps | N/A | `\dump_caps` | None | Returns radio capabilities |
| Dump State | N/A | `\dump_state` | None | Returns radio state info |
| Check VFO | N/A | `\chk_vfo` | None | Checks if VFO mode is on |
| Set Lock Mode | N/A | `\set_lock_mode` | `<n>` | Sets the server-wide mode lock (shared by all clients, never sent to the radio) |
| Get Lock Mode | N/A | `\get_lock_mode` | None | Returns the mode lock (0 = unlocked). Hamlib clients query it before every mode change |
| Set VFO Option | N/A | `\set_vfo_opt` | `<0|1>` | Turns VFO-argument mode on or off for this connection |
| Get Info | `_` | `\get_info` | None | Radio description |
| Dump Caps | `1` | `\dump_caps` | None | Short form of `\dump_caps` |
| Get VFO Info | N/A | `\get_vfo_info` | `<vfo>` | Frequency, mode, passband, split and satellite mode of one VFO |
| Get VFO List | N/A | `\get_vfo_list` | None | The radio's VFO names |
| Get Modes | N/A | `\get_modes` | None | Supported modes, then each mode's Normal/Narrow/Wide passband |
| Mode Bandwidths | N/A | `\get_mode_bandwidths` | `<mode>` | Normal/Narrow/Wide passband of one mode |
| Client Version | N/A | `\client_version` | `<text>` | Accepted and ignored |
| Transceive | `A` / `a` | `\set_trn` / `\get_trn` | — | Deprecated in Hamlib; answers `RPRT -18` |

Other Hamlib commands the bridge does not implement (for example DTMF,
voice memory, streaming, password) are recognised and answered `RPRT -11`.

### Raw Commands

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
    public init(rigController: RigController, maxClients: Int = 32,
                vfoMode: Bool = false, listenAddress: String? = nil,
                allowsRawCommands: Bool = false)

    /// "127.0.0.1": only apps on this Mac can connect
    public static let loopbackAddress: String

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

The server returns standard rigctld return codes in extended mode:

| Code | Name | Description |
|------|------|-------------|
| 0 | OK | Command succeeded |
| -1 | INVALID_PARAM | Invalid parameter |
| -2 | INVALID_CONFIG | Invalid configuration |
| -3 | OUT_OF_MEMORY | Out of memory |
| -4 | NOT_IMPLEMENTED | Feature not implemented |
| -5 | COMMUNICATION_ERROR | Radio communication error |
| -6 | TIMEOUT | Operation timed out |
| -7 | IO_ERROR | I/O error |
| -8 | INTERNAL_ERROR | Internal server error |
| -9 | PROTOCOL_ERROR | Protocol error |
| -10 | REJECTED | Command rejected by radio |
| -11 | ARGUMENT_ERROR | Argument error |
| -12 | NOT_SUPPORTED | Operation not supported |
| -13 | VFO_NOT_TARGETABLE | VFO cannot be targeted |
| -14 | ERROR | Generic error |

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
print(response)  # get_mode: USB 2400\nRPRT 0\n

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

1. **Start the test server:**
   ```bash
   .build/debug/RigctldEmulator -p 4532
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
import XCTest
@testable import RigControl

final class RigctldProtocolTests: XCTestCase {
    func testCommandParsing() async throws {
        let parser = RigctldCommandParser()

        // Test frequency commands
        let setFreq = try parser.parse("F 14230000")
        XCTAssertEqual(setFreq, .setFrequency(hz: 14230000))

        let getFreq = try parser.parse("f")
        XCTAssertEqual(getFreq, .getFrequency)

        // Test long commands
        let longFreq = try parser.parse("\\set_freq 14230000")
        XCTAssertEqual(longFreq, .setFrequency(hz: 14230000))
    }

    func testResponseFormatting() {
        // Test default protocol
        let freq = RigctldResponse.frequency(14230000)
        XCTAssertEqual(freq.formatDefault(), "14230000\n")

        // Test extended protocol
        let mode = RigctldResponse.mode("USB", passband: 2400,
                                       command: .getMode)
        let extended = mode.formatExtended()
        XCTAssertTrue(extended.contains("get_mode:"))
        XCTAssertTrue(extended.contains("RPRT 0"))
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

### Commands Return RPRT -5

**Communication Error** - Usually means:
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

### Commands Return RPRT -12

**Not Supported** - The radio doesn't support this operation:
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
// Define custom radio
let customRadio = RadioDefinition(
    name: "Custom Radio",
    manufacturer: "Custom",
    protocol: createCustomProtocol(),
    capabilities: customCapabilities()
)

let rig = RigController(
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
let rig1 = RigController(
    radio: RadioDefinition.icomIC7600(),
    connection: .serial(path: "/dev/cu.IC7600", baudRate: 19200)
)
let server1 = RigControlServer(rigController: rig1)
try await server1.start(port: 4532)

// Radio 2
let rig2 = RigController(
    radio: RadioDefinition.icomIC9700(),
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
- [Icom CI-V Protocol](../ICOM_PROTOCOL.md)
- [Contributing Guidelines](../CONTRIBUTING.md)

## Support

For issues, questions, or contributions:
- GitHub Issues: https://github.com/your-repo/SwiftRigControl/issues
- Discussions: https://github.com/your-repo/SwiftRigControl/discussions

## License

SwiftRigControl is available under the GNU Lesser General Public License v3.0 or later. See [COPYING.LESSER](../COPYING.LESSER).
