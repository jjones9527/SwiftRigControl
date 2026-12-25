# Icom LAN (network) control: design (Milestone 7)

Status: **proposed, 2026-12-07; decisions 2 and 3 confirmed by the owner the same day.** No code yet. This is the design doc the plan
requires before any Milestone 7 implementation. Decisions needing the owner
are in "Decisions to confirm".

Measured against Hamlib upstream `bdd8272` (`rigs/icom/icom_network.c`,
`network_proto.[ch]`, `network_seqbuf.[ch]`, `network_session.[ch]`,
`network_conf.[ch]`, `ic*net.c`, `ICOM.md`, and the mock radio in
`test/icom_network_mock.c`). Line numbers drift; the revision is the record.

## Goal and scope

Control a LAN-capable Icom radio over its built-in network server, with CAT
(CI-V) only, through the same `IcomCIVProtocol` that drives serial and USB.

| In scope (Milestone 7) | Out of scope (later, or never) |
| --- | --- |
| Login, token, capability exchange, CI-V stream | Audio RX/TX streaming, I/Q (Phase 6 differentiator) |
| All six Hamlib network models: IC-705, IC-7300MK2, IC-7610, IC-7760, IC-905, IC-9700 | RS-BA1 PC-server mode with several radios (selection by index/name is kept; nothing else) |
| Retransmit, duplicate and reorder handling on the CI-V and control sockets | Opus and ADPCM codecs |
| Session-loss detection and optional auto-reconnect | Scope/waterfall over LAN (needs the scope parser first) |
| A fake-radio test server and a Hamlib differential | rigctld network-model numbers (3095-3100) in the bridge |

Hamlib's whole backend is about 7.5k lines of C, much of it audio, I/Q,
stream plumbing and `net_*` configuration that this milestone does not port.
The CAT path is the handshake, the keepalive loops, sequence tracking and the
CI-V tunnel (`network_session.c` stages and `civ_*` functions).

## What the protocol is (from Hamlib, not a spec)

Three UDP sockets, all opened to the control port (default 50001); the radio
then assigns the other two:

| Socket | Port | Carries |
| --- | --- | --- |
| Control | 50001 | probe/ready, login, token, capabilities, connection info, status, pings, disconnect |
| CI-V | 50002 (assigned) | complete CI-V frames `FE FE ... FD`, one per packet |
| Audio | 50003 (assigned) | audio and I/Q; needed in the handshake even for CAT |

Handshake (`icom_network_session_handshake`):

```
control: PROBE -> PRESENT, READY <-> READY          (retry x20, 500 ms each)
control: login request -> login response (token)    (0xfeffffff = bad credentials)
control: token CREATE -> capabilities (radio list)  (select by index or name)
open local CI-V + audio sockets (their ports go in the next request)
control: connection info -> status (radio-assigned CI-V and audio ports)
CI-V socket: connect to assigned port, PROBE/READY, open-stream packet
start keepalive loops; drain stale CI-V frames for up to 250 ms
```

Wire facts we will rely on, each cited to Hamlib in the code that uses it:

- Header is 16 bytes: length le32, type le16, sequence le16, local id be32,
  remote id be32. Inner payload fields are big-endian. The protocol mixes
  endianness inside one packet, so the codec addresses bytes by offset, as
  `network_proto.h` does, not by overlaying a struct.
- CI-V packet: 0x15-byte header, `0xc1` to the radio, payload length le16, a
  separate big-endian send sequence at 0x13, then the whole CI-V frame.
- Credentials are obfuscated with a fixed substitution table
  (`icom_network_passcode_encode`), 16 bytes each. This is not security; the
  table is part of the protocol and must be reproduced bit for bit.
- Sequence numbers: the radio numbers its tracked packets from 0, idles
  included. Pings use a separate untracked counter.
- Retransmit request: one missing sequence rides in the header sequence field
  (type 0x0001, length 0x10); several are a list of `le16, le16` pairs.
- `radio_civ_addr` comes from the capabilities entry (offset 0x52) and is
  what echo detection compares against.

## Architecture

New code lives under `Sources/RigControl/Transport/IcomLAN/`, in four files
along the same seams Hamlib uses, each under the 500-line cap:

| File | Responsibility | Concurrency |
| --- | --- | --- |
| `IcomLANPacket.swift` | Pure encode/decode: header, control, ping, login, token, capabilities, connection info, status, CI-V, open/close, retransmit; passcode encoding; packet classification by (length, type, socket role) | value types, `Sendable`, no I/O |
| `IcomLANSequencing.swift` | `TransmitReplayBuffer` (256 entries, 10 s purge) and `ReceiveGapTracker` (missing set, 4 retries, flush at 50, restart detection) | value types, no clock of their own: callers pass `now` |
| `IcomLANSession.swift` | Three UDP connections, the handshake stages, keepalive and retransmit loops, liveness, teardown, reconnect | `actor` |
| `IcomLANTransport.swift` | `SerialTransport` adapter: `write` sends a CI-V packet, `readUntil(0xFD)` returns the next queued frame | `actor` |

`IcomCIVProtocol` is not changed for the happy path. The transport hands it
exactly what a serial port would: one complete frame per `readUntil`.

### The CI-V seam

- `write(Data)` wraps the bytes in a CI-V packet (one frame per write; the
  protocol already writes whole frames) and sends it tracked.
- Received CI-V packets become frames in an `AsyncStream`-fed queue.
  `readUntil(terminator: 0xFD, timeout:)` pops the next frame;
  `read(timeout:)` and `readExact` fall back to the default accumulation.
- Echo: the radio echoes our frames back addressed to itself
  (`frame[2] == radioAddr`). Hamlib drops those in the session and sets
  `serial_USB_echo_off` (`icom_network.c:234`). We drop them in the transport.
  `receiveFrame()` already tolerates a missing echo, so command sets with
  `echoesCommands == true` (IC-7100-style) need no change.
- Repair a dropped second preamble byte (`FE x ...` becomes `FE FE x ...`),
  as `icom_network_session_civ_handle_frame` does.
- `flush()` discards queued frames. `connect()` drains stale frames after the
  stream opens (stale NAKs from a previous client would be taken as the
  reply to the first command).
- Unsolicited transceive frames are not special-cased here: they are queued
  like any other and `IcomCIVProtocol.receiveFrame` already routes them
  through `asyncFrameHandler`.
- `setDTR` and `setRTS` are no-ops, as for `TCPSerialTransport`.

### Public API

Add, do not change:

```swift
public struct IcomLANConfiguration: Sendable {
    public var host: String
    public var controlPort: UInt16        // 50001
    public var username: String           // at most 16 UTF-8 bytes
    public var password: String           // at most 16 UTF-8 bytes
    public var radioSelection: RadioSelection  // .byModelName (default) / .index(Int) / .name(String)
    public var livenessTimeout: Duration? // nil = never; else >= 1 s; default 5 s
    public var autoReconnect: Bool        // default false
}

public actor IcomLANTransport: SerialTransport { public init(configuration:, expectedRadioName:, civAddress:) }

extension RigController {
    public init(radio: RadioDefinition, transport: any SerialTransport) throws
}
```

`ConnectionType` is **not** extended. A new case on a public non-frozen enum
breaks every consumer's exhaustive `switch`, which the versioning policy
reserves for a major release. A new `init(radio:transport:)` is additive and
also gives apps a clean injection point for tests. (See decision 2.)

Usage, to go in DocC:

```swift
let lan = IcomLANConfiguration(host: "192.168.1.50", username: "user", password: "secret")
let transport = IcomLANTransport(configuration: lan, for: .ic9700())
let rig = try RigController(radio: .Icom.ic9700(), transport: transport)
try await rig.connect()
```

**As built (7b):** these are a separate public `IcomLANError` rather than new
`RigError` cases, because adding cases to `RigError` breaks every client's
exhaustive `switch`; a plain timeout on an open session still surfaces as
`RigError.timeout`. The cases below are the ones proposed: `.authenticationFailed` (`0xfeffffff`),
`.loginRejected(code: UInt32)`, `.sessionLost(reason)` where reason is
`peerDisconnected`, `linkTimeout`, `socketError`. Everything else maps to
`.timeout`, `.invalidResponse` (malformed capabilities) and
`.invalidParameter` (radio not advertised, credentials too long). Credentials
never appear in any error string or log line.

### Radio identity and catalog

LAN is a connection, not a different radio. The catalog keeps one entry per
radio and the six existing definitions are reused. Hamlib's six extra model
numbers (3095-3100) exist only because its model registry has no notion of
transport; we do not copy that.

What is per-radio is the name the server advertises (`radio_name`), used as
the default selector and as a cross-check (`ic*net.c`): IC-705, IC-7300MK2,
IC-7610, IC-7760, IC-905, IC-9700. We store it beside `defaultCIVAddress` in
`IcomRadioModel`.

The advertised CI-V address (capabilities offset 0x52) is compared with
`definition.civAddress`. If they differ the transport throws with both values
in the message, because commands sent to the wrong address would otherwise
just time out. (Hamlib uses the advertised value silently; where the user
changed the radio's address that is friendlier, so decision 5 asks which.)

## Reliability behaviour to port

| Behaviour | Hamlib value | Source |
| --- | --- | --- |
| Handshake exchange retries | 20 x 500 ms | `icom_network_session_exchange` |
| Idle packet (all sockets) | every 100 ms | `ICOM_NETWORK_SESSION_IDLE_MS` |
| Ping (control and CI-V) | every 500 ms | `ICOM_NETWORK_SESSION_PING_MS` |
| Token renew | every 60 s | `ICOM_NETWORK_SESSION_TOKEN_RENEW_MS` |
| Transmit replay buffer | 256 entries, purge at 10 s | `network_seqbuf.h`, `PURGE_MS` |
| Retransmit request | every 100 ms, 4 tries per sequence | `RETRANSMIT_MS`, `RETRANSMIT_MAX` |
| Gap flush/resync | 50 missing, or a jump past the window, or 4 stragglers in a row | `MISSING_FLUSH`, `RESTART_RUN` |
| Duplicate CI-V frame | delivered once | `icom_network_session_civ_thread` |
| Liveness | 5 s default, each socket judged separately, 0 = never, else >= 1 s | `network_proto.h` |
| Teardown order | CI-V close, token remove, 300 ms grace, disconnect each socket | `icom_network_session_teardown` |
| Failed connect | send token remove and disconnect, or the radio refuses retries for ~20 s | `abort_connect` |
| Auto-reconnect | 1, 2, 4, 8, 16, then 30 s, forever | `reconnect_thread` |

Timers are injectable (`IcomLANTiming`) so tests shorten them; a full virtual clock was not built because the fake radio speaks real loopback UDP. Keepalive
and retransmit loops are child `Task`s of the session actor, cancelled on
teardown. Sockets: a plain UDP socket per attempt, `connect()`ed, `SO_NOSIGPIPE` set, one reader
thread per socket with a 100 ms receive guard, no `select` (changed 2026-12-25; it was an
`NWConnection`).

A lost session fails calls fast with `.sessionLost` once detected. Hamlib
deliberately keeps returning timeouts "so a false positive cannot break
control of a working radio"; we follow that for `autoReconnect == false` and
fail fast only when the radio sent a disconnect (decision 6).

## Test strategy

Acceptance bar from the plan: a UDP fixture server that replays Hamlib's
session, sequence and retransmit behaviour, plus a differential.

1. **Codec vectors.** Byte-exact packets for every builder, lifted from what
   Hamlib's `test/test_icom_network_proto.c` asserts, plus the passcode table
   for a spread of inputs. Swift Testing, `UnitTests/`.
2. **Sequencing.** Port the cases in `test_icom_network_seqbuf.c`: gaps,
   wrap at 65535, late recovery, duplicates, restart, flush.
3. **Fake radio.** `FakeIcomRadio` in `Tests/RigControlTests/Support/`, a
   Network-framework UDP server on 127.0.0.1 ephemeral ports. It answers the
   handshake, serves CI-V by echoing then replying from a small scripted
   radio state, and exposes knobs for: dropped/duplicated/reordered/delayed
   packets, a retransmit request, a stale NAK at stream open, a wrong
   password, an unadvertised radio name, a disconnect, silence, a restarted
   sequence. This mirrors `icom_network_mock.c` (904 lines).
4. **Session and transport tests** in `ProtocolTests/`: full connect, set and
   get frequency through `RigController` for each of the six radios, then the
   loss, liveness, reconnect and teardown paths in virtual time.
5. **Differential.** `Scripts/hamlib-icom-lan-diff.py` runs
   `rigctl -m 3096 -r 127.0.0.1 -C net_control_port=...` and our client
   against the same fake server (the same pattern as
   `hamlib-smartsdr-diff.py`) and compares the packets each side puts on the
   wire after the first 16-byte header, masking ids, sequences and timestamps.
   **Prerequisite:** the current reference build is `91e7b97` and has no
   network models (`rigctl -l` lists no 3095-3100). The reference must be
   rebuilt at `bdd8272` first. The Python fake needs the same state machine
   as the Swift one; to avoid maintaining two, the Swift fake gets a small
   CLI (`IcomLANFakeRadio` in the tools package) and both sides use it.
6. **Hardware.** The IC-9700 is the one LAN-capable radio available. A live
   check is opportunistic, per the plan; it does not gate the milestone.
   Status stays "definition-only" for LAN until one has been run.

## Slices

One vertical slice at a time, suite green and zero warnings per commit.

| Slice | Content | Done when |
| --- | --- | --- |
| 7a | `IcomLANPacket` + `IcomLANSequencing`, vectors and seqbuf tests | codec round-trips every vector; no sockets yet |
| 7b | Fake radio, session handshake, `IcomLANTransport`, `RigController(radio:transport:)`, `IcomLANError` (instead of `RigError` additions) | frequency round-trip through the fake for IC-9700 (done; mode/PTT go through the same CI-V layer, unchanged) |
| 7c | Retransmit, duplicates, restart, liveness, teardown, auto-reconnect | loss and failure scenarios pass (done; shortened real time against the loopback fake, not a virtual clock, because the sockets are real) |
| 7d | The other five models, name and address cross-checks, `--icom-lan` in `HamlibDiffClient` and `RigctldEmulator`, coverage tool note | six radios pass the same scenario set (done: Hamlib's six models differ only in the advertised name, `ic*net.c` `.radio_name`; the name and CI-V address cross-checks are tested for each) |
| 7e | Rebuild reference at `bdd8272`, differential harness, evidence doc, README/CHANGELOG/status | differential run published; every difference fixed or listed as intentional (done: [evidence](HAMLIB_ICOM_LAN_2026-12-07.md)). The shared simulator is served by an env-gated Swift test (`IcomLANFakeServer`) rather than a tools-package CLI, because the fake uses the library's internal packet codec |

## Risks and unknowns

- **Licence.** Hamlib's network files are LGPL-2.1-or-later (copyright
  Mikael Nousiainen OH3BHX); this library is LGPL-3.0-or-later, which is
  compatible. The Swift code will be a reimplementation from the wire
  format, not a transliteration, but the passcode table and constants are
  taken from Hamlib, so the headers must credit that file and author. Worth a
  line from the owner (decision 3).
- **Handshake needs an audio socket even for CAT.** Connection info carries
  our audio port and `rx_enable`/`tx_enable`. For a first cut we send what
  Hamlib sends (RX on, TX per default config) so the wire stays diffable.
  Whether `rx_enable = 0` works for CAT-only is an IC-9700 question, not
  something Hamlib's source answers (decision 4).
- **Hamlib is IPv4-only** (`inet_pton(AF_INET)` in `stage_reconnect_data_socket`).
  We resolve hostnames through `NWEndpoint` and accept IPv4 literals and
  names; IPv6 is untested because the radios are IPv4.
- **macOS privacy.** A sandboxed or notarised app needs the
  `com.apple.security.network.client` entitlement; macOS 15 and later also
  prompts for Local Network access (`NSLocalNetworkUsageDescription`). Both
  go in the user documentation. The XPC helper path needs the same
  entitlement on the helper.
- **One session per radio.** An open RS-BA1, wfView or WSJT-X session holds
  the radio's slot. A failed connect leaves the radio busy for ~20 s, so the
  teardown paths are tested harder than the happy path.
- **Evidence for six radios, one of them real.** Hamlib itself lists IC-905,
  IC-7760 and IC-7300MK2 as "untested over the network". Our fixtures cannot
  show more than Hamlib knows. The docs and README must say so.
- **Clock and sockets.** (Changed 2026-12-25: a plain UDP socket per attempt, `connect()`ed,
  `SO_NOSIGPIPE` set, one reader thread per socket with a 100 ms receive guard, no `select`; it was
  an `NWConnection`.) Each reader's receive completes off the actor; the receive loops must hop to
  the actor without reordering packets.
  The sequence tracker depends on arrival order, so each socket gets one
  `AsyncStream` and one consumer.

## Decisions to confirm

1. **Scope:** CAT only for Milestone 7, audio and I/Q deferred. (Recommended;
   it matches the plan.)
2. **API shape: decided (owner, 2026-12-07).** Add
   `RigController.init(radio:transport:)` and `IcomLANTransport`; leave
   `ConnectionType` alone.
3. **Licence: decided (owner, 2026-12-07).** The Swift port credits Hamlib's
   OH3BHX files in its headers, under LGPL-3.0-or-later.
4. **Connection-info flags:** mirror Hamlib byte for byte first, and test
   `rx_enable = 0` on the IC-9700 later.
5. **CI-V address mismatch:** throw (recommended) or follow Hamlib and use the
   advertised address.
6. **Session loss with auto-reconnect off:** keep Hamlib's "timeouts only"
   (recommended for parity) or fail fast with `.sessionLost`.
