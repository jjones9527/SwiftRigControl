import Foundation

/// IC-7600 specific CI-V protocol implementation
///
/// This extension adds IC-7600-specific commands that differ from the common CI-V protocol.
/// Common commands shared across all Icom radios are in `IcomCIVProtocol+CommonCommands.swift`.
///
/// ## Key IC-7600 Characteristics:
/// - CI-V Address: 0x7A (default, user-configurable)
/// - VFO Model: .mainSub (Main/Sub receivers; VFO A/B map to Main/Sub)
/// - Command Echo: NO (radio does not echo commands)
/// - Mode Filter: YES (requires filter byte in mode commands)
/// - Dual Receiver: YES (Main and Sub bands)
/// - Power Display: Watts (actual power output)
///
/// ## IC-7600 Specific Features:
/// - Memory channels: 0-99
/// - Attenuator: 0dB, 6dB, 12dB, or 18dB
/// - Preamp: OFF, P.AMP1, P.AMP2
/// - AGC: FAST, MID, SLOW
/// - Dual receiver with band independent operation
/// - Advanced filter controls
/// - Extensive meter readings
///
/// ## Hardware Verification
/// All commands verified against IC-7600 CI-V manual (December 2025)
extension IcomCIVProtocol {

    // MARK: - Memory Operations (IC-7600 Specific)

    /// Select memory channel (IC-7600 specific: channels 0-99)
    /// Command: 0x08 [channel BCD]
    public func selectMemoryChannelIC7600(_ channel: Int) async throws {
        try await withCATTransaction {
            try await selectMemoryChannelIC7600InTransaction(channel)
        }
    }

    func selectMemoryChannelIC7600InTransaction(_ channel: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("selectMemoryChannelIC7600 is only available on IC-7600")
        }
        guard channel >= 0 && channel <= 99 else {
            throw RigError.invalidParameter("Memory channel must be 0-99 for IC-7600")
        }
        // Encode channel number in BCD (2 bytes for 0-99)
        let hi = UInt8((channel / 10) << 4 | (channel % 10))
        let lo = UInt8(0x00)
        let channelBCD = [lo, hi]
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.selectMemory],
            data: channelBCD
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Memory channel \(channel) selection rejected")
        }
    }

    // MARK: - Scan Operations (IC-7600 Specific)

    /// Control scanning operations (IC-7600)
    /// Command: 0x0E [sub-command]
    public func setScanIC7600(_ mode: UInt8) async throws {
        try await withCATTransaction {
            try await setScanIC7600InTransaction(mode)
        }
    }

    func setScanIC7600InTransaction(_ mode: UInt8) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setScanIC7600 is only available on IC-7600")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.scan],
            data: [mode]
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Scan command rejected")
        }
    }

    /// Stop scanning (IC-7600)
    public func stopScanIC7600() async throws {
        try await withCATTransaction {
            try await stopScanIC7600InTransaction()
        }
    }

    func stopScanIC7600InTransaction() async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("stopScanIC7600 is only available on IC-7600")
        }
        try await setScanIC7600InTransaction(CIVFrame.ScanCode.stop)
    }

    /// Start programmed scan (IC-7600)
    public func startProgrammedScanIC7600() async throws {
        try await withCATTransaction {
            try await startProgrammedScanIC7600InTransaction()
        }
    }

    func startProgrammedScanIC7600InTransaction() async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("startProgrammedScanIC7600 is only available on IC-7600")
        }
        try await setScanIC7600InTransaction(CIVFrame.ScanCode.programmed)
    }

    /// Start memory scan (IC-7600)
    public func startMemoryScanIC7600() async throws {
        try await withCATTransaction {
            try await startMemoryScanIC7600InTransaction()
        }
    }

    func startMemoryScanIC7600InTransaction() async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("startMemoryScanIC7600 is only available on IC-7600")
        }
        try await setScanIC7600InTransaction(CIVFrame.ScanCode.memory)
    }

    // MARK: - Attenuator & Preamp (IC-7600 Specific)

    /// Set attenuator (IC-7600 specific: 0dB, 6dB, 12dB, or 18dB)
    /// Command: 0x11 [attenuation value]
    /// - Parameter value: Attenuation in dB (0, 6, 12, or 18)
    public func setAttenuatorIC7600(_ value: UInt8) async throws {
        try await withCATTransaction {
            try await setAttenuatorIC7600InTransaction(value)
        }
    }

    func setAttenuatorIC7600InTransaction(_ value: UInt8) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setAttenuatorIC7600 is only available on IC-7600")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.attenuator],
            data: [value]
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Attenuator command rejected")
        }
    }

    /// Read attenuator setting (IC-7600)
    public func getAttenuatorIC7600() async throws -> UInt8 {
        try await withCATTransaction {
            try await getAttenuatorIC7600InTransaction()
        }
    }

    func getAttenuatorIC7600InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getAttenuatorIC7600 is only available on IC-7600")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.attenuator],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()

        // Attenuator command 0x11 is single-byte, no subcommand
        // IC-7600 returns: command=[11], data=[value]
        guard response.command.count >= 1,
              response.command[0] == CIVFrame.Command.attenuator,
              !response.data.isEmpty else {
            throw RigError.invalidResponse
        }
        return response.data[0]
    }

    /// Select antenna (IC-7600)
    /// Command: 0x12 [antenna number]
    public func setAntennaIC7600(_ antenna: UInt8) async throws {
        try await withCATTransaction {
            try await setAntennaIC7600InTransaction(antenna)
        }
    }

    func setAntennaIC7600InTransaction(_ antenna: UInt8) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setAntennaIC7600 is only available on IC-7600")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.antenna],
            data: [antenna]
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Antenna selection rejected")
        }
    }

    /// Read antenna selection (IC-7600)
    public func getAntennaIC7600() async throws -> UInt8 {
        try await withCATTransaction {
            try await getAntennaIC7600InTransaction()
        }
    }

    func getAntennaIC7600InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getAntennaIC7600 is only available on IC-7600")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.antenna],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.command.count >= 1,
              response.command[0] == CIVFrame.Command.antenna,
              !response.data.isEmpty else {
            throw RigError.invalidResponse
        }
        return response.data[0]
    }

    /// Voice announcement (IC-7600)
    /// Command: 0x13 [announcement type]
    public func announceIC7600(_ type: UInt8) async throws {
        try await withCATTransaction {
            try await announceIC7600InTransaction(type)
        }
    }

    func announceIC7600InTransaction(_ type: UInt8) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("announceIC7600 is only available on IC-7600")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.announce],
            data: [type]
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Announce command rejected")
        }
    }

    // See IcomCIVProtocol+IC7600Levels.swift.

}
