import Foundation

// MARK: - Secondary levels (v1.1 parity)
//
// All levels use the 0x14 command family (S_LVL_*), per
// `rigs/icom/icom_defs.h:270-281` at ba5c3640c:
//
//   0x14 0x04 — IF shift          (RIG_LEVEL_IF)
//   0x14 0x0B — mic gain           (RIG_LEVEL_MICGAIN)
//   0x14 0x0E — compressor level   (RIG_LEVEL_COMP)
//   0x14 0x15 — monitor gain       (RIG_LEVEL_MONITOR_GAIN)
//   0x14 0x16 — VOX gain           (RIG_LEVEL_VOXGAIN; `1A 02` on the IC-910H)
//
// All values are BCD-encoded 0-255 (we expose 0-100 to callers,
// matching how the rest of the level surface works).
//
// Mic gain, compressor, monitor and VOX gain send the nearest code to
// `percent / 100 × 255`, as Hamlib's icom_set_level sends a 0..1 level
// (`icom_level_code`, `icom.c:3405-3418`, used at `icom.c:3781` at
// ba5c3640c), and read back the nearest percent of `code / 255`
// (`icom.c:4942`), so every percentage reads back as itself. A percentage
// outside 0 ... 100 is refused. Through v1.5.0 both directions truncated
// and out-of-range values were clamped: 50% went out as `01 27` and read
// back as 49%. IF shift is not a 0..1 level in Hamlib (RIG_LEVEL_IF is the
// raw knob position on Icom) and keeps the old 0-100 mapping.
//
// VOX *delay* is a quirky one — Hamlib uses a custom encoding
// per radio (some take seconds, some take a raw delay index).
// We expose the raw byte index here; per-radio normalisation can
// follow later if a real user asks for it.

extension IcomCIVProtocol {

    public func setMicGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setMicGainInTransaction(level)
        }
    }

    func setMicGainInTransaction(_ level: Int) async throws {
        try await setPercentLevel(.micGain, percent: level, label: "mic gain")
    }

    public func getMicGain() async throws -> Int {
        try await withCATTransaction {
            try await getMicGainInTransaction()
        }
    }

    func getMicGainInTransaction() async throws -> Int {
        try await percentLevel(.micGain, label: "mic gain")
    }

    public func setCompressorLevel(_ level: Int) async throws {
        try await withCATTransaction {
            try await setCompressorLevelInTransaction(level)
        }
    }

    func setCompressorLevelInTransaction(_ level: Int) async throws {
        try requireG90LevelSupport("compressor level")
        try await setPercentLevel(.compressor, percent: level, label: "compressor level")
    }

    public func getCompressorLevel() async throws -> Int {
        try await withCATTransaction {
            try await getCompressorLevelInTransaction()
        }
    }

    func getCompressorLevelInTransaction() async throws -> Int {
        try requireG90LevelSupport("compressor level")
        return try await percentLevel(.compressor, label: "compressor level")
    }

    public func setMonitorGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setMonitorGainInTransaction(level)
        }
    }

    func setMonitorGainInTransaction(_ level: Int) async throws {
        try await setPercentLevel(.monitorGain, percent: level, label: "monitor gain")
    }

    public func getMonitorGain() async throws -> Int {
        try await withCATTransaction {
            try await getMonitorGainInTransaction()
        }
    }

    func getMonitorGainInTransaction() async throws -> Int {
        try await percentLevel(.monitorGain, label: "monitor gain")
    }

    public func setVOXGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setVOXGainInTransaction(level)
        }
    }

    func setVOXGainInTransaction(_ level: Int) async throws {
        try await setPercentLevel(.voxGain, percent: level, label: "VOX gain")
    }

    public func getVOXGain() async throws -> Int {
        try await withCATTransaction {
            try await getVOXGainInTransaction()
        }
    }

    func getVOXGainInTransaction() async throws -> Int {
        try await percentLevel(.voxGain, label: "VOX gain")
    }

    // VOX delay: IcomCIVProtocol+VOXDelay.swift.

    public func setIFShift(_ level: Int) async throws {
        try await withCATTransaction {
            try await setIFShiftInTransaction(level)
        }
    }

    func setIFShiftInTransaction(_ level: Int) async throws {
        try await setLevel(subCmd: 0x04, level: level, label: "IF shift")
    }

    public func getIFShift() async throws -> Int {
        try await withCATTransaction {
            try await getIFShiftInTransaction()
        }
    }

    func getIFShiftInTransaction() async throws -> Int {
        try await getLevel(subCmd: 0x04, label: "IF shift")
    }

    // The G90 manual's CI-V table does not list NR or compressor levels;
    // undocumented level reads can return a fixed value rather than an error.
    func requireG90LevelSupport(_ label: String) throws {
        guard radioModel != .xieguG90 else {
            throw RigError.unsupportedOperation("\(label) is not documented for the Xiegu G90")
        }
    }

    // MARK: - Private helpers

    /// Sends `percent` as the nearest code on the level's command.
    private func setPercentLevel(_ level: HamlibLevel, percent: Int, label: String) async throws {
        guard (0...100).contains(percent), let code = HamlibLevelCode.code(for: Double(percent) / 100) else {
            throw RigError.invalidParameter("\(label) must be 0 ... 100 (got \(percent))")
        }
        let (command, prefix) = try hamlibLevelAddress(level)
        try await sendFrame(CIVFrame(to: civAddress, command: command, data: prefix + Self.encodeBCD(code, digits: 4)))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected \(label) command")
        }
    }

    /// Reads the level's code as the nearest percent.
    private func percentLevel(_ level: HamlibLevel, label: String) async throws -> Int {
        let (command, prefix) = try hamlibLevelAddress(level)
        try await sendFrame(CIVFrame(to: civAddress, command: command, data: prefix))
        let response = try await receiveFrame()
        guard response.command == command, response.data.count == prefix.count + 2,
              Array(response.data.prefix(prefix.count)) == prefix else {
            throw RigError.invalidResponse
        }
        return Self.percent(fromLevelCode: try Self.decodeBCD(Array(response.data.dropFirst(prefix.count))))
    }

    /// The nearest whole percent to `code / 255`. Codes are 2.55 percent
    /// apart, so no code is exactly half-way and the nearest code to a
    /// percentage always reads back as that percentage.
    static func percent(fromLevelCode code: Int) -> Int {
        (code * 100 + 127) / 255
    }

    // IF shift only: the pre-v1.6.0 0-100 mapping, clamped and truncated.
    private func setLevel(subCmd: UInt8, level: Int, label: String) async throws {
        let clamped = min(max(level, 0), 100)
        let scaled = (clamped * 255) / 100
        let bcd = BCDEncoding.encodePower(scaled)
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, subCmd],
            data: bcd
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Radio rejected \(label) command")
        }
    }

    private func getLevel(subCmd: UInt8, label: String) async throws -> Int {
        let frame = CIVFrame(
            to: civAddress,
            command: [0x14, subCmd],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.command.count >= 2, response.data.count == 2 else {
            throw RigError.invalidResponse
        }
        let scaled = BCDEncoding.decodePower(response.data)
        return (scaled * 100) / 255
    }
}
