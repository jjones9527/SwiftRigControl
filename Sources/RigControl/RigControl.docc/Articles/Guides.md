# Guides

How-to guides that live in the repository's `Documentation/` folder.

## Overview

This DocC catalog is the API reference: every public symbol, plus the
articles listed on the landing page. Task-oriented guides (setup,
troubleshooting, migration, contributing) live as Markdown in the
repository and link back here for symbol details.

### Using the library

- [Usage examples](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/USAGE_EXAMPLES.md):
  common use cases and patterns.
- [Serial port guide](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/SERIAL_PORT_GUIDE.md):
  finding ports, baud rates, and radio CAT settings.
- [Troubleshooting](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/TROUBLESHOOTING.md):
  timeouts, wrong ports, and radio-specific problems.
- [Network control](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/NETWORK_CONTROL.md):
  the rigctld-compatible server for WSJT-X, fldigi and JS8Call.
- [XPC helper guide](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/XPC_HELPER_GUIDE.md):
  `XPCClient` in the `RigControlXPC` module for sandboxed Mac App Store apps
  (experimental; covers frequency, mode, PTT, VFO, power and split only).
- [Migrating from Hamlib](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/HAMLIB_MIGRATION.md):
  Hamlib and rigctl calls mapped to this API.
- [Migrating to v1.1](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/MIGRATION_v1.1.md).
- [IC-7600 API guide](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/IC7600_API_GUIDE.md).

### Contributing

- [Adding radios](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/ADDING_RADIOS.md):
  step by step, from definition to validator.
- [Radio verification status](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/RADIO_VERIFICATION_STATUS.md).
- [Hamlib parity](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/HAMLIB_PARITY.md)
  and the [parity workflow](https://github.com/jjones9527/SwiftRigControl/blob/main/Documentation/HAMLIB_PARITY_WORKFLOW.md).
- [Changelog](https://github.com/jjones9527/SwiftRigControl/blob/main/CHANGELOG.md):
  what shipped in each release.
