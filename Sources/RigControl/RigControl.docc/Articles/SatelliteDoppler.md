# Satellite Doppler tracking

Turn a range rate from your orbit predictor into receive and transmit dial
frequencies, decide when to retune, and set both VFOs without disturbing
the operator's band selection.

## Overview

A satellite moving at up to 7.5 km/s shifts a 435 MHz downlink by about
±11 kHz and a 145 MHz uplink by about ±3.6 kHz over a pass. SwiftRigControl
provides the arithmetic and the radio side:

- ``DopplerCorrection`` computes the dial frequencies for one range-rate
  sample.
- ``LinearTransponder`` maps a point in a linear transponder's downlink
  passband to the matching uplink, inverting or not.
- ``DopplerTracker`` and ``DopplerUpdatePolicy`` decide when the change is
  large enough to retune.
- ``RigController/prepareSatelliteOperation(routing:)`` and
  ``RigController/applyDopplerCorrection(_:routing:)`` put the radio in
  satellite mode (or split) and tune both sides.

SwiftRigControl **does not predict orbits**. It has no SGP4 propagator and
does not read TLEs; your app supplies the range rate from the predictor it
already uses, or a relative position and velocity through
``DopplerCorrection/rangeRate(relativePosition:relativeVelocity:)``.

### Sign convention

The range rate `v` is the rate of change of the distance between station
and satellite, in metres per second, **positive when the satellite is
receding**. With `c` the speed of light:

| Side | Dial frequency | While approaching (`v < 0`) |
| --- | --- | --- |
| Receive (downlink) | `downlink · (1 − v/c)` | above nominal |
| Transmit (uplink) | `uplink · (1 + v/c)` | below nominal |

The uplink is pre-compensated so the satellite hears the nominal
frequency. Both are first-order; the exact uplink factor `1/(1 − v/c)` and
the relativistic term differ by less than 1 Hz at orbital speeds, so they
are not applied.

At 7 km/s, 145.900 MHz shifts by about 3.4 kHz and 435 MHz by about
10.2 kHz.

### FM satellite

```swift
let so50 = SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000)
var tracker = DopplerTracker(nominal: so50, policy: .fm)

try await rig.prepareSatelliteOperation()   // IC-9700: satellite mode on
for await rangeRate in predictor.rangeRates {
    guard let correction = try tracker.update(rangeRate: rangeRate) else { continue }
    do {
        try await rig.applyDopplerCorrection(correction)
    } catch {
        tracker.reset()   // so the next sample retunes
        throw error
    }
}
```

### Linear transponder

Work in nominal (satellite-frame) frequencies, then correct. When the
operator tunes across the passband, set the tracker's
``DopplerTracker/nominal`` and the next sample retunes.

```swift
let transponder = try LinearTransponder(
    uplink: 435_030_000...435_060_000,
    downlink: 145_950_000...145_980_000,
    isInverting: true)
var tracker = DopplerTracker(
    nominal: transponder.frequencies(forDownlink: 145_965_000)!,
    policy: .linear)
// An inverting transponder swaps sidebands: listen USB, transmit LSB.
let uplinkMode = transponder.uplinkMode(forDownlinkMode: .usb)   // .lsb
```

### Retune thresholds

``DopplerUpdatePolicy/linear`` retunes when either side has moved 20 Hz,
``DopplerUpdatePolicy/fm`` when either has moved 1 kHz. Operators typically
use 10 to 100 Hz for SSB and CW and 1 to 5 kHz for FM; make your own with
``DopplerUpdatePolicy/init(receiveThreshold:transmitThreshold:)``.

## On the radio

``RigController/defaultSatelliteRouting()`` receives on Main and transmits
on Sub on radios with a dual receiver (Hamlib's IC-9700 satellite-mode
routing), and receives on VFO A and transmits on VFO B on other radios with
split. Radios with neither throw ``RigError/unsupportedOperation(_:)``.
Pass a ``SatelliteVFORouting`` to choose differently.

``RigController/applyDopplerCorrection(_:routing:)`` writes the receive side,
then the transmit side, each through ``RigController/setFrequency(_:vfo:)``.
On the IC-9700 with Main selected, one update is:

```
FE FE A2 E0 07 D0 FD                 select Main
FE FE A2 E0 05 <receive BCD> FD      Main frequency
FE FE A2 E0 07 D1 FD                 select Sub
FE FE A2 E0 05 <transmit BCD> FD     Sub frequency
FE FE A2 E0 07 D0 FD                 Main selected again
```

The update never keys the radio and never turns satellite mode or split on
or off. The two writes are separate CAT transactions, not one atomic step;
the call checks for task cancellation before each, so a cancelled tracking
task stops cleanly (at worst with only the receive side retuned).

The satellite helpers were run on the bench IC-9700 on 2026-12-25 (SAT on,
a 20-step pass applied, SAT off, frequencies restored); on the other radios
they are mock-tested only.
