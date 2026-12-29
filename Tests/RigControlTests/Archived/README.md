# Archived tests

This folder is excluded from the build (`exclude: ["Archived", ...]` in
`Package.swift`), so nothing here compiles or runs. It is read-only: add no
new tests here (see `CLAUDE.md`).

On 2026-12-29 (owner decision #14) every archived file was checked against the
live suites. Files whose behaviour the live suites already cover were deleted;
see the "Archived cleanup" entry in `CHANGELOG.md` for the list.

## What is left, and what it covers that the live suites do not

- `DebugTools/IC7600ComprehensiveTest/IC7600ComprehensiveTest.swift`: a
  one-shot bench sweep of an IC-7600 through noise blanker / noise reduction,
  AF/RF gain, meters, function toggles, tuner and antenna, scan and memory
  commands. The wire bytes for these are pinned by mock tests in
  `ProtocolTests/`, but no live hardware suite or validator
  (`HardwareTests/IC7600HardwareTests.swift`,
  `Tools/SwiftRigControlTools/HardwareValidation/IC7600Validator/`) exercises
  those groups on a real IC-7600. It predates the current API and will not
  compile as is; keep it as a checklist for extending the IC-7600 validator.

It stays here rather than under `Tools/` because anything under `Tools/` is
built, and porting 1,800 lines of bench code is not cheap.

## Where the live tests are

- `Tests/RigControlTests/UnitTests/`: pure functions, encoding, parsing.
- `Tests/RigControlTests/ProtocolTests/`: protocol behaviour against mock transports.
- `Tests/RigControlTests/HardwareTests/`: gated by `IC7100_SERIAL_PORT`,
  `IC7600_SERIAL_PORT`, `IC9700_SERIAL_PORT`, `K2_SERIAL_PORT`.
- `Tools/SwiftRigControlTools/`: per-radio hardware validators, interactive
  validators and debug tools.
