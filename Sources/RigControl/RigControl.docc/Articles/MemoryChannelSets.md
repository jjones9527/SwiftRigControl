# Backing up and restoring memory channels

Read a range of memory channels into a ``MemoryChannelSet``, save it as
JSON or CSV, compare or combine sets, and write a set back to a radio.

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
print("saved \(export.channelSet.count), \(export.skipped.count) skipped")
for failure in export.unreadable {
    print("channel \(failure.number) not saved: \(failure.error.localizedDescription)")
}
```

A channel whose read throws ``RigError/commandFailed(_:)`` is how the
radio reports an empty channel (or one it refuses); the export leaves it
out of the set and lists it in ``MemoryExportReport/skipped``. A channel
whose read throws ``RigError/unsupportedOperation(_:)`` holds something
this library cannot read or represent (a Yaesu newcat channel in a DCS
tone mode, P8 3 or above; an Icom tone type its CI-V manual does not
list); it is skipped and listed the same way, and also in
``MemoryExportReport/unreadable``, so a backup of the other channels
still completes. Any other error, such as a timeout, a garbled reply or
a lost connection, ends the export and is thrown.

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

### Exchange with CHIRP and spreadsheets (CSV)

``MemoryChannelSet/csvString()`` writes, and
``MemoryChannelSet/importCSV(_:)`` and ``MemoryChannelSet/init(csv:)``
read, CHIRP-compatible generic CSV: the column set CHIRP's "Export to CSV"
uses (``MemoryChannelSet/csvColumns``), with frequencies and offsets in MHz
to six decimals. It was written from the format's published shape and has
not been checked against a particular CHIRP release. The JSON form remains
the lossless backup; CSV is for interchange.

```swift
// Export for CHIRP.
try set.csvString().write(to: csvURL, atomically: true, encoding: .utf8)

// Import, keeping the rows that can be read.
let result = try MemoryChannelSet.importCSV(String(contentsOf: csvURL, encoding: .utf8))
for row in result.skippedRows { print("line \(row.line): \(row.message)") }
for note in result.warnings { print("line \(note.line): \(note.message)") }
let report = try await rig.importMemoryChannels(result.channelSet)
```

``MemoryChannelSet/init(csv:)`` is the strict form: it throws
``MemoryChannelCSVError/rowSkipped(_:)`` if any row cannot be imported.
Both forms find columns by header name, ignore columns they do not know,
and accept a byte-order mark, CRLF or LF line endings and RFC 4180 quoting.

| CSV column | ``MemoryChannel`` |
| --- | --- |
| `Location` | `number` |
| `Name` | `name` (empty is `nil`) |
| `Frequency` | `frequency` |
| `Duplex` `+` / `-`, `Offset` | `duplexOffset` (positive / negative) |
| `Duplex` `split`, `Offset` | `splitEnabled` and `txFrequency` |
| `Tone` `Tone`, `rToneFreq` | `toneFrequency` |
| `Tone` `TSQL`, `cToneFreq` | `toneSqelchFrequency` |
| `Tone` `Cross`, `CrossMode` `DTCS->`, `Tone->DTCS`, `DTCS->Tone`, `Tone->Tone` | ``MemoryChannel/crossToneMode`` with `toneFrequency` (`rToneFreq`), `toneSqelchFrequency` (`cToneFreq`) and `dcsCode` (`DtcsCode` for transmit, `RxDtcsCode` for receive) as the mode uses them |
| `Tone` `Cross`, `CrossMode` `Tone->` / `->Tone` / `DTCS->DTCS` | a plain tone / tone squelch / DCS code |
| `Tone` `DTCS`, `DtcsCode` | `dcsCode` (`"023"` is `23`) |
| `Mode` | `mode` (see below) |
| `Skip` `S` | `skipScan` |

Modes: `LSB`, `USB`, `CW`, `CWR`, `FM`, `NFM`, `WFM`, `AM`, `NAM`, `RTTY`,
`RTTYR`, `DV` (D-STAR), `DN` (C4FM) and `P25` map one to one. On import
`FSK` / `FSKR` read as RTTY / RTTY-R; `DIG` (as DATA-USB), `PKT` (as
DATA-FM), `NCW` and `NCWR` (as CW, CW-R) are approximated with a warning;
`Auto`, `DMR` and unknown names skip the row. On export data sub-modes are
written as their voice mode, AM-S as `AM`, and PSK, dPMR, NXDN and DCR as
`DIG`.

Not carried: `lockout`, `filterSelection`, `dataMode`, `powerLevel` and the
set's `radioName` are not exported; `TStep`, `Power`, `Comment` and the
D-STAR call-sign columns are ignored on import (export writes `5.00` and
empty values). Imported with a warning and the value dropped: `Duplex`
`off` (transmit inhibit), reversed tone modes (`TSQL-R`, `DTCS-R`), the
cross modes `->DTCS` and `DTCS->DTCS` with two codes, a DCS polarity other
than `NN` or a different receive DCS code, and `Skip` `P`; `->Tone`
(receive-only tone) is imported as TSQL with a warning, and a cross row
missing one of its values is imported without any tone. Skipped: a row whose location, frequency, offset or
mode cannot be read, and a row whose location repeats an earlier one. A
channel with equal tone and tone-squelch frequencies and no cross mode
exports as `TSQL` and reads back with the tone squelch only; one with
different frequencies exports as `Cross` `Tone->Tone` and reads back with
``CrossToneMode/toneToTone``; a channel with a DCS code and no cross mode
exports `DTCS` and its tones are not written.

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
- **Kenwood HF.** Read and written with the model's own Hamlib
  `get_channel` / `set_channel` record (`MR` / `MW`), without selecting
  the channel, on the models where Hamlib has one:
  - TS-2000, Lab599 TX-500 and PiHPSDR (channels 0-299): frequency, mode,
    name (7 characters), split, one of tone / tone squelch / DCS, duplex
    offset and scan skip.
  - TS-450S, TS-690S (0-99) and TS-940S (0-9): frequency, mode, split and
    scan skip.
  - TS-570D, TS-570S and TS-850S (0-99): read, and written for split
    channels only (frequency and mode). Hamlib's write truncates the
    transmit-side frame of a channel without split, so those channels,
    tones and scan skip are refused before any I/O.
  - Every other Kenwood HF radio (TS-480, TS-590S/SG, TS-890S, TS-990S, ...)
    and the Kenwood-protocol Flex, QRP Labs, Hamgeek and DL2MAN radios:
    refused. Recall a channel with ``RigController/selectMemoryChannel(_:vfo:)``
    where the model supports it.
- **Icom IC-7100 and IC-9700 full records.** Batch export and import use
  frequency and mode on these radios. The full `1A 00` record, addressed
  by bank (IC-7100, A-E) or band (IC-9700), is read and written one
  channel at a time with `IcomCIVProtocol.getMemoryChannel(_:bank:)` /
  `setMemoryChannel(_:bank:)` and the `band:` forms. The IC-9700's split
  tone types (TONE(T)/DTCS(R) and the like) read as
  ``MemoryChannel/crossToneMode`` but are refused on a write, because the
  radio rejects them there; the IC-7100 has none and refuses one.
- **Yaesu (newcat).** FT-450/450D, FT-710, FT-891, FT-950, FT-991/991A,
  FT-2000 and the FTDX-10, -101D, -101MP, -1200, -3000, -5000 and -9000:
  frequency, mode and one CTCSS tone or tone squelch (`MR`/`MT` read,
  `MW` write then `VM`). The record has no name, split, DCS or skip flag,
  and stores the repeater shift direction but not the offset: a channel
  with a duplex offset is refused on import, and a read leaves the shift
  and the clarifier out. The FTX-1 is refused (its channel routine cannot
  report an empty channel or confirm a tone write).
- **Elecraft.** Refused: CAT has no memory-content command (Hamlib has
  none either). ``ElecraftProtocol/recallMemoryChannel(_:)`` recalls a
  memory.
- **Kenwood handhelds and mobiles.** Read with the radio's own Hamlib
  `get_channel` record, without selecting the channel. A blank channel
  (the radio answers `N`) is skipped.
  - TH-D72 and TH-D72A (0-999): frequency, mode, name, tone, tone
    squelch, DCS and duplex offset. Read only: Hamlib's TH-D72 channel
    write is a stub, so importing and clearing are refused. The record is
    decoded at Hamlib's field offsets, which have not been checked on a
    radio yet.
  - TH-D74 and TH-D75 (0-999): read only, a cross tone as
    ``MemoryChannel/crossToneMode`` (no TH-D74 write in Hamlib; the
    TH-D75 write needs a tuning step, which ``MemoryChannel`` does not
    carry). The TH-D75 clears channels.
  - TH-F6A and TH-F7E (0-399 and the information channels 420-429): read
    and write frequency, mode, name (8 characters), DCS, duplex offset,
    scan skip and, in 0-399, split. Writes store the 5 kHz tuning step.
    Tones are read but a channel with a tone is refused on import:
    Hamlib's read and write disagree by one on the tone number.
  - TM-D710 and TM-V71 (0-199): read only (the write needs a tuning
    step). As in Hamlib, a channel without a name fails its read and is
    skipped.
- **Other radios without ``SupportsMemoryChannels``.** Refused.

A channel with a ``MemoryChannel/crossToneMode`` is refused on import,
before any I/O, by every radio above except the Dummy radio.

Radios normalise what they store, so a set read back after an import can
differ from the one written in fields the radio fills in (the IC-7600
reads back filter 1 for a channel written without one). Use
``MemoryChannelSet/diff(to:ignoring:)`` with the fields to ignore.
