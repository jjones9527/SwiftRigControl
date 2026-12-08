import Foundation

extension IcomCIVProtocol {
    // MARK: - Level Controls (IC-7600 Specific, NOT in common)

    /// Set inner TWIN PBT (0-255) (IC-7600)
    /// Command: 0x14 0x07 [value BCD]
    public func setInnerPBTIC7600(_ value: Int) async throws {
        try await withCATTransaction {
            try await setInnerPBTIC7600InTransaction(value)
        }
    }

    func setInnerPBTIC7600InTransaction(_ value: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setInnerPBTIC7600 is only available on IC-7600")
        }
        try await setLevelIC7600(CIVFrame.SettingsCode.innerPBT, value: value)
    }

    /// Read inner TWIN PBT (IC-7600)
    public func getInnerPBTIC7600() async throws -> Int {
        try await withCATTransaction {
            try await getInnerPBTIC7600InTransaction()
        }
    }

    func getInnerPBTIC7600InTransaction() async throws -> Int {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getInnerPBTIC7600 is only available on IC-7600")
        }
        return try await getLevelIC7600(CIVFrame.SettingsCode.innerPBT)
    }

    /// Set outer TWIN PBT (0-255) (IC-7600)
    /// Command: 0x14 0x08 [value BCD]
    public func setOuterPBTIC7600(_ value: Int) async throws {
        try await withCATTransaction {
            try await setOuterPBTIC7600InTransaction(value)
        }
    }

    func setOuterPBTIC7600InTransaction(_ value: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setOuterPBTIC7600 is only available on IC-7600")
        }
        try await setLevelIC7600(CIVFrame.SettingsCode.outerPBT, value: value)
    }

    /// Read outer TWIN PBT (IC-7600)
    public func getOuterPBTIC7600() async throws -> Int {
        try await withCATTransaction {
            try await getOuterPBTIC7600InTransaction()
        }
    }

    func getOuterPBTIC7600InTransaction() async throws -> Int {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getOuterPBTIC7600 is only available on IC-7600")
        }
        return try await getLevelIC7600(CIVFrame.SettingsCode.outerPBT)
    }

    /// Set notch position (0-255) (IC-7600)
    /// Command: 0x14 0x0D [value BCD]
    public func setNotchPositionIC7600(_ value: Int) async throws {
        try await withCATTransaction {
            try await setNotchPositionIC7600InTransaction(value)
        }
    }

    func setNotchPositionIC7600InTransaction(_ value: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setNotchPositionIC7600 is only available on IC-7600")
        }
        try await setLevelIC7600(CIVFrame.SettingsCode.notchPosition, value: value)
    }

    /// Read notch position (IC-7600)
    public func getNotchPositionIC7600() async throws -> Int {
        try await withCATTransaction {
            try await getNotchPositionIC7600InTransaction()
        }
    }

    func getNotchPositionIC7600InTransaction() async throws -> Int {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getNotchPositionIC7600 is only available on IC-7600")
        }
        return try await getLevelIC7600(CIVFrame.SettingsCode.notchPosition)
    }

    /// Set compression level (0-255) (IC-7600)
    /// Command: 0x14 0x0E [value BCD]
    public func setCompLevelIC7600(_ value: Int) async throws {
        try await withCATTransaction {
            try await setCompLevelIC7600InTransaction(value)
        }
    }

    func setCompLevelIC7600InTransaction(_ value: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setCompLevelIC7600 is only available on IC-7600")
        }
        try await setLevelIC7600(CIVFrame.SettingsCode.compLevel, value: value)
    }

    /// Read compression level (IC-7600)
    public func getCompLevelIC7600() async throws -> Int {
        try await withCATTransaction {
            try await getCompLevelIC7600InTransaction()
        }
    }

    func getCompLevelIC7600InTransaction() async throws -> Int {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getCompLevelIC7600 is only available on IC-7600")
        }
        return try await getLevelIC7600(CIVFrame.SettingsCode.compLevel)
    }

    /// Set break-in delay (0-255) (IC-7600)
    /// Command: 0x14 0x0F [value BCD]
    public func setBreakInDelayIC7600(_ value: Int) async throws {
        try await withCATTransaction {
            try await setBreakInDelayIC7600InTransaction(value)
        }
    }

    func setBreakInDelayIC7600InTransaction(_ value: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setBreakInDelayIC7600 is only available on IC-7600")
        }
        try await setLevelIC7600(CIVFrame.SettingsCode.breakInDelay, value: value)
    }

    /// Read break-in delay (IC-7600)
    public func getBreakInDelayIC7600() async throws -> Int {
        try await withCATTransaction {
            try await getBreakInDelayIC7600InTransaction()
        }
    }

    func getBreakInDelayIC7600InTransaction() async throws -> Int {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getBreakInDelayIC7600 is only available on IC-7600")
        }
        return try await getLevelIC7600(CIVFrame.SettingsCode.breakInDelay)
    }

    /// Set balance (0-255) (IC-7600)
    /// Command: 0x14 0x10 [value BCD] (Hamlib S_LVL_BALANCE)
    public func setBalanceIC7600(_ value: Int) async throws {
        try await withCATTransaction {
            try await setBalanceIC7600InTransaction(value)
        }
    }

    func setBalanceIC7600InTransaction(_ value: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setBalanceIC7600 is only available on IC-7600")
        }
        try await setLevelIC7600(CIVFrame.SettingsCode.balance, value: value)
    }

    /// Read balance (IC-7600)
    public func getBalanceIC7600() async throws -> Int {
        try await withCATTransaction {
            try await getBalanceIC7600InTransaction()
        }
    }

    func getBalanceIC7600InTransaction() async throws -> Int {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getBalanceIC7600 is only available on IC-7600")
        }
        return try await getLevelIC7600(CIVFrame.SettingsCode.balance)
    }

    /// Set drive gain (0-255) (IC-7600)
    /// Command: 0x14 0x14 [value BCD] (Hamlib S_LVL_DRIVE)
    public func setDriveGainIC7600(_ value: Int) async throws {
        try await withCATTransaction {
            try await setDriveGainIC7600InTransaction(value)
        }
    }

    func setDriveGainIC7600InTransaction(_ value: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setDriveGainIC7600 is only available on IC-7600")
        }
        try await setLevelIC7600(CIVFrame.SettingsCode.driveGain, value: value)
    }

    /// Read drive gain (IC-7600)
    public func getDriveGainIC7600() async throws -> Int {
        try await withCATTransaction {
            try await getDriveGainIC7600InTransaction()
        }
    }

    func getDriveGainIC7600InTransaction() async throws -> Int {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getDriveGainIC7600 is only available on IC-7600")
        }
        return try await getLevelIC7600(CIVFrame.SettingsCode.driveGain)
    }

    /// Set brightness level (0-255) (IC-7600)
    /// Command: 0x14 0x19 [value BCD] (Hamlib S_LVL_BRIGHT)
    public func setBrightLevelIC7600(_ value: Int) async throws {
        try await withCATTransaction {
            try await setBrightLevelIC7600InTransaction(value)
        }
    }

    func setBrightLevelIC7600InTransaction(_ value: Int) async throws {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("setBrightLevelIC7600 is only available on IC-7600")
        }
        try await setLevelIC7600(CIVFrame.SettingsCode.brightLevel, value: value)
    }

    /// Read brightness level (IC-7600)
    public func getBrightLevelIC7600() async throws -> Int {
        try await withCATTransaction {
            try await getBrightLevelIC7600InTransaction()
        }
    }

    func getBrightLevelIC7600InTransaction() async throws -> Int {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getBrightLevelIC7600 is only available on IC-7600")
        }
        return try await getLevelIC7600(CIVFrame.SettingsCode.brightLevel)
    }

    // MARK: - Meter Readings (IC-7600 Specific)

    /// Read squelch condition (IC-7600)
    /// Command: 0x15 0x01
    public func getSquelchConditionIC7600() async throws -> Bool {
        try await withCATTransaction {
            try await getSquelchConditionIC7600InTransaction()
        }
    }

    func getSquelchConditionIC7600InTransaction() async throws -> Bool {
        guard radioModel == .ic7600 else {
            throw RigError.unsupportedOperation("getSquelchConditionIC7600 is only available on IC-7600")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.readLevel, CIVFrame.LevelRead.squelch],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()

        // Squelch condition replies with 1 value byte: 0x00=closed,
        // 0x01=open. Per Hamlib `icom_get_dcd` (icom.c:5531). The
        // IC-7600 returns `cmd=[0x15], data=[0x01, value]` — i.e.
        // the sub-command echo lives in the data field with the
        // 1-byte value immediately after. Real-hardware capture
        // (2026-05-29): `FE FE E0 7A 15 01 01 FD`.
        if response.command.count == 1 && response.data.count >= 2 {
            guard response.command[0] == CIVFrame.Command.readLevel,
                  response.data[0] == CIVFrame.LevelRead.squelch else {
                throw RigError.invalidResponse
            }
            return response.data[1] != 0x00
        } else if response.command.count >= 2 && response.data.count >= 1 {
            // Standard format some Icoms use: `cmd=[15,01], data=[value]`.
            guard response.command[0] == CIVFrame.Command.readLevel,
                  response.command[1] == CIVFrame.LevelRead.squelch else {
                throw RigError.invalidResponse
            }
            return response.data[0] != 0x00
        } else {
            throw RigError.invalidResponse
        }
    }


}
