import Foundation

extension IcomCIVProtocol {
    // MARK: - Split Operation (IC-7100 Specific)

    /// Read split operation status (IC-7100)
    /// Command: 0x0F
    /// Returns: 0x00=Split OFF, 0x01=Split ON, 0x10=Simplex, 0x11=DUP-, 0x12=DUP+
    public func readSplitStatusIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await readSplitStatusIC7100InTransaction()
        }
    }

    func readSplitStatusIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("readSplitStatusIC7100 is only available on IC-7100")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.split],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.command.count >= 1, response.data.count == 1 else {
            throw RigError.invalidResponse
        }
        return response.data[0]
    }

    // MARK: - Attenuator & Preamp (IC-7100 Specific)

    /// Set attenuator (IC-7100 specific: 0dB or 12dB only)
    /// Command: 0x11 [attenuation value]
    /// Values: 0x00=OFF, 0x12=12dB
    public func setAttenuatorIC7100(_ value: UInt8) async throws {
        try await withCATTransaction {
            try await setAttenuatorIC7100InTransaction(value)
        }
    }

    func setAttenuatorIC7100InTransaction(_ value: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setAttenuatorIC7100 is only available on IC-7100")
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

    /// Read attenuator setting (IC-7100)
    public func getAttenuatorIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getAttenuatorIC7100InTransaction()
        }
    }

    func getAttenuatorIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getAttenuatorIC7100 is only available on IC-7100")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.attenuator],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()

        // Command 0x11 is a single-byte command (no subcommand)
        // Standard format: command=[11], data=[value]
        guard response.command.count >= 1, response.data.count >= 1 else {
            throw RigError.invalidResponse
        }
        guard response.command[0] == CIVFrame.Command.attenuator else {
            throw RigError.invalidResponse
        }
        return response.data[0]
    }

    /// Set preamp (IC-7100 specific)
    /// Command: 0x16 0x02 [preamp code]
    /// Codes: 0x00=OFF, 0x01=ON/P.AMP1 (P.AMP2 not supported on IC-7100)
    public func setPreampIC7100(_ code: UInt8) async throws {
        try await withCATTransaction {
            try await setPreampIC7100InTransaction(code)
        }
    }

    func setPreampIC7100InTransaction(_ code: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setPreampIC7100 is only available on IC-7100")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [0x16, 0x02],
            data: [code]
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Preamp command rejected")
        }
    }

    /// Read preamp setting (IC-7100)
    public func getPreampIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getPreampIC7100InTransaction()
        }
    }

    func getPreampIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getPreampIC7100 is only available on IC-7100")
        }
        return try await getFunctionIC7100(0x02)
    }

    // MARK: - Voice Synthesizer (0x13)

    /// Announce frequency, mode, and S-meter by voice (IC-7100)
    /// Command: 0x13 0x00
    public func announceFrequencyModeAndSignalIC7100() async throws {
        try await withCATTransaction {
            try await announceFrequencyModeAndSignalIC7100InTransaction()
        }
    }

    func announceFrequencyModeAndSignalIC7100InTransaction() async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("announceFrequencyModeAndSignalIC7100 is only available on IC-7100")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [0x13, 0x00],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Voice announce command rejected")
        }
    }

    /// Announce frequency and S-meter by voice (IC-7100)
    /// Command: 0x13 0x01
    public func announceFrequencyAndSignalIC7100() async throws {
        try await withCATTransaction {
            try await announceFrequencyAndSignalIC7100InTransaction()
        }
    }

    func announceFrequencyAndSignalIC7100InTransaction() async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("announceFrequencyAndSignalIC7100 is only available on IC-7100")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [0x13, 0x01],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Voice announce command rejected")
        }
    }

    /// Announce mode by voice (IC-7100)
    /// Command: 0x13 0x02
    public func announceModeIC7100() async throws {
        try await withCATTransaction {
            try await announceModeIC7100InTransaction()
        }
    }

    func announceModeIC7100InTransaction() async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("announceModeIC7100 is only available on IC-7100")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [0x13, 0x02],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Voice announce command rejected")
        }
    }

}
