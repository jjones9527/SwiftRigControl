import Foundation

extension IcomCIVProtocol {

    // MARK: - Level Controls (IC-7100 Specific, NOT in common)

    /// Set inner Twin PBT position (0-255) (IC-7100)
    /// Command: 0x14 0x07 [position BCD]
    /// Position: 0=Cut higher, 128=center, 255=Cut lower
    public func setInnerPBTIC7100(_ position: UInt8) async throws {
        try await withCATTransaction {
            try await setInnerPBTIC7100InTransaction(position)
        }
    }

    func setInnerPBTIC7100InTransaction(_ position: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setInnerPBTIC7100 is only available on IC-7100")
        }
        let bcdPosition = BCDEncoding.encodePower(Int(position))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x07],
            data: bcdPosition
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Inner PBT command rejected")
        }
    }

    /// Read inner Twin PBT position (IC-7100)
    public func getInnerPBTIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getInnerPBTIC7100InTransaction()
        }
    }

    func getInnerPBTIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getInnerPBTIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x07)
        return UInt8(clamping: value)
    }

    /// Set outer Twin PBT position (0-255) (IC-7100)
    /// Command: 0x14 0x08 [position BCD]
    public func setOuterPBTIC7100(_ position: UInt8) async throws {
        try await withCATTransaction {
            try await setOuterPBTIC7100InTransaction(position)
        }
    }

    func setOuterPBTIC7100InTransaction(_ position: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setOuterPBTIC7100 is only available on IC-7100")
        }
        let bcdPosition = BCDEncoding.encodePower(Int(position))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x08],
            data: bcdPosition
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Outer PBT command rejected")
        }
    }

    /// Read outer Twin PBT position (IC-7100)
    public func getOuterPBTIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getOuterPBTIC7100InTransaction()
        }
    }

    func getOuterPBTIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getOuterPBTIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x08)
        return UInt8(clamping: value)
    }

    /// Set notch position (0-255) (IC-7100)
    /// Command: 0x14 0x0D [position BCD]
    /// Position: 0=lowest, 128=center, 255=highest
    public func setNotchPositionIC7100(_ position: UInt8) async throws {
        try await withCATTransaction {
            try await setNotchPositionIC7100InTransaction(position)
        }
    }

    func setNotchPositionIC7100InTransaction(_ position: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setNotchPositionIC7100 is only available on IC-7100")
        }
        let bcdPosition = BCDEncoding.encodePower(Int(position))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x0D],
            data: bcdPosition
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Notch position command rejected")
        }
    }

    /// Read notch position (IC-7100)
    public func getNotchPositionIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getNotchPositionIC7100InTransaction()
        }
    }

    func getNotchPositionIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getNotchPositionIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x0D)
        return UInt8(clamping: value)
    }

    /// Set compression level (0-255) (IC-7100)
    /// Command: 0x14 0x0E [level BCD]
    /// Level: 0=0, 255=10
    public func setCompLevelIC7100(_ level: UInt8) async throws {
        try await withCATTransaction {
            try await setCompLevelIC7100InTransaction(level)
        }
    }

    func setCompLevelIC7100InTransaction(_ level: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setCompLevelIC7100 is only available on IC-7100")
        }
        let bcdLevel = BCDEncoding.encodePower(Int(level))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x0E],
            data: bcdLevel
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Compression level command rejected")
        }
    }

    /// Read compression level (IC-7100)
    public func getCompLevelIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getCompLevelIC7100InTransaction()
        }
    }

    func getCompLevelIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getCompLevelIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x0E)
        return UInt8(clamping: value)
    }

    /// Set break-in delay (0-255) (IC-7100)
    /// Command: 0x14 0x0F [delay BCD]
    /// Delay: 0=2.0d, 255=13.0d
    public func setBreakInDelayIC7100(_ delay: UInt8) async throws {
        try await withCATTransaction {
            try await setBreakInDelayIC7100InTransaction(delay)
        }
    }

    func setBreakInDelayIC7100InTransaction(_ delay: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setBreakInDelayIC7100 is only available on IC-7100")
        }
        let bcdDelay = BCDEncoding.encodePower(Int(delay))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x0F],
            data: bcdDelay
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Break-in delay command rejected")
        }
    }

    /// Read break-in delay (IC-7100)
    public func getBreakInDelayIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getBreakInDelayIC7100InTransaction()
        }
    }

    func getBreakInDelayIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getBreakInDelayIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x0F)
        return UInt8(clamping: value)
    }

    /// Set NB level (0-255) (IC-7100)
    /// Command: 0x14 0x12 [level BCD]
    public func setNBLevelIC7100(_ level: UInt8) async throws {
        try await withCATTransaction {
            try await setNBLevelIC7100InTransaction(level)
        }
    }

    func setNBLevelIC7100InTransaction(_ level: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setNBLevelIC7100 is only available on IC-7100")
        }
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
    }

    /// Read NB level (IC-7100)
    public func getNBLevelIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getNBLevelIC7100InTransaction()
        }
    }

    func getNBLevelIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getNBLevelIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x12)
        return UInt8(clamping: value)
    }

    /// Set monitor gain (0-255) (IC-7100)
    /// Command: 0x14 0x15 [gain BCD]
    public func setMonitorGainIC7100(_ gain: UInt8) async throws {
        try await withCATTransaction {
            try await setMonitorGainIC7100InTransaction(gain)
        }
    }

    func setMonitorGainIC7100InTransaction(_ gain: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setMonitorGainIC7100 is only available on IC-7100")
        }
        let bcdGain = BCDEncoding.encodePower(Int(gain))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x15],
            data: bcdGain
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Monitor gain command rejected")
        }
    }

    /// Read monitor gain (IC-7100)
    public func getMonitorGainIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getMonitorGainIC7100InTransaction()
        }
    }

    func getMonitorGainIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getMonitorGainIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x15)
        return UInt8(clamping: value)
    }

    /// Set VOX gain (0-255) (IC-7100)
    /// Command: 0x14 0x16 [gain BCD]
    public func setVoxGainIC7100(_ gain: UInt8) async throws {
        try await withCATTransaction {
            try await setVoxGainIC7100InTransaction(gain)
        }
    }

    func setVoxGainIC7100InTransaction(_ gain: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setVoxGainIC7100 is only available on IC-7100")
        }
        let bcdGain = BCDEncoding.encodePower(Int(gain))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x16],
            data: bcdGain
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("VOX gain command rejected")
        }
    }

    /// Read VOX gain (IC-7100)
    public func getVoxGainIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getVoxGainIC7100InTransaction()
        }
    }

    func getVoxGainIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getVoxGainIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x16)
        return UInt8(clamping: value)
    }

    /// Set anti-VOX gain (0-255) (IC-7100)
    /// Command: 0x14 0x17 [gain BCD]
    public func setAntiVoxGainIC7100(_ gain: UInt8) async throws {
        try await withCATTransaction {
            try await setAntiVoxGainIC7100InTransaction(gain)
        }
    }

    func setAntiVoxGainIC7100InTransaction(_ gain: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setAntiVoxGainIC7100 is only available on IC-7100")
        }
        let bcdGain = BCDEncoding.encodePower(Int(gain))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x17],
            data: bcdGain
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Anti-VOX gain command rejected")
        }
    }

    /// Read anti-VOX gain (IC-7100)
    public func getAntiVoxGainIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getAntiVoxGainIC7100InTransaction()
        }
    }

    func getAntiVoxGainIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getAntiVoxGainIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x17)
        return UInt8(clamping: value)
    }

    /// Set LCD contrast (0-255) (IC-7100)
    /// Command: 0x14 0x18 [contrast BCD]
    public func setLCDContrastIC7100(_ contrast: UInt8) async throws {
        try await withCATTransaction {
            try await setLCDContrastIC7100InTransaction(contrast)
        }
    }

    func setLCDContrastIC7100InTransaction(_ contrast: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setLCDContrastIC7100 is only available on IC-7100")
        }
        let bcdContrast = BCDEncoding.encodePower(Int(contrast))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x18],
            data: bcdContrast
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("LCD contrast command rejected")
        }
    }

    /// Read LCD contrast (IC-7100)
    public func getLCDContrastIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getLCDContrastIC7100InTransaction()
        }
    }

    func getLCDContrastIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getLCDContrastIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x18)
        return UInt8(clamping: value)
    }

    /// Set LCD backlight (0-255) (IC-7100)
    /// Command: 0x14 0x19 [backlight BCD]
    public func setLCDBacklightIC7100(_ backlight: UInt8) async throws {
        try await withCATTransaction {
            try await setLCDBacklightIC7100InTransaction(backlight)
        }
    }

    func setLCDBacklightIC7100InTransaction(_ backlight: UInt8) async throws {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("setLCDBacklightIC7100 is only available on IC-7100")
        }
        let bcdBacklight = BCDEncoding.encodePower(Int(backlight))
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, 0x19],
            data: bcdBacklight
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("LCD backlight command rejected")
        }
    }

    /// Read LCD backlight (IC-7100)
    public func getLCDBacklightIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getLCDBacklightIC7100InTransaction()
        }
    }

    func getLCDBacklightIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getLCDBacklightIC7100 is only available on IC-7100")
        }
        let value = try await getLevelIC7100(0x19)
        return UInt8(clamping: value)
    }

    // See IcomCIVProtocol+IC7100Meters.swift.

}
