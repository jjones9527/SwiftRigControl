import Foundation

extension IcomCIVProtocol {
    // MARK: - CATProtocol Conformance (Int-typed bridge)

    /// `CATProtocol` conformance — delegates to `setAFLevel(_:)` using `UInt8` clamping.
    public func setAFGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setAFGainInTransaction(level)
        }
    }

    func setAFGainInTransaction(_ level: Int) async throws {
        try await setAFLevelInTransaction(UInt8(clamping: max(0, min(255, level))))
    }

    /// `CATProtocol` conformance — delegates to `getAFLevel()`.
    public func getAFGain() async throws -> Int {
        try await withCATTransaction {
            try await getAFGainInTransaction()
        }
    }

    func getAFGainInTransaction() async throws -> Int {
        Int(try await getAFLevelInTransaction())
    }

    /// `CATProtocol` conformance — delegates to `setRFGain(_:UInt8)` using `UInt8` clamping.
    public func setRFGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setRFGainInTransaction(level)
        }
    }

    func setRFGainInTransaction(_ level: Int) async throws {
        try await setRFGainInTransaction(UInt8(clamping: max(0, min(255, level))))
    }

    /// `CATProtocol` conformance — delegates to `getRFGain() -> UInt8`.
    public func getRFGain() async throws -> Int {
        try await withCATTransaction {
            try await getRFGainInTransaction()
        }
    }

    func getRFGainInTransaction() async throws -> Int {
        let raw: UInt8 = try await getRFGainInTransaction()
        return Int(raw)
    }

    /// `CATProtocol` conformance — delegates to `setSquelch(_:UInt8)` using `UInt8` clamping.
    public func setSquelch(_ level: Int) async throws {
        try await withCATTransaction {
            try await setSquelchInTransaction(level)
        }
    }

    func setSquelchInTransaction(_ level: Int) async throws {
        try await setSquelchInTransaction(UInt8(clamping: max(0, min(255, level))))
    }

    /// `CATProtocol` conformance — delegates to `getSquelch() -> UInt8`.
    public func getSquelch() async throws -> Int {
        try await withCATTransaction {
            try await getSquelchInTransaction()
        }
    }

    func getSquelchInTransaction() async throws -> Int {
        let raw: UInt8 = try await getSquelchInTransaction()
        return Int(raw)
    }

    // MARK: - Preamp (CATProtocol conformance)

    /// Sets the preamplifier stage via CI-V command `0x16 0x02`.
    ///
    /// - Parameter level: 0 = off, 1 = Preamp 1, 2 = Preamp 2
    public func setPreamp(_ level: Int) async throws {
        try await withCATTransaction {
            try await setPreampInTransaction(level)
        }
    }

    func setPreampInTransaction(_ level: Int) async throws {
        try requirePreampCATSupport()
        if radioModel == .icr8600, !(0...1).contains(level) {
            throw RigError.invalidParameter("IC-R8600 preamp must be off or on")
        }
        let code: UInt8
        switch level {
        case 0:  code = CIVFrame.PreampCode.off
        case 1:  code = CIVFrame.PreampCode.preamp1
        case 2:  code = CIVFrame.PreampCode.preamp2
        default: throw RigError.invalidParameter("Preamp level must be 0, 1, or 2")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.function, CIVFrame.FunctionCode.preamp],
            data: [code]
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else { throw RigError.commandFailed("Set preamp rejected") }
    }

    /// Gets the current preamplifier stage (0 = off, 1 = Preamp 1, 2 = Preamp 2).
    public func getPreamp() async throws -> Int {
        try await withCATTransaction {
            try await getPreampInTransaction()
        }
    }

    func getPreampInTransaction() async throws -> Int {
        try requirePreampCATSupport()
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.function, CIVFrame.FunctionCode.preamp],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        let payload = response.command + response.data
        guard payload.count == 3, Array(payload.prefix(2)) == [0x16, 0x02] else {
            throw RigError.invalidResponse
        }
        let byte = payload[2]
        if radioModel == .icr8600, byte > 1 { throw RigError.invalidResponse }
        switch byte {
        case CIVFrame.PreampCode.off:     return 0
        case CIVFrame.PreampCode.preamp1: return 1
        case CIVFrame.PreampCode.preamp2: return 2
        default: throw RigError.invalidResponse
        }
    }

    private func requirePreampCATSupport() throws {
        // The original IC-706 CI-V command table ends at 0x10 and does
        // not list the 0x16 preamp command present on the later MKIIG.
        guard radioModel != .ic706 else {
            throw RigError.unsupportedOperation("Preamp CAT control is not documented for the IC-706")
        }
    }

    // MARK: - Attenuator (CATProtocol conformance)

    /// Sets the front-end attenuator via CI-V command `0x11`.
    ///
    /// Valid dB values vary by model:
    /// - IC-7100, IC-705: 0, 6, 12, 18
    /// - IC-7300, IC-7610, IC-7851, IC-7800: 0, 10, 20
    /// - IC-9700: 0, 3, 6, 9, 12
    /// - IC-7760: 0, 6, 12, 18, 24, 30, 36, 45 (Hamlib `ic7760.c:326` at
    ///   814b01163; `icom.c:3878-3883` sends the dB as BCD)
    public func setAttenuator(_ dB: Int) async throws {
        try await withCATTransaction {
            try await setAttenuatorInTransaction(dB)
        }
    }

    func setAttenuatorInTransaction(_ dB: Int) async throws {
        if radioModel == .icr30, ![0, 15, 30, 45].contains(dB) {
            throw RigError.invalidParameter("Unsupported IC-R30 attenuator level: \(dB) dB")
        }
        if radioModel == .icr8600, ![0, 10, 20, 30].contains(dB) {
            throw RigError.invalidParameter("Unsupported IC-R8600 attenuator level: \(dB) dB")
        }
        let code: UInt8
        switch dB {
        case 0:  code = CIVFrame.AttenuatorCode.off
        case 3:  code = CIVFrame.AttenuatorCode.dB3
        case 6:  code = CIVFrame.AttenuatorCode.dB6
        case 9:  code = CIVFrame.AttenuatorCode.dB9
        case 10: code = CIVFrame.AttenuatorCode.dB10
        case 12: code = CIVFrame.AttenuatorCode.dB12
        case 15 where radioModel == .icr30: code = 0x15
        case 18: code = CIVFrame.AttenuatorCode.dB18
        case 20: code = CIVFrame.AttenuatorCode.dB20
        case 30: code = CIVFrame.AttenuatorCode.dB30
        // The IC-7760's 3 dB steps above 18 dB (ic7760.c:326), as BCD dB.
        case 24 where radioModel == .ic7760: code = 0x24
        case 36 where radioModel == .ic7760: code = 0x36
        case 45 where radioModel == .icr30 || radioModel == .ic7760: code = 0x45
        default: throw RigError.invalidParameter("Unsupported attenuator level: \(dB) dB")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.attenuator],
            data: [code]
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else { throw RigError.commandFailed("Set attenuator rejected") }
    }

    /// Gets the current attenuator level in dB (0 = off).
    public func getAttenuator() async throws -> Int {
        try await withCATTransaction {
            try await getAttenuatorInTransaction()
        }
    }

    func getAttenuatorInTransaction() async throws -> Int {
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.attenuator],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard let byte = response.data.first else { throw RigError.invalidResponse }
        if radioModel == .icr8600 {
            guard response.command == [CIVFrame.Command.attenuator], response.data.count == 1 else { throw RigError.invalidResponse }
            switch byte {
            case 0x00: return 0
            case 0x10: return 10
            case 0x20: return 20
            case 0x30: return 30
            default: throw RigError.invalidResponse
            }
        }
        if radioModel == .icr30 {
            guard response.command == [CIVFrame.Command.attenuator], response.data.count == 1 else { throw RigError.invalidResponse }
            switch byte {
            case 0x00: return 0
            case 0x15: return 15
            case 0x30: return 30
            case 0x45: return 45
            default: throw RigError.invalidResponse
            }
        }
        switch byte {
        case CIVFrame.AttenuatorCode.off:  return 0
        case CIVFrame.AttenuatorCode.dB3:  return 3
        case CIVFrame.AttenuatorCode.dB6:  return 6
        case CIVFrame.AttenuatorCode.dB9:  return 9
        case CIVFrame.AttenuatorCode.dB10: return 10
        case CIVFrame.AttenuatorCode.dB12: return 12
        case CIVFrame.AttenuatorCode.dB18: return 18
        case CIVFrame.AttenuatorCode.dB20: return 20
        case CIVFrame.AttenuatorCode.dB30: return 30
        // The reply is the dB in BCD (icom.c:4938 at 814b01163).
        case 0x24 where radioModel == .ic7760: return 24
        case 0x36 where radioModel == .ic7760: return 36
        case 0x45 where radioModel == .ic7760: return 45
        default: throw RigError.invalidResponse
        }
    }

    // MARK: - Power State (CATProtocol conformance)

    /// Powers the radio on or places it in standby via CI-V command `0x18`.
    ///
    /// Most Icom radios support power-off (standby) via CI-V.
    /// Power-on via CI-V requires an active RS-232/CI-V connection and is model-dependent.
    public func setPowerState(_ on: Bool) async throws {
        try await withCATTransaction {
            try await setPowerStateInTransaction(on)
        }
    }

    // Hamlib turns transaction retries off for power on/off and the
    // power probe (`icom.c:8421`, `8640` at `ba5c3640c`).
    func setPowerStateInTransaction(_ on: Bool) async throws {
        try await withoutExchangeRetries { try await sendPowerState(on) }
    }

    private func sendPowerState(_ on: Bool) async throws {
        let frame = CIVFrame(
            to: civAddress,
            command: [0x18],
            data: [on ? 0x01 : 0x00]
        )
        try await sendFrame(frame)
        // Some radios don't ACK power-off (they power off immediately).
        // Attempt to read the response; ignore timeout for power-off.
        if let response = try? await receiveFrame(), response.isNak {
            throw RigError.commandFailed("Power state command rejected")
        }
    }

    /// Returns `true` if the radio is powered on by probing with a
    /// frequency read on VFO A.
    ///
    /// Matches Hamlib `icom_get_powerstat` (`icom.c:8271`) which
    /// invokes `rig_get_freq(rig, RIG_VFO_A, &freq)` for the
    /// IC-9700 / IC-7300 / IC-705 / IC-7100 / IC-7600 / IC-7610 /
    /// IC-7700 / IC-7800 / IC-785X / IC-905 / IC-2730 family: a
    /// successful frequency read means power is ON, a timeout means
    /// OFF.  Going through the full ``getFrequency(vfo:)`` path
    /// (rather than sending a bare `0x03` frame) ensures the
    /// per-radio VFO-selection dance runs for models that need it
    /// (`requiresVFOSelection` = true), matching Hamlib's behaviour
    /// exactly.
    ///
    /// - Returns: `true` if the radio responds, `false` on timeout.
    public func getPowerState() async throws -> Bool {
        try await withCATTransaction {
            try await getPowerStateInTransaction()
        }
    }

    func getPowerStateInTransaction() async throws -> Bool {
        do {
            _ = try await withoutExchangeRetries { try await getFrequencyInTransaction(vfo: .a) }
            return true
        } catch RigError.timeout {
            return false
        }
    }

    // MARK: - CW Keyer Speed

    /// Set CW keying speed.
    ///
    /// Controls the dot/dash timing for CW keying (WPM).
    ///
    /// **Command**: `0x14 0x0C [speed BCD]`
    ///
    /// **Radios**: IC-7100, IC-7600, IC-9700 (identical, 0-255 range = 6-48 WPM)
    ///
    /// - Parameter speed: Speed level (0=6 WPM, 255=48 WPM)
    /// - Throws: `RigError.commandFailed` if radio rejects the value
    public func setKeySpeed(_ speed: UInt8) async throws {
        try await withCATTransaction {
            try await setKeySpeedInTransaction(speed)
        }
    }

    func setKeySpeedInTransaction(_ speed: UInt8) async throws {
        let bcdSpeed = BCDEncoding.encodePower(Int(speed))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x0C],
            data: bcdSpeed
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Key speed command rejected")
        }
    }

    /// Read CW keying speed.
    ///
    /// **Command**: `0x14 0x0C` (read)
    ///
    /// **Radios**: IC-7100, IC-7600, IC-9700 (identical)
    ///
    /// - Returns: Current speed level (0-255, mapping to 6-48 WPM)
    /// - Throws: `RigError.invalidResponse` if response is malformed
    public func getKeySpeed() async throws -> UInt8 {
        try await withCATTransaction {
            try await getKeySpeedInTransaction()
        }
    }

    func getKeySpeedInTransaction() async throws -> UInt8 {
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x0C],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.command.count >= 2, response.data.count == 2 else {
            throw RigError.invalidResponse
        }
        return BCDEncoding.decodeLevel(response.data)
    }


}
