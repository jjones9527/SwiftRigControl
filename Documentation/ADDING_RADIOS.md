# Adding Radio Support to SwiftRigControl

Complete guide for adding new radio models to SwiftRigControl.

> API reference: the [DocC catalog](https://jjones9527.github.io/SwiftRigControl/documentation/rigcontrol/). This guide covers the how-to.

## Table of Contents

1. [Before You Start](#before-you-start)
2. [Adding a Radio Using Existing Protocol](#adding-a-radio-using-existing-protocol)
3. [Implementing a New Protocol](#implementing-a-new-protocol)
4. [Testing Your Radio](#testing-your-radio)
5. [Documentation Requirements](#documentation-requirements)
6. [Pull Request Checklist](#pull-request-checklist)

---

## Before You Start

### Prerequisites

1. **Radio Documentation**: Obtain the official CAT/CI-V command reference manual
2. **Hardware Access**: Physical access to the radio for testing (without it, the radio ships as definition-only, `verificationStatus: .definition`)
3. **Reference Implementation**: Check Hamlib source code for reference
4. **Development Environment**: macOS 14+, Swift 6.2+ toolchain (Swift 6 language mode)

### Determine Protocol Type

SwiftRigControl's main protocol families (under `Sources/RigControl/Protocols/`):

| Protocol | Manufacturers | Characteristics |
|----------|--------------|-----------------|
| **CI-V** (`Icom/`, `Xiegu/`) | Icom, Xiegu | Binary protocol, BCD encoding, 0xFD terminator |
| **Elecraft** (`Elecraft/`) | Elecraft | Text protocol, semicolon terminator |
| **Yaesu CAT** (`Yaesu/`) | Yaesu | Text protocol (newcat), semicolon terminator; older radios use 5-byte binary frames |
| **Kenwood** (`Kenwood/`) | Kenwood, Lab599, QRP Labs, Hamgeek, DL2MAN, Flex and others | Text protocol, semicolon terminator |
| **Ten-Tec** (`TenTec/`) | Ten-Tec | Orion and legacy protocols |
| **Flex SmartSDR** (`FlexSmartSDR/`) | FlexRadio | SmartSDR CAT over TCP |

If your radio uses one of these protocols, you can add it easily. Otherwise, you'll need to implement a new protocol.

---

## Adding a Radio Using Existing Protocol

This is the most common case - adding a new model that uses an existing protocol.

### Step 1: Gather Radio Information

Collect these details from the radio manual:

**For Icom Radios:**
- CI-V Address (hex, e.g., `0xA2`)
- Default baud rate
- Frequency range (min/max in Hz)
- Supported modes
- VFO architecture (targetable A/B, Main/Sub, or current-only)
- Echo behavior (does it echo commands over USB?)
- Mode filter requirement (does mode command need filter byte?)

**For Other Radios:**
- Default baud rate
- Frequency range
- Supported modes
- Command format specifics

**Example Reference Sources:**
- Official manual (CAT/CI-V command reference section)
- Hamlib source code: `rigs/<manufacturer>/<model>.c`
- Community forums and discussions

### Step 2: Create Radio Definition

Navigate to the appropriate models file based on manufacturer:

- Icom: `Sources/RigControl/Protocols/Icom/IcomModels.swift` (plus `IcomModels+HF.swift`, `IcomModels+VHF.swift`)
- Elecraft: `Sources/RigControl/Protocols/Elecraft/ElecraftModels.swift`
- Yaesu: `Sources/RigControl/Protocols/Yaesu/YaesuModels.swift`
- Kenwood: `Sources/RigControl/Protocols/Kenwood/KenwoodModels.swift`

#### Example: the IC-705 (Icom)

Radio definitions are namespaced by manufacturer (`RadioDefinition.Icom`,
`RadioDefinition.Yaesu`, ...). This is how the IC-705 is defined in
`IcomModels.swift`:

```swift
extension RadioDefinition.Icom {
    /// Icom IC-705 portable HF/VHF/UHF transceiver
    public static func ic705(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-705",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic705,
            civAddress: civAddress ?? IcomRadioModel.ic705.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic705,
                    commandSet: IC7100CommandSet.ic705,  // See Step 4
                    capabilities: RadioCapabilitiesDatabase.Icom.ic705
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic705(civAddress: $0) }
        )
    }
}
```

Every definition also takes `verificationStatus:` (default `.definition`)
and `serialDefaults:` (default `.standard`, 8-N-1, no flow control). The
default is right for Icom CI-V, Elecraft K3/KX and modern Kenwood
TS-480/890S, but wrong for Yaesu HF (`.yaesuHFDesktop` or
`.yaesuHFPortable`, 8-N-2), desktop Kenwood TS-590/990S/2000
(`.kenwoodDesktop`) and the Elecraft K2 (`.elecraftK2`). Cross-check Hamlib's
`.serial_stop_bits` and `.serial_handshake` in `rigs/<vendor>/<model>.c`.

### Step 3: Define Capabilities

Add capabilities in the matching `Sources/RigControl/Models/RadioCapabilitiesDatabase+<Vendor>.swift`
file (for example `RadioCapabilitiesDatabase+Icom.swift`, inside the
`RadioCapabilitiesDatabase.Icom` namespace). An abridged version of the IC-705 entry:

```swift
public static let ic705 = RigCapabilities(
    hasVFOB: true,                    // Has VFO B
    hasSplit: true,                   // Supports split operation
    powerControl: true,               // Can control RF power
    maxPower: 10,                     // 10 watts max
    supportedModes: [                 // All supported modes
        .lsb, .usb, .cw, .cwR, .rtty, .rttyR,
        .am, .dataAM, .fm, .fmN, .wfm,
        .dataUSB, .dataLSB, .dataFM, .dstar
    ],
    frequencyRange: FrequencyRange(min: 30_000, max: 470_000_000),
    hasDualReceiver: false,           // Single receiver
    hasATU: true,                     // Has antenna tuner
    supportsSignalStrength: true,     // S-meter readable
    powerUnits: .percentage,          // CI-V power is a percentage
    supportsCTCSS: true,              // ... meters, scanning, tuning steps follow
    supportsDCS: true,
    supportsDuplex: true
    // region defaults to .region2 (Americas)
)
```

Every `RigCapabilities` parameter has a default; see `RigCapabilities.init`
for the full list (meters, scanning, VFO operations, functions, preamp
levels and so on).

### Step 4: Define Command Set (Icom Only)

For Icom radios, most models are a preset in `Sources/RigControl/Protocols/Icom/CommandSets/StandardIcomCommandSet.swift`;
radios with quirks get their own `CIVCommandSet` conformer in the same
folder (`IC7100CommandSet.swift`, which also drives the IC-705,
`IC9700CommandSet.swift`, `IC706CommandSet.swift`, ...). A standard preset:

```swift
/// IC-7600 HF/50MHz transceiver with dual receiver
/// - VFO Model: Main/Sub
/// - IMPORTANT: Echoes commands over USB connection (Hamlib issue #583)
public static var ic7600: StandardIcomCommandSet {
    StandardIcomCommandSet(civAddress: 0x7A, vfoModel: .mainSub, echoesCommands: true)
}
```

`StandardIcomCommandSet.init` also takes `requiresModeFilter` (default
`true`), `supportsDataMode` (default `true`) and
`acceptsSelectedVFOModeCommand` (default `false`).

#### Icom VFO Models

Choose the correct VFO model:

```swift
public enum VFOOperationModel {
    case targetable      // Can target VFO A or B directly (IC-7300, IC-7700, etc.)
    case currentOnly     // Operates on current VFO (IC-7100, IC-705, IC-7200)
    case mainSub         // Uses Main/Sub receivers (IC-7600, IC-7610, IC-7800, IC-7851)
    case mainSubDualVFO  // Main/Sub, each with VFO A/B (IC-9700, via IC9700CommandSet)
    case none            // No VFO selection (reserved; no preset uses it yet)
}
```

**How to determine:**
- Check manual: Does it say "Main/Sub" or "VFO A/B"?
- Look at Hamlib: Check `rigs/icom/ic<model>.c` for VFO handling
- Review [`ICOM_RADIO_ARCHITECTURES.md`](Development/Icom/ICOM_RADIO_ARCHITECTURES.md) for similar models

#### Icom Echo Behavior

Some Icom radios echo commands over USB before sending responses:

- **IC-7100, IC-705**: YES - echo commands (`IC7100CommandSet`)
- **IC-7600**: YES - echo over USB (`echoesCommands: true`)
- **IC-9700**: YES - echo over USB (`IC9700CommandSet`)
- **IC-7300, IC-7610**: NO - no echo (`echoesCommands: false`)

**How to determine:**
- Check Hamlib issues (search for model + "echo")
- Test with real hardware
- When in doubt, start with `false` and adjust if responses fail

### Step 5: Add to XPC Server (Optional)

If supporting sandboxed apps, add to `Sources/RigControlXPC/XPCServer.swift`:

```swift
private func radioDefinitionFromString(_ model: String) -> RadioDefinition? {
    switch model.uppercased() {
    // ... existing radios ...

    case "IC-705", "IC705", "705":
        return RadioDefinition.Icom.ic705()

    // ... rest of cases ...
    }
}
```

### Step 6: Create Unit Tests

New tests use Swift Testing (`import Testing`). Capability and definition
tests go in `Tests/RigControlTests/UnitTests/`; protocol behavior against
`MockTransport` goes in `Tests/RigControlTests/ProtocolTests/`:

```swift
import Testing
@testable import RigControl

@Suite struct IC705DefinitionTests {
    @Test func capabilities() {
        let radio = RadioDefinition.Icom.ic705()

        // Verify basic properties
        #expect(radio.manufacturer == .icom)
        #expect(radio.model == "IC-705")
        #expect(radio.defaultBaudRate == 19200)
        #expect(radio.verificationStatus == .definition)

        // Verify capabilities
        #expect(radio.capabilities.hasVFOB)
        #expect(radio.capabilities.hasSplit)
        #expect(radio.capabilities.maxPower == 10)
        #expect(!radio.capabilities.hasDualReceiver)
    }

    @Test func commandSet() {
        let commandSet = IC7100CommandSet.ic705
        #expect(commandSet.civAddress == 0xA4)
        #expect(commandSet.echoesCommands)
    }
}
```

Adding a radio also changes the catalog count locked by
`VerificationStatusTests.everyCatalogRadioHasTheExpectedVerificationClassification`;
update it.

### Step 7: Hardware Testing

Hardware tests live in `Tests/RigControlTests/HardwareTests/` and are skipped
unless their environment variable is set (`IC7600_SERIAL_PORT`,
`K2_SERIAL_PORT`, ...):

```swift
import Testing
import Foundation
@testable import RigControl

@Suite(.enabled(if: ProcessInfo.processInfo.environment["IC705_SERIAL_PORT"] != nil))
struct IC705HardwareTests {
    @Test func frequencyAndMode() async throws {
        let port = try #require(ProcessInfo.processInfo.environment["IC705_SERIAL_PORT"])
        let rig = try RigController(radio: .Icom.ic705(), connection: .serial(path: port))
        try await rig.connect()

        try await rig.setFrequency(14_230_000, vfo: .a)
        #expect(try await rig.frequency(vfo: .a, cached: false) == 14_230_000)

        try await rig.setMode(.usb, vfo: .a)
        #expect(try await rig.mode(vfo: .a, cached: false) == .usb)

        await rig.disconnect()
    }
}
```

Run with:
```bash
IC705_SERIAL_PORT=/dev/cu.usbmodem1101 swift test --filter IC705HardwareTests
```

A radio counts as hardware-verified only when frequency, mode, PTT and
signal strength have each been exercised on the real radio and the run is
captured in a validator under
`Tools/SwiftRigControlTools/HardwareValidation/<Radio>Validator/`
(registered in `Tools/SwiftRigControlTools/Package.swift`). Only then set
`verificationStatus: .hardware`.

### Step 8: Update Documentation

#### README.md

Add to the supported radios list:

```markdown
- **IC-705** - Portable HF/VHF/UHF transceiver (19200 baud, CI-V: 0xA4), definition-only  ← NEW
```

#### CHANGELOG.md

```markdown
## [1.X.X] - YYYY-MM-DD

### Added
- IC-705 portable HF/VHF/UHF transceiver support. Definition-only, not verified on hardware.
```

#### [ICOM_RADIO_ARCHITECTURES.md](Development/Icom/ICOM_RADIO_ARCHITECTURES.md) (Icom only)

Add to appropriate VFO model section:

```markdown
### 3. Current Only (.currentOnly)
**Operates on currently selected VFO, must switch before operations**

**Radios:**
- IC-7100 (HF/VHF/UHF, 100W, echoes commands, no filter byte)
- IC-705 (HF/VHF/UHF, 10W portable, echoes commands, no filter byte)  ← NEW
```

---

## Implementing a New Protocol

If your radio uses a protocol not yet in SwiftRigControl, you'll need to implement it.

### Step 1: Create Protocol Directory

```bash
mkdir -p Sources/RigControl/Protocols/YourManufacturer
```

Create two files:
- `YourProtocol.swift` - Protocol implementation
- `YourModels.swift` - Radio definitions

Capabilities go in `Sources/RigControl/Models/RadioCapabilitiesDatabase+YourManufacturer.swift`.

### Step 2: Implement CATProtocol

```swift
import Foundation

/// Your manufacturer's CAT protocol implementation.
public actor YourProtocol: CATProtocol {
    /// The serial transport for communication
    public let transport: any SerialTransport

    /// The capabilities of this radio
    public let capabilities: RigCapabilities

    /// Default timeout for radio responses
    private let responseTimeout: TimeInterval = 1.0

    /// Initializes a new protocol instance.
    public init(transport: any SerialTransport, capabilities: RigCapabilities) {
        self.transport = transport
        self.capabilities = capabilities
    }

    // MARK: - Connection

    public func connect() async throws {
        try await transport.open()
        try await transport.flush()
    }

    public func disconnect() async {
        await transport.close()
    }

    // MARK: - Frequency Control

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        // Build command
        let command = formatSetFrequencyCommand(hz, vfo: vfo)

        // Send command
        try await transport.write(Data(command.utf8))

        // Read response
        let response = try await readResponse()

        // Validate response
        guard isSuccessResponse(response) else {
            throw RigError.commandFailed("Radio rejected frequency")
        }
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        // Build query
        let query = formatGetFrequencyCommand(vfo: vfo)

        // Send query
        try await transport.write(Data(query.utf8))

        // Read response
        let response = try await readResponse()

        // Parse frequency from response
        return try parseFrequencyResponse(response)
    }

    // MARK: - Mode Control

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        let command = formatSetModeCommand(mode, vfo: vfo)
        try await transport.write(Data(command.utf8))

        let response = try await readResponse()
        guard isSuccessResponse(response) else {
            throw RigError.commandFailed("Radio rejected mode")
        }
    }

    public func getMode(vfo: VFO) async throws -> Mode {
        let query = formatGetModeCommand(vfo: vfo)
        try await transport.write(Data(query.utf8))

        let response = try await readResponse()
        return try parseModeResponse(response)
    }

    // MARK: - PTT Control

    public func setPTT(_ enabled: Bool) async throws {
        let command = enabled ? "TX;" : "RX;"  // Example
        try await transport.write(Data(command.utf8))

        let response = try await readResponse()
        guard isSuccessResponse(response) else {
            throw RigError.commandFailed("Radio rejected PTT")
        }
    }

    public func getPTT() async throws -> Bool {
        try await transport.write(Data("TX;".utf8))
        let response = try await readResponse()
        return try parsePTTResponse(response)
    }

    // MARK: - VFO Control

    public func selectVFO(_ vfo: VFO) async throws {
        let command = formatSelectVFOCommand(vfo)
        try await transport.write(Data(command.utf8))

        let response = try await readResponse()
        guard isSuccessResponse(response) else {
            throw RigError.commandFailed("Radio rejected VFO selection")
        }
    }

    // MARK: - Split Operation

    public func setSplit(_ enabled: Bool) async throws {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split not supported")
        }

        let command = formatSetSplitCommand(enabled)
        try await transport.write(Data(command.utf8))

        let response = try await readResponse()
        guard isSuccessResponse(response) else {
            throw RigError.commandFailed("Radio rejected split")
        }
    }

    public func getSplit() async throws -> Bool {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split not supported")
        }

        try await transport.write(Data("FT;".utf8))  // Example
        let response = try await readResponse()
        return try parseSplitResponse(response)
    }

    // MARK: - Power Control

    public func setPower(_ value: Int) async throws {
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }

        let command = formatSetPowerCommand(value)
        try await transport.write(Data(command.utf8))

        let response = try await readResponse()
        guard isSuccessResponse(response) else {
            throw RigError.commandFailed("Radio rejected power setting")
        }
    }

    public func getPower() async throws -> Int {
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }

        try await transport.write(Data("PC;".utf8))  // Example
        let response = try await readResponse()
        return try parsePowerResponse(response)
    }

    // MARK: - Signal Strength

    public func getSignalStrength() async throws -> SignalStrength {
        try await transport.write(Data("SM0;".utf8))  // Example
        let response = try await readResponse()
        return try parseSignalStrengthResponse(response)
    }

    // MARK: - Private Helper Methods

    private func readResponse() async throws -> String {
        // Read until terminator (e.g., semicolon for text protocols)
        let data = try await transport.readUntil(
            terminator: UInt8(ascii: ";"),
            timeout: responseTimeout
        )

        guard let response = String(data: data, encoding: .ascii) else {
            throw RigError.invalidResponse
        }

        return response
    }

    private func isSuccessResponse(_ response: String) -> Bool {
        // Implement based on your protocol
        // Many text protocols echo the command as confirmation
        return !response.contains("?")  // Example: ? indicates error
    }

    // Implement command formatting methods
    private func formatSetFrequencyCommand(_ hz: UInt64, vfo: VFO) -> String {
        // Format based on your protocol
        // Example for Kenwood-style: "FA14230000;"
        return "FA\(String(format: "%011d", hz));"
    }

    private func formatGetFrequencyCommand(vfo: VFO) -> String {
        return "FA;"
    }

    private func parseFrequencyResponse(_ response: String) throws -> UInt64 {
        // Parse frequency from response
        // Example: "FA14230000;" -> 14230000
        let digits = response.filter { $0.isNumber }
        guard let freq = UInt64(digits) else {
            throw RigError.invalidResponse
        }
        return freq
    }

    // Implement remaining helper methods...
}
```

### Step 3: Create Radio Definitions

```swift
// In YourModels.swift
import Foundation

extension RadioDefinition {
    public enum YourManufacturer {}  // Namespace, as RadioDefinition.Icom etc.
}

extension RadioDefinition.YourManufacturer {
    /// Your Manufacturer Model X
    public static let modelX = RadioDefinition(
        manufacturer: .yourManufacturer,  // Add to RadioDefinition.Manufacturer enum
        model: "Model X",
        defaultBaudRate: 9600,
        capabilities: RadioCapabilitiesDatabase.YourManufacturer.modelX,
        serialDefaults: .standard,        // Check Hamlib's stop bits / handshake
        protocolFactory: { transport in
            YourProtocol(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.YourManufacturer.modelX
            )
        }
    )
}
```

### Step 4: Comprehensive Testing

Create extensive unit tests with mock transport:

```swift
import Testing
import Foundation
@testable import RigControl

@Suite struct YourProtocolTests {
    @Test func setFrequency() async throws {
        let mock = MockTransport()  // Tests/RigControlTests/Support/MockTransport.swift
        let rig = YourProtocol(transport: mock, capabilities: testCapabilities)

        // Configure the reply for the command
        await mock.setResponse(for: Data("FA00014230000;".utf8), response: Data("FA00014230000;".utf8))

        // Test command
        try await rig.setFrequency(14_230_000, vfo: .a)

        // Verify sent command
        let writes = await mock.recordedWrites
        #expect(writes == [Data("FA00014230000;".utf8)])
    }

    // Test all protocol methods...
}
```

### Step 5: Integration Testing

Test with real hardware extensively:

```bash
YOURRADIO_SERIAL_PORT=/dev/cu.YourRadio swift test --filter YourRadioHardwareTests
```

---

## Testing Your Radio

### Manual Testing Checklist

Test each capability with real hardware:

- [ ] Connect/disconnect
- [ ] Set frequency (multiple bands)
- [ ] Get frequency
- [ ] Set mode (all supported modes)
- [ ] Get mode
- [ ] PTT on/off
- [ ] Get PTT state
- [ ] Select VFO A/B (if applicable)
- [ ] Split operation (if supported)
- [ ] Power control (if supported)
- [ ] Signal strength reading

### Hardware validators

The separate `Tools/SwiftRigControlTools` package holds per-radio
validators (`HardwareValidation/IC7600Validator`, `K2Validator`,
`THD72Validator`, ...) and stdin-driven `InteractiveValidators`. Add one for
your radio, modelled on an existing validator, and run it from that
directory:

```bash
cd Tools/SwiftRigControlTools
swift run IC7600Validator
```

### Edge Cases to Test

- Minimum and maximum frequencies
- Invalid frequencies (outside range)
- All supported modes
- Rapid command sequences
- Connection recovery after disconnect
- Manual radio adjustments during operation

---

## Documentation Requirements

### Required Documentation Updates

1. **README.md**
   - Add to supported radios list
   - Add to specifications table

2. **CHANGELOG.md**
   - Add entry in "Added" section

3. **DocC catalog** (`Sources/RigControl/RigControl.docc/`)
   - New protocol: DocC comments on every public symbol, and a topic entry in `RigControl.md`
   - New radio worth listing: `Articles/RadioCatalog.md`

4. **[ICOM_RADIO_ARCHITECTURES.md](Development/Icom/ICOM_RADIO_ARCHITECTURES.md)** (Icom only)
   - Add to appropriate VFO model section
   - Document any special characteristics

5. **SERIAL_PORT_GUIDE.md** (if needed)
   - Add serial port configuration notes

---

## Pull Request Checklist

Before submitting your PR:

- [ ] Radio definition created
- [ ] Capabilities defined
- [ ] Command set configured (Icom)
- [ ] Unit tests added and passing
- [ ] Hardware validator run captured (otherwise mark the radio definition-only)
- [ ] Documentation updated (README, CHANGELOG, etc.)
- [ ] Code follows style guidelines
- [ ] All existing tests still pass
- [ ] XPC server updated (if applicable)
- [ ] No compiler warnings

### PR Description Template

```markdown
## Description
Add support for [Manufacturer] [Model]

## Radio Specifications
- **Manufacturer**: [Manufacturer]
- **Model**: [Model]
- **Protocol**: [CI-V/Elecraft/Yaesu/Kenwood/Ten-Tec/New]
- **Baud Rate**: [Rate]
- **Frequency Range**: [Min - Max]
- **Max Power**: [Watts]
- **Special Features**: [Dual RX, ATU, etc.]

## Testing
- [x] Unit tests added
- [x] All existing tests pass
- [x] Tested with real hardware
- [x] Integration test passes

## Checklist
- [x] Code follows style guidelines
- [x] Documentation updated
- [x] CHANGELOG.md updated
- [x] No breaking changes

## Hardware Test Results
```
[Paste output from integration test or manual testing]
```
```

---

## Reference Resources

### Official Documentation
- **Icom**: CI-V Reference Manual for your model
- **Elecraft**: K3 Programmer's Reference
- **Yaesu**: CAT Operation Reference Manual
- **Kenwood**: PC Control Command Reference

### Hamlib Source Code
Excellent reference for protocol details:
- https://github.com/Hamlib/Hamlib
- Look in `rigs/<manufacturer>/<model>.c`

### SwiftRigControl Reference Implementations
Study similar radios:
- **Icom**: See `IcomModels.swift` for examples
- **Elecraft**: See `ElecraftModels.swift`
- **Yaesu**: See `YaesuModels.swift`
- **Kenwood**: See `KenwoodModels.swift`

### Community Resources
- Amateur Radio Stack Exchange
- Manufacturer-specific forums

---

## Getting Help

If you encounter issues:

1. **Check Existing Issues**: https://github.com/jjones9527/SwiftRigControl/issues
2. **Email**: va3ztf@gmail.com

Include:
- Radio model and firmware version
- macOS version and Swift version
- What you've tried
- Serial port output/logs if available
- Link to radio's CAT command reference

---

## Examples of Recent Additions

The QRP Labs QCX/QDX (new in v1.6.0) is a recent
definition-only addition on an existing protocol: see its `CHANGELOG.md`
entry, `QRPLabsQCXQDXModels.swift` and
`RadioCapabilitiesDatabase+QRPLabsQCXQDX.swift`.

---

**Thank you for contributing to SwiftRigControl!**

**73 de VA3ZTF**
