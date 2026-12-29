import Foundation

// MARK: - Secondary level controls (v1.1 parity)

extension RigController {

    /// Sets microphone gain, 0-100 percent.
    ///
    /// On Icom and Xiegu (CI-V) the percentage goes out as the nearest
    /// 0-255 code, as Hamlib sends `L MICGAIN <percent / 100>`
    /// (`icom_level_code`, `icom.c:3405-3418` at ba5c3640c): 50% is `01 28`.
    /// Other families scale it to their own wire range.
    ///
    /// ```swift
    /// try await rig.setMicGain(50)
    /// let gain = try await rig.micGain()   // 50
    /// ```
    /// - Parameter level: The gain, 0 ... 100.
    /// - Throws: `RigError.notConnected`; `RigError.unsupportedOperation` if the
    ///   radio has no mic gain control; on Icom/Xiegu, `RigError.invalidParameter`
    ///   for a level outside 0 ... 100, before anything is sent; or a protocol error.
    public func setMicGain(_ level: Int) async throws {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsMicGain).self, named: "Mic gain")
        try await p.setMicGain(level)
    }

    /// Reads microphone gain, 0-100 percent. On Icom/Xiegu this is the nearest
    /// percentage to the radio's 0-255 code, so a value set with
    /// ``setMicGain(_:)`` reads back unchanged.
    ///
    /// - Returns: The gain, 0 ... 100.
    /// - Throws: `RigError.notConnected`, `RigError.unsupportedOperation`, or a
    ///   protocol error.
    public func micGain() async throws -> Int {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsMicGain).self, named: "Mic gain")
        return try await p.getMicGain()
    }

    /// Sets the speech compressor *level*, 0-100 percent. Distinct from
    /// the on/off toggle — see ``setFunction(_:enabled:)`` with
    /// ``RigFunction/compressor``.
    ///
    /// On Icom and Xiegu (CI-V) the percentage goes out as the nearest
    /// 0-255 code (50% is `01 28`), as Hamlib sends `L COMP`.
    ///
    /// ```swift
    /// try await rig.setFunction(.compressor, enabled: true)
    /// try await rig.setCompressorLevel(40)
    /// ```
    /// - Parameter level: The level, 0 ... 100.
    /// - Throws: `RigError.notConnected`; `RigError.unsupportedOperation` if the
    ///   radio has no compressor level; on Icom/Xiegu, `RigError.invalidParameter`
    ///   for a level outside 0 ... 100, before anything is sent; or a protocol error.
    public func setCompressorLevel(_ level: Int) async throws {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsCompressorLevel).self, named: "Compressor level")
        try await p.setCompressorLevel(level)
    }

    /// Reads the compressor level, 0-100 percent (on Icom/Xiegu, the nearest
    /// percentage to the radio's 0-255 code).
    ///
    /// - Returns: The level, 0 ... 100.
    /// - Throws: `RigError.notConnected`, `RigError.unsupportedOperation`, or a
    ///   protocol error.
    public func compressorLevel() async throws -> Int {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsCompressorLevel).self, named: "Compressor level")
        return try await p.getCompressorLevel()
    }

    /// Sets the transmit-monitor gain, 0-100 percent.
    ///
    /// On Icom and Xiegu (CI-V) the percentage goes out as the nearest
    /// 0-255 code (50% is `01 28`), as Hamlib sends `L MONITOR_GAIN`.
    ///
    /// ```swift
    /// try await rig.setMonitorGain(20)
    /// ```
    /// - Parameter level: The gain, 0 ... 100.
    /// - Throws: `RigError.notConnected`; `RigError.unsupportedOperation` if the
    ///   radio has no monitor gain; on Icom/Xiegu, `RigError.invalidParameter`
    ///   for a level outside 0 ... 100, before anything is sent; or a protocol error.
    public func setMonitorGain(_ level: Int) async throws {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsMonitorGain).self, named: "Monitor gain")
        try await p.setMonitorGain(level)
    }

    /// Reads the transmit-monitor gain, 0-100 percent (on Icom/Xiegu, the
    /// nearest percentage to the radio's 0-255 code).
    ///
    /// - Returns: The gain, 0 ... 100.
    /// - Throws: `RigError.notConnected`, `RigError.unsupportedOperation`, or a
    ///   protocol error.
    public func monitorGain() async throws -> Int {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsMonitorGain).self, named: "Monitor gain")
        return try await p.getMonitorGain()
    }

    /// Sets VOX gain (sensitivity), 0-100 percent.
    ///
    /// On Icom and Xiegu (CI-V) the percentage goes out as the nearest
    /// 0-255 code (50% is `01 28`), as Hamlib sends `L VOXGAIN`; the IC-910H
    /// takes it on `1A 02`, as in Hamlib.
    ///
    /// ```swift
    /// try await rig.setFunction(.vox, enabled: true)
    /// try await rig.setVOXGain(50)
    /// ```
    /// - Parameter level: The gain, 0 ... 100.
    /// - Throws: `RigError.notConnected`; `RigError.unsupportedOperation` if the
    ///   radio has no VOX gain; on Icom/Xiegu, `RigError.invalidParameter`
    ///   for a level outside 0 ... 100, before anything is sent; or a protocol error.
    public func setVOXGain(_ level: Int) async throws {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsVOXGain).self, named: "VOX gain")
        try await p.setVOXGain(level)
    }

    /// Reads VOX gain (sensitivity), 0-100 percent (on Icom/Xiegu, the
    /// nearest percentage to the radio's 0-255 code).
    ///
    /// - Returns: The gain, 0 ... 100.
    /// - Throws: `RigError.notConnected`, `RigError.unsupportedOperation`, or a
    ///   protocol error.
    public func voxGain() async throws -> Int {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsVOXGain).self, named: "VOX gain")
        return try await p.getVOXGain()
    }

    /// Sets VOX delay / hang time (0-100, scaled per-radio).
    public func setVOXDelay(_ level: Int) async throws {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsVOXDelay).self, named: "VOX delay")
        try await p.setVOXDelay(level)
    }

    /// Reads VOX delay / hang time (0-100, scaled per-radio).
    public func voxDelay() async throws -> Int {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsVOXDelay).self, named: "VOX delay")
        return try await p.getVOXDelay()
    }

    /// Sets IF shift (0-100, centred at 50).
    ///
    /// On Icom the percentage goes out as the nearest `14 04` code, so 50 is
    /// the knob centre, code 128, and reads back as 50. Only radios whose
    /// ``RigCapabilities/supportsIFShift`` is `true` accept it: among Icoms
    /// the IC-703, IC-910H and IC-F8101. Twin-PBT radios (IC-7100, IC-7600,
    /// IC-9700, ...) are refused before any I/O; use PBT through
    /// ``setLevel(_:value:)`` with ``HamlibLevel/pbtInner`` and
    /// ``HamlibLevel/pbtOuter``.
    ///
    /// ```swift
    /// try await rig.setIFShift(50)   // centre
    /// ```
    /// - Parameter level: Shift position, 0 ... 100.
    /// - Throws: `RigError.invalidParameter` outside 0 ... 100 (Icom),
    ///   `RigError.unsupportedOperation` if the radio has no IF shift
    ///   (``RigCapabilities/supportsIFShift`` is `false`).
    public func setIFShift(_ level: Int) async throws {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsIFShift).self, named: "IF shift")
        try await p.setIFShift(level)
    }

    /// Reads IF shift (0-100, centred at 50).
    /// - Returns: The nearest percentage of the radio's position.
    /// - Throws: `RigError.unsupportedOperation` if the radio has no IF shift.
    public func ifShift() async throws -> Int {
        guard connected else { throw RigError.notConnected }
        let p = try requireTrait((any SupportsIFShift).self, named: "IF shift")
        return try await p.getIFShift()
    }
}
