# SwiftRigControl API Reference

The API reference is the **DocC catalog**, published at
<https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/>
and built from `Sources/RigControl/RigControl.docc/` plus the symbol
comments on every public type. This page used to duplicate it in Markdown;
it now only points there, so there is one source of truth.

Build it locally with:

```bash
swift package --disable-sandbox preview-documentation --target RigControl
```

## Articles

| Article | Covers |
|---|---|
| [Controlling a radio](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/controllingaradio) | Connecting, frequency, mode, VFO, PTT, power, split, levels, capabilities, band checks, errors |
| [Radio catalog](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/radiocatalog) | Vendor namespaces and radio definitions |
| [Getting started with the dummy radio](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/gettingstartedwithdummy) | Development without hardware |
| [Reactive state](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/reactivestate) | The `events` stream and SwiftUI |
| [Verification status](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/verificationstatus) | Which radios are hardware-verified |
| [Adding radios](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/addingradios) | Radio definitions and command sets |
| [Hamlib migration](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/hamlibmigration) | Hamlib calls mapped to this API |
| [Guides](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/guides) | Links to the how-to guides in this folder |
| [VFO operations](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/vfooperations) | Swap, copy, memory write/recall, tune |
| [Function toggles](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/functiontoggles) | `RigFunction` on/off controls |
| [Secondary levels](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/secondarylevels) | Mic gain, compressor, monitor, VOX, IF shift |
| [rigctld bridge](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/rigctldbridge) | The rigctld-compatible TCP server |
| [Trait protocols](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/traitprotocols) | `CATProtocol` and the `Supports*` capability traits |
| [Memory channels](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/memorychannels) | Single channels, channel ranges, cross tones, banked Icom records |
| [Memory channel sets](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/memorychannelsets) | Backup, restore, diff, CSV |
| [Satellite Doppler](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/satellitedoppler) | Doppler tracking on satellite radios |
| [Unsolicited updates and scope](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/unsolicitedupdatesandscope) | Icom transceive reports and spectrum scope |

The `RigControlXPC` module (`XPCClient`) is outside the catalog; see
[XPC_HELPER_GUIDE.md](XPC_HELPER_GUIDE.md).

## Guides

How-to guides stay in this folder: [USAGE_EXAMPLES.md](USAGE_EXAMPLES.md),
[SERIAL_PORT_GUIDE.md](SERIAL_PORT_GUIDE.md),
[TROUBLESHOOTING.md](TROUBLESHOOTING.md),
[NETWORK_CONTROL.md](NETWORK_CONTROL.md),
[XPC_HELPER_GUIDE.md](XPC_HELPER_GUIDE.md),
[HAMLIB_MIGRATION.md](HAMLIB_MIGRATION.md) and
[ADDING_RADIOS.md](ADDING_RADIOS.md). Release history is in
[CHANGELOG.md](../CHANGELOG.md).
