# Backing up and restoring memory channels

Read a range of memory channels into a ``MemoryChannelSet``, save it as
JSON, compare or combine sets, and write a set back to a radio.

## Overview

A ``MemoryChannelSet`` holds at most one ``MemoryChannel`` per channel
number. It is `Codable`, `Sendable` and `Equatable`, and has a fixed,
versioned JSON form (``MemoryChannelSet/jsonData()``), so a backup made
today still loads after the library adds fields.

``RigController/exportMemoryChannels(_:progress:)`` reads channels into a
set; ``RigController/importMemoryChannels(_:options:progress:)`` writes a
set to the radio. Both work one channel at a time through the ordinary
memory-channel API (``RigController/getMemoryChannel(_:)``,
``RigController/setMemoryChannel(_:)``,
``RigController/clearMemoryChannel(_:)``).

### Back up

```swift
let export = try await rig.exportMemoryChannels(1...99) { progress in
    print("\(Int(progress.fractionCompleted * 100)) %")
}
try export.channelSet.jsonData().write(to: backupURL)
print("saved \(export.channelSet.count), \(export.skipped.count) empty")
```

A channel whose read throws ``RigError/commandFailed(_:)`` is how the
radio reports an empty channel (or one it refuses); the export leaves it
out of the set and lists it in ``MemoryExportReport/skipped``. Any other
error, such as a timeout, ends the export and is thrown.

### Restore

Importing **writes to the radio's memory**, overwriting each channel the
set holds. Channels the set does not hold are left alone unless you ask
for them to be erased:

```swift
let saved = try MemoryChannelSet(jsonData: Data(contentsOf: backupURL))
let report = try await rig.importMemoryChannels(
    saved,
    options: MemoryImportOptions(onFailure: .continueAndReport,
                                 clearingUnlistedChannels: 1...99))
if !report.isComplete {
    for failure in report.failed { print(failure.number, failure.error) }
}
```

``MemoryImportOptions/onFailure`` chooses between stopping at the first
channel the radio refuses (the default) and recording it and going on.
Errors that mean the link is in trouble (timeout, port error, disconnect)
always stop the import and are thrown. Erasing unlisted channels happens
only after every write has succeeded.

### Compare and combine

```swift
let diff = saved.diff(to: export.channelSet, ignoring: [.filterSelection])
print(diff.added.count, diff.removed.count, diff.changed.count)

let combined = saved.merging(clubRepeaters, onConflict: .keepExisting)
```

``MemoryChannelSet/diff(to:ignoring:)`` and
``MemoryChannelSet/merging(_:onConflict:)`` are pure functions on the
value type; they need no radio.

### Cancellation

Both operations check for task cancellation between channels. Cancel the
task and they return what was done: ``MemoryExportReport/notVisited`` or
``MemoryImportReport/skipped`` list the channels not reached.

## Which radios

Export and import refuse up front, with
``RigError/unsupportedOperation(_:)`` and before any I/O, on radios whose
memory API does not read and write channel contents by number:

- **Icom.** The IC-7600 and IC-7300MK2 read and write the whole record
  (frequency, mode, DATA, filter, tone, tone squelch, name; split on the
  IC-7300MK2). Every other Icom stores and reads only frequency and mode;
  importing a channel with a name, tone or offset fails for that channel.
  Reading on those radios selects each channel in memory mode and leaves
  the radio in VFO mode with the last channel selected.
- **Dummy radio.** Stores every field.
- **Kenwood, Yaesu and Elecraft.** Refused: their memory commands recall
  a channel (`MCnnn;`) rather than read or write its contents.
- **TH-D72 and other radios without ``SupportsMemoryChannels``.** Refused.

Radios normalise what they store, so a set read back after an import can
differ from the one written in fields the radio fills in (the IC-7600
reads back filter 1 for a channel written without one). Use
``MemoryChannelSet/diff(to:ignoring:)`` with the fields to ignore.
