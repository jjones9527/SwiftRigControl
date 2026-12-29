# Controlling a radio

Connect, tune, key, and read back a radio through ``RigController``.

## Overview

All radio control goes through the ``RigController`` actor. You give it a
``RadioDefinition`` (see <doc:RadioCatalog>) and a ``ConnectionType``, call
`connect()`, and then call the feature methods. A radio that lacks a
feature throws ``RigError/unsupportedOperation(_:)`` rather than silently
doing nothing; check ``RigCapabilities`` first if you want to grey out UI.

### Connecting

```swift
let rig = try RigController(
    radio: .Icom.ic9700(),
    connection: .serial(path: "/dev/cu.IC9700", baudRate: 115200)
)
try await rig.connect()
print("Connected to: \(await rig.radioName)")   // "Icom IC-9700"
// ...
await rig.disconnect()
```

The connection kinds:

```swift
.serial(path: "/dev/cu.IC9700", baudRate: nil)   // radio's default baud rate
.serial(path: "/dev/cu.IC7300", baudRate: 115200) // explicit baud rate
.tcp(host: "192.168.1.50", port: 4992)           // Flex SmartSDR, or a remote rigctld
.mock                                             // scripted transport for tests
```

`RigController(radio:transport:)` takes a transport you build yourself
instead, for example `IcomLANTransport` for an Icom radio over the network.
`isConnected` reports the connection state; for change notifications use the
event stream (<doc:ReactiveState>).

### Frequency, mode, and VFO

```swift
try await rig.setFrequency(14_230_000, vfo: .a)
try await rig.setFrequency(145_800_000, vfo: .main)  // dual-receiver radios
try await rig.setMode(.dataUSB, vfo: .a)             // FT8, RTTY, ...
try await rig.selectVFO(.b)

let hz = try await rig.frequency()
let mode = try await rig.mode()                      // reads VFO A by default
```

Reads take `cached: Bool = true`; a cached value is reused for 500 ms. Call
`invalidateCache()` after the operator turns a knob on the front panel, or pass
`cached: false`:

```swift
await rig.invalidateCache()
let fresh = try await rig.frequency(cached: false)
```

`configure(frequency:mode:vfo:power:)` sets several parameters in one call;
each argument is optional:

```swift
try await rig.configure(frequency: 14_074_000, mode: .dataUSB, power: 50)
try await rig.configure(frequency: 7_074_000)   // change band only
```

### PTT, power, and split

```swift
try await rig.setPTT(true)    // transmit
try await rig.setPTT(false)   // receive
let transmitting = try await rig.isPTTEnabled()
```

Power is in the unit given by `capabilities.powerUnits`: percent of rated
output on Icom and Xiegu radios, watts everywhere else.

```swift
let caps = await rig.capabilities
if caps.powerControl {
    switch caps.powerUnits {
    case .percentage:     try await rig.setPower(50)       // 50 % (5 W on an IC-705)
    case .watts(let max): try await rig.setPower(max / 2)  // watts
    }
}
let level = try await rig.power()   // same unit as setPower
```

```swift
if caps.hasSplit {
    try await rig.setSplit(true)
    let splitOn = try await rig.isSplitEnabled()
}
```

### Level controls

AF gain, RF gain and squelch take 0–255. Preamp takes 0 (off), 1 or 2. The
attenuator takes dB, and the valid steps depend on the radio (Elecraft K2:
0/10/20 dB; K3/K4, Yaesu, Kenwood: 0/6/12/18 dB). Each setter has a matching
reader (`afGain()`, `rfGain()`, `squelch()`, `preamp()`, `attenuator()`).

```swift
try await rig.setAFGain(128)     // about half volume
try await rig.setRFGain(200)
try await rig.setSquelch(0)      // open
try await rig.setPreamp(1)       // preamp 1
try await rig.setAttenuator(6)   // 6 dB
```

Remote power on and off, on radios that support it:

```swift
try await rig.setPowerState(false)       // standby
let isOn = try await rig.getPowerState()
```

DSP controls (AGC, noise blanker, noise reduction, IF filter) are covered in
the ``AGCSpeed``, ``NoiseBlanker``, ``NoiseReduction`` and ``IFFilter``
pages; RIT and XIT in ``RITXITState``; the S-meter in ``SignalStrength``.

### Capabilities and band checks

``RigCapabilities`` describes what the connected radio can do, and validates
frequencies against its ranges and its ITU region's amateur bands:

```swift
let caps = await rig.capabilities
print("Max power: \(caps.maxPower) W, dual receiver: \(caps.hasDualReceiver)")

if caps.isFrequencyValid(14_230_000) && caps.canTransmit(on: 14_230_000) {
    try await rig.setFrequency(14_230_000)
}
let modes = caps.supportedModes(for: 14_230_000)   // e.g. [.usb, .cw, .rtty, .dataUSB]
let band = caps.amateurBandName(for: 14_230_000)   // "20m" in the radio's region
```

Band plans differ by ITU region (``AmateurRadioRegion``: `.region1` Europe,
Africa and the Middle East; `.region2` the Americas, the default; `.region3`
Asia-Pacific). Each region has a band table you can query directly:

```swift
if let band = Region2AmateurBand.band(for: 14_200_000) {
    print(band.displayName)      // "20m"
    print(band.frequencyRange)
    print(band.commonModes)
}
```

### Handling errors

Every operation throws ``RigError``. The cases you will meet most often:

| Case | Meaning |
|---|---|
| `notConnected` | Call `connect()` first. |
| `timeout` | No reply: check cable, baud rate, and the radio's CAT settings. |
| `commandFailed(_:)` | The radio rejected the command (for example an Icom NAK). |
| `invalidResponse` | The radio sent something the protocol could not parse. |
| `serialPortError(_:)` | The port could not be opened, read, or written. |
| `busy` | The radio cannot take the command right now. |
| `unsupportedOperation(_:)` | This radio does not have the feature. |
| `invalidParameter(_:)` | A value is out of range for this radio. |
| `frequencyOutOfRange(_:model:)` | Outside the radio's tuning range. |
| `transmitNotAllowed(_:reason:)` | Transmit refused on that frequency. |
| `modeNotSupported(_:frequency:)` | Mode not available at that frequency. |

```swift
do {
    try await rig.setFrequency(14_230_000, vfo: .a)
} catch RigError.notConnected {
    print("Not connected - call connect() first")
} catch RigError.timeout {
    print("Radio didn't respond - check connection")
} catch RigError.frequencyOutOfRange(let hz, let model) {
    print("\(hz) Hz is outside the \(model) range")
} catch {
    print("Unexpected error: \(error)")
}
```

## See Also

- <doc:RadioCatalog>
- <doc:ReactiveState>
- <doc:MemoryChannels>
- <doc:TraitProtocols>
