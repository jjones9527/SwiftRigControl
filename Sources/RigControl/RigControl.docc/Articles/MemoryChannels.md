# Memory channels

Store, read, recall, and clear single memory channels.

## Overview

A ``MemoryChannel`` is the same shape on every radio: number, frequency,
mode and optional name, plus optional fields (split, tones, DCS, duplex
offset, skip, lockout, filter, data mode, power) that each radio stores
only if it can. For whole-bank backup, restore and CSV, see
<doc:MemoryChannelSets>.

```swift
// A simplex channel
try await rig.setMemoryChannel(
    MemoryChannel(number: 1, frequency: 14_230_000, mode: .usb, name: "20m Net"))

// A 2 m repeater: 100 Hz CTCSS, +600 kHz offset
try await rig.setMemoryChannel(
    MemoryChannel(number: 10, frequency: 146_520_000, mode: .fm, name: "2m Call",
                  toneFrequency: 100.0, duplexOffset: 600_000))

// A split DX channel
try await rig.setMemoryChannel(
    MemoryChannel(number: 15, frequency: 14_195_000, mode: .usb, name: "DX Split",
                  splitEnabled: true, txFrequency: 14_225_000))

let stored = try await rig.getMemoryChannel(1)
let count = try await rig.memoryChannelCount()
try await rig.recallMemoryChannel(10, to: .a)
try await rig.storeCurrentToMemory(20, from: .a, name: "Net")
try await rig.clearMemoryChannel(15)
```

`validate(for:)` checks a channel against a radio's capabilities before
any I/O:

```swift
try channel.validate(for: await rig.capabilities)
```

### Channel numbers

Ranges differ by radio; `memoryChannelCount()` reports the count.

| Radio | Channels |
|---|---|
| IC-7300, IC-705 | 0–98 |
| IC-7600 | 0–99 |
| IC-7100, IC-9700 | 1–109 (including special channels) |
| Most Yaesu | 1–99 or 1–117 |
| Most Kenwood | 0–99 or 0–299 |

### Cross tones

``CrossToneMode`` says which direction each tone or code applies to when
transmit and receive differ. The values stay in `toneFrequency` (transmit
tone), `toneSqelchFrequency` (receive tone squelch) and `dcsCode`:

| `CrossToneMode` | Transmit | Receive | Hamlib `channel_t` | CHIRP `CrossMode` |
|---|---|---|---|---|
| `.dcsTransmitOnly` | `dcsCode` | carrier | `dcs_code` | `DTCS->` |
| `.toneToDCS` | `toneFrequency` | `dcsCode` | `ctcss_tone`, `dcs_sql` | `Tone->DTCS` |
| `.dcsToTone` | `dcsCode` | `toneSqelchFrequency` | `dcs_code`, `ctcss_sql` | `DTCS->Tone` |
| `.toneToTone` | `toneFrequency` | `toneSqelchFrequency` | `ctcss_tone`, `ctcss_sql` | `Tone->Tone` |

The IC-9700 `band:` record (its split tone types 6–9) stores them, and the
TH-D74/D75 reads them (Hamlib cross selectors 0–3). Every other
`setMemoryChannel` refuses a channel with a cross tone
(``RigError/unsupportedOperation(_:)``) before any I/O; the Dummy radio keeps
it. `validate(for:)` refuses a cross mode without exactly the values it names
(``RigError/invalidParameter(_:)``).

### Banked Icom records

`getMemoryChannel(_:bank:)` / `setMemoryChannel(_:bank:)` with
`IcomMemoryBank` (A to E) address the IC-7100 (channels 1–109), and
`getMemoryChannel(_:band:)` / `setMemoryChannel(_:band:)` with
`IcomMemoryBand` (144/430/1200) address the IC-9700 (channels 1–107; split
refused). Both are mock-tested only; the read request form
`1A 00 <group> <channel>` is inferred. The rigctld bridge does not use them.

## See Also

- <doc:MemoryChannelSets>
- <doc:ControllingARadio>
