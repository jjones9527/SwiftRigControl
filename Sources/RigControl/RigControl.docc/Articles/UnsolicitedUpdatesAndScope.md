# Unsolicited updates and the spectrum scope

Read what an Icom radio sends on its own: front-panel changes between
your commands, and spectrum-scope sweeps.

## Overview

With CI-V transceive on, an Icom radio reports frequency, mode and PTT
changes as they happen, and a radio with a scope can stream its sweeps.
Both arrive on the same port as command replies. The library always
decodes the reports that arrive while a command is waiting for its reply;
two opt-in calls add a background reader that also reads between
commands:

- ``RigController/startUnsolicitedUpdates()`` publishes the reports on
  ``RigController/events``.
- ``RigController/startSpectrumScope()`` turns the radio's scope data on
  and returns an `AsyncStream` of ``ScopeFrame`` sweeps.

There is one reader however many of these are running. It takes turns
with your commands: it never queues ahead of one, and a command or unkey
that arrives while it is reading waits for that read only, at most 20 ms.

This is the counterpart of Hamlib's `async` option.

### Front-panel changes

The library does not change the radio's settings for you. Turn CI-V
transceive on if the radio's menu has it off:

```swift
try await rig.setFunction(.civTransceive, enabled: true)
try await rig.startUnsolicitedUpdates()

Task {
    for await event in rig.events {
        switch event {
        case .frequencyChanged(_, let hz): dial.frequency = hz
        case .modeChanged(_, let mode): dial.mode = mode
        default: break
        }
    }
}
```

The radio's reports carry no VFO. The events name the VFO last selected
through the controller, and the controller drops its cached frequency
and mode so the next read asks the radio.

### Spectrum scope

```swift
let sweeps = try await rig.startSpectrumScope()
Task {
    for await sweep in sweeps where sweep.receiver == .main {
        // sweep.amplitudes runs from sweep.lowEdgeHz to sweep.highEdgeHz,
        // each value 0...sweep.maxAmplitude.
        waterfall.add(sweep)
    }
}
// ...
try await rig.stopSpectrumScope()
```

Each ``ScopeFrame`` is one whole sweep. Over USB the radio splits a sweep
into a header and ten or more pieces; over LAN it sends one piece. The
library reassembles them and drops a sweep with a piece missing. The
library ships no rendering.

Stopping, cancelling the task that reads the stream, or disconnecting
turns the radio's scope data output off. The scope display itself stays
on.

### IC-9700 over USB needs 115200 baud

Scope data over the IC-9700's USB port needs the radio's CI-V USB baud
rate at 115200 and its "CI-V USB Port" setting at "Unlink from [REMOTE]",
with the serial port opened at 115200. At 19200 the radio refuses
`27 11 01` (data output on) with a NAK, and
``RigController/startSpectrumScope()`` throws
``RigError/commandFailed(_:)``. The IC-9700 definition defaults to
19200, the radio's factory setting, so pass the rate:

```swift
let rig = try RigController(
    radio: .Icom.ic9700(),
    connection: .serial(path: "/dev/cu.usbmodem14201", baudRate: 115_200))
```

Even at 115200, USB is much slower than LAN. Measured on the bench
IC-9700 on 2026-12-25:

| Link | Sweeps per second |
| --- | --- |
| USB at 115200 (11 pieces a sweep, about 240 ms on the wire) | 4.1 |
| LAN | 29.5 |

For a live waterfall on an IC-9700, use the LAN connection.

### Supported radios

| Feature | Radios |
| --- | --- |
| Unsolicited updates | Icom CI-V radios |
| Spectrum scope | IC-705, IC-7300, IC-7300MK2, IC-7610, IC-7760, IC-7850/7851, IC-905, IC-9700, IC-R8600 |

Other radios throw ``RigError/unsupportedOperation(_:)``.

On the IC-7100 and IC-705 the library clears the port before every
command, because those radios send their reports on the same USB port as
command replies. While the background reader runs it stops clearing the
port, which would throw the reports away, as Hamlib does with `async` on.
Hamlib itself offers no `async` on the IC-7100; here it works as on the
other radios, but it has not been tried on a real IC-7100. With CI-V
transceive on, an IC-7100 floods reports while the dial turns, and some
commands meet a collision on the bus; the library sends those again, up
to three times.

Both features were run on the bench IC-9700, over USB and LAN, on
2026-12-25; on the other radios they are mock-tested only.

## Topics

### Unsolicited updates

- ``RigController/startUnsolicitedUpdates()``
- ``RigController/stopUnsolicitedUpdates()``
- ``RigController/isListeningForUnsolicitedUpdates``

### Spectrum scope

- ``RigController/startSpectrumScope()``
- ``RigController/stopSpectrumScope()``
- ``RigController/isStreamingSpectrumScope``
- ``ScopeFrame``
