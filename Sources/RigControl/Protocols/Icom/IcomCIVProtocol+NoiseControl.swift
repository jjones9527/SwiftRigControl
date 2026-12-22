import Foundation

/// Noise Blanker and Noise Reduction control for Icom radios.
///
/// This extension provides a unified interface for controlling noise blanker and noise reduction
/// across different Icom radio models. Different radios have different capabilities:
///
/// ## Noise Blanker (NB)
/// - **IC-7600, IC-7300, IC-7610, IC-7851, IC-7800, IC-7700**: On/Off only
/// - **IC-9700, IC-7100, IC-705**: On/Off with level control (0-255)
///
/// ## Noise Reduction (NR)
/// - **IC-7600, IC-7300, IC-7610, IC-7851, IC-7800, IC-7700**: On/Off with level control (0-255)
/// - **IC-9700, IC-7100, IC-705**: On/Off with level control (0-255)
///
/// ## Commands
/// - **NB On/Off**: 0x16 0x22 [0x00=OFF, 0x01=ON]
/// - **NB Level**: 0x14 0x12 [level BCD] (IC-7100, IC-705)
/// - **NR On/Off**: 0x16 0x40 [0x00=OFF, 0x01=ON]
/// - **NR Level**: 0x14 0x06 [level BCD]
extension IcomCIVProtocol {
    // MARK: - Noise Blanker

    /// Set noise blanker configuration.
    ///
    /// Controls the impulse noise blanker which removes power line noise, ignition noise, and static crashes.
    ///
    /// - Parameter config: Desired noise blanker configuration
    /// - Throws: `RigError.invalidParameter` if level not supported on this radio
    /// - Throws: `RigError.commandFailed` if radio rejects the command
    public func setNoiseBlanker(_ config: NoiseBlanker) async throws {
        try await withCATTransaction {
            try await setNoiseBlankerInTransaction(config)
        }
    }

    func setNoiseBlankerInTransaction(_ config: NoiseBlanker) async throws {
        switch config {
        case .off:
            // Turn off NB using common command
            try await setNoiseBlankerInTransaction(false)

        case .enabled(let level):
            // First enable NB
            try await setNoiseBlankerInTransaction(true)

            // Then set level if provided and supported
            if let level = level {
                guard supportsNBLevel else {
                    throw RigError.invalidParameter("NB level control not supported on \(radioModel.rawValue)")
                }

                guard level >= 0 && level <= 255 else {
                    throw RigError.invalidParameter("NB level must be 0-255, got \(level)")
                }

                try await setNBLevel(UInt8(level))
            }
        }
    }

    /// Get current noise blanker configuration.
    ///
    /// - Returns: Current noise blanker configuration
    /// - Throws: `RigError.invalidResponse` if response is malformed
    public func getNoiseBlanker() async throws -> NoiseBlanker {
        try await withCATTransaction {
            try await getNoiseBlankerInTransaction()
        }
    }

    func getNoiseBlankerInTransaction() async throws -> NoiseBlanker {
        // Use the existing Boolean method from CommonCommands
        let enabled = try await getNoiseBlankerState()

        guard enabled else {
            return .off
        }

        // If enabled and radio supports level control, read the level
        if supportsNBLevel {
            let level = try await getNBLevel()
            return .enabled(level: Int(level))
        } else {
            return .enabled(level: nil)
        }
    }

    // MARK: - Noise Reduction

    /// Set noise reduction configuration.
    ///
    /// Controls the DSP noise reduction filter which reduces continuous background noise.
    ///
    /// - Parameter config: Desired noise reduction configuration
    /// - Throws: `RigError.invalidParameter` if level out of range
    /// - Throws: `RigError.commandFailed` if radio rejects the command
    public func setNoiseReduction(_ config: NoiseReduction) async throws {
        try await withCATTransaction {
            try await setNoiseReductionInTransaction(config)
        }
    }

    func setNoiseReductionInTransaction(_ config: NoiseReduction) async throws {
        if case .enabled = config {
            try requireG90LevelSupport("NR level")
        }
        switch config {
        case .off:
            // Turn off NR using common command
            try await setNoiseReductionInTransaction(false)

        case .enabled(let level):
            // Validate level range
            guard level >= 0 && level <= 255 else {
                throw RigError.invalidParameter("NR level must be 0-255, got \(level)")
            }

            // First enable NR
            try await setNoiseReductionInTransaction(true)

            // Then set the level (0-240 on the IC-R75, icom.c:3566-3572)
            let wire = radioModel == .icr75 ? (level * 240 + 127) / 255 : level
            try await setNRLevelInTransaction(UInt8(wire))
        }
    }

    /// Get current noise reduction configuration.
    ///
    /// - Returns: Current noise reduction configuration
    /// - Throws: `RigError.invalidResponse` if response is malformed
    public func getNoiseReduction() async throws -> NoiseReduction {
        try await withCATTransaction {
            try await getNoiseReductionInTransaction()
        }
    }

    func getNoiseReductionInTransaction() async throws -> NoiseReduction {
        try requireG90LevelSupport("NR level")
        // Use the existing Boolean method from CommonCommands
        let enabled = try await getNoiseReductionState()

        guard enabled else {
            return .off
        }

        // If enabled, read the level
        let wire = Int(try await getNRLevelInTransaction())
        return .enabled(level: radioModel == .icr75 ? min((wire * 255 + 120) / 240, 255) : wire)
    }

    /// Sets the NR level with `0x14 0x06` alone, leaving NR on or off.
    ///
    /// This is Hamlib's `RIG_LEVEL_NR`: the nearest code to `fraction × 255`,
    /// or `× 240` on the IC-R75 (`icom_level_code` and `icom_level_scale`,
    /// `icom.c:3405-3428` at 814b01163; upstream `fc2ef3320` replaced
    /// truncation). A fraction whose nearest code is off 0 ... 255 is refused.
    ///
    /// - Parameter fraction: NR level, 0.0–1.0
    /// - Throws: `RigError.invalidParameter` if `fraction` is out of
    ///   range, `RigError.commandFailed` if the radio rejects it
    public func setNoiseReductionLevel(_ fraction: Double) async throws {
        try await withCATTransaction {
            try await setNoiseReductionLevelInTransaction(fraction)
        }
    }

    func setNoiseReductionLevelInTransaction(_ fraction: Double) async throws {
        guard let code = HamlibLevelCode.code(for: fraction, scale: Int(nrWireMaximum)) else {
            throw RigError.invalidParameter("NR level must be 0.0-1.0, got \(fraction)")
        }
        try await setNRLevelInTransaction(UInt8(code))
    }

    /// Reads the NR level with `0x14 0x06`, whether or not NR is on.
    ///
    /// - Returns: NR level, 0.0–1.0 (`icom.c:4778-4784` on the IC-R75)
    /// - Throws: `RigError.invalidResponse` if the reply is malformed
    public func getNoiseReductionLevel() async throws -> Double {
        try await withCATTransaction {
            try await getNoiseReductionLevelInTransaction()
        }
    }

    func getNoiseReductionLevelInTransaction() async throws -> Double {
        min(Double(try await getNRLevelInTransaction()) / nrWireMaximum, 1)
    }

    /// Full scale of the `0x14 0x06` NR level: 240 on the IC-R75, 255
    /// elsewhere.
    private var nrWireMaximum: Double {
        radioModel == .icr75 ? 240 : 255
    }

    // MARK: - Private Helpers

    /// Whether this radio supports NB level control.
    private var supportsNBLevel: Bool {
        switch radioModel {
        case .ic9700, .ic7100, .ic705:
            return true
        case .ic7600, .ic7300, .ic7610, .ic7851, .ic7800, .ic7700:
            return false
        default:
            return false
        }
    }

    /// Set NB level (for radios that support it).
    private func setNBLevel(_ level: UInt8) async throws {
        switch radioModel {
        case .ic9700, .ic705:
            // These radios use the same NB level command as IC-7100
            // Command: 0x14 0x12 [level BCD]
            //
            // Use the shared BCDEncoding helper — Icom 0x14
            // levels are big-endian packed BCD ([hundreds,
            // tens-ones]). The earlier inlined math here
            // emitted bytes in reverse order *and* produced
            // invalid digits for levels > 99 (e.g. level=128
            // gave [0xC8, 0x01] — the 0xC nibble isn't a BCD
            // digit). The fix matches the IC-7100 path in
            // `setNBLevelIC7100` and `setNRLevel` —
            // `BCDEncoding.encodePower` is the canonical
            // encoder for these 0x14 level commands.
            let bcdLevel = BCDEncoding.encodePower(Int(level))
            let frame = CIVFrame(
                to: civAddress,
                command: [0x14, 0x12],
                data: bcdLevel
            )
            try await sendFrame(frame)
            let response = try await receiveFrame()
            guard response.isAck else {
                throw RigError.commandFailed("NB level command rejected")
            }

        case .ic7100:
            // Use existing IC-7100 specific method
            try await setNBLevelIC7100InTransaction(level)

        default:
            throw RigError.unsupportedOperation("NB level control not supported on \(radioModel.rawValue)")
        }
    }

    /// Get NB level (for radios that support it).
    private func getNBLevel() async throws -> UInt8 {
        switch radioModel {
        case .ic9700, .ic705:
            // Command: 0x14 0x12 (read).
            // Mirror the setter: use the shared
            // BCDEncoding helper. The earlier hand-rolled
            // decode here read the bytes in the wrong order
            // (treated data[0] as the tens/ones byte when the
            // radio actually emits hundreds first), so reads
            // appeared self-consistent with writes but were
            // off by a factor of 10/100 vs. what the radio
            // actually held.
            let frame = CIVFrame(
                to: civAddress,
                command: [0x14, 0x12],
                data: []
            )
            try await sendFrame(frame)
            let response = try await receiveFrame()
            guard response.command.count >= 2, response.data.count == 2 else {
                throw RigError.invalidResponse
            }
            return BCDEncoding.decodeLevel(response.data)

        case .ic7100:
            // Use existing IC-7100 specific method
            return try await getNBLevelIC7100InTransaction()

        default:
            throw RigError.unsupportedOperation("NB level control not supported on \(radioModel.rawValue)")
        }
    }
}

// MARK: - NR switch (Hamlib RIG_FUNC_NR)

extension IcomCIVProtocol: NoiseReductionSwitch {
    /// `16 40 0n` only; the `14 06` level is left alone (Hamlib `icom_set_func`).
    func setNoiseReductionSwitch(_ enabled: Bool) async throws {
        try await setNoiseReduction(enabled)
    }
}
