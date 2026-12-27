import Foundation

// rigctld `L` / `l` (set/get level) command dispatch. Extracted
// from `RigctldCommandHandler.swift` in the v1.2.4 structural
// refactor to keep the main handler file under the 500-line soft
// cap.
//
// Contains `setLevel` and the shared level helpers; `getLevel` is in
// `RigctldCommandHandler+LevelRead.swift`. Methods are `internal` rather than `private` because
// they are called from `executeCommand` in the sibling file.

extension RigctldCommandHandler {

    // MARK: - Level Control

    /// Set a level value
    func setLevel(name: String, value: String, command: RigctldCommand) async throws -> RigctldResponse {
        let normalized = name.uppercased()
        try requireHamlibDeclaredLevel(normalized, set: true)
        // Hamlib's per-model RFPOWER check runs first: rig_set_level's
        // -RIG_ENAVAIL (settings.c:90-92), then check_level_param's
        // -RIG_EINVAL in kenwood_set_level / newcat_set_level, on the value
        // as given (see HamlibRFPowerLimit). Nothing is sent.
        if normalized == "RFPOWER", let requested = RigctldDecimal.parseDouble(value) {
            try HamlibRFPowerLimit.check(requested, model: rigController.radio.fullName)
        }
        // A 0..1 level whose nearest code on the 0..255 scale is off 0...255
        // (`L RFPOWER 50`, a percentage given for a fraction) is refused
        // before any frame goes out, on every vendor (icom_level_code,
        // icom.c:3405-3418 at 814b01163, upstream fc2ef3320). Through v1.5.0
        // the bridge clamped it, so `L RFPOWER 50` asked for full power.
        // A level this radio takes in another unit (the IC-R75's PBT_IN /
        // PBT_OUT in Hz, icom.c:3767-3771) skips the window and is checked
        // by its protocol.
        if Self.unitIntervalLevels.contains(normalized), await isUnitInterval(normalized) {
            guard let requested = RigctldDecimal.parseDouble(value),
                  HamlibLevelCode.isAcceptedFraction(requested) else {
                throw RigError.invalidParameter("\(normalized) must be 0.0 ... 1.0, got \(value)")
            }
        }

        switch normalized {
        case "AF":
            // AF gain: Hamlib uses 0.0-1.0 float, we use 0-255
            guard let floatVal = RigctldDecimal.parseUnitInterval(value) else {
                throw RigError.invalidParameter("Invalid AF value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.audioGain) {
                guard let requested = RigctldDecimal.parseDouble(value) else { throw RigError.invalidParameter("Invalid AF value: \(value)") }
                try await rigController.setLevel(.audioGain, value: requested)
                return .ok(command: command)
            }
            try await rigController.setAFGain(await levelByte(floatVal))
            return .ok(command: command)

        case "RF":
            // RF gain: Hamlib uses 0.0-1.0 float, we use 0-255
            guard let floatVal = RigctldDecimal.parseUnitInterval(value) else {
                throw RigError.invalidParameter("Invalid RF value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.rfGain) {
                try await rigController.setLevel(.rfGain, value: floatVal)
                return .ok(command: command)
            }
            try await rigController.setRFGain(await levelByte(floatVal))
            return .ok(command: command)

        case "SQL":
            // Squelch: Hamlib uses 0.0-1.0 float, we use 0-255
            guard let floatVal = RigctldDecimal.parseUnitInterval(value) else {
                throw RigError.invalidParameter("Invalid SQL value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.squelch) {
                guard let requested = RigctldDecimal.parseDouble(value) else { throw RigError.invalidParameter("Invalid SQL value: \(value)") }
                try await rigController.setLevel(.squelch, value: requested)
                return .ok(command: command)
            }
            try await rigController.setSquelch(await levelByte(floatVal))
            return .ok(command: command)

        case "PREAMP":
            // Hamlib RIG_LEVEL_PREAMP is a value from the model's preamp
            // list (dB on Icom HF: `L PREAMP 10` on an IC-7600). 0 is off;
            // anything else selects stage = 1-based position in the list,
            // and a value not in the list is RIG_EINVAL (icom.c:3650-3675,
            // kenwood.c:3591-3613, newcat.c:4457-4474). Through v1.3.1 we
            // read it as the stage number, so `L PREAMP 10` failed.
            // Radios with no preampLevels keep the stage reading.
            guard let requested = RigctldDecimal.parseLevelInteger(value) else {
                throw RigError.invalidParameter("Invalid PREAMP value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.preamp) {
                try await rigController.setLevel(.preamp, value: Double(requested))
                return .ok(command: command)
            }
            try await rigController.setPreamp(try preampStage(forHamlibValue: requested))
            return .ok(command: command)

        case "ATT":
            // Attenuator: dB value (0=off, 6=6dB, 10=10dB, etc.)
            guard let dB = RigctldDecimal.parseLevelInteger(value) else {
                throw RigError.invalidParameter("Invalid ATT value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.attenuator) {
                try await rigController.setLevel(.attenuator, value: Double(dB))
                return .ok(command: command)
            }
            try await rigController.setAttenuator(dB)
            return .ok(command: command)

        case "RFPOWER":
            // RF output power, a 0..1 fraction of full scale. Through the
            // 2026-12-22 digest the bridge raised anything below 0.05 to
            // 0.05. No Hamlib backend does that: Icom/Xiegu send the code
            // as is (icom.c:3781 at 814b01163), as do K3/KX (k3.c:2674)
            // and Orion (orion.c:1202). kenwood_set_level and
            // newcat_set_level *refuse* a value under the model's
            // level_gran minimum (check_level_param, misc.c:1131, called
            // at kenwood.c:4020 and newcat.c:4168; 0.05 in
            // level_gran_kenwood.h:53), they don't raise it; that refusal
            // is HamlibRFPowerLimit, checked at the top of setLevel. Radio-side
            // floors (the FTX-1 head minimum in setDynamicPowerFraction) stay
            // in their protocols.
            guard let normalized = RigctldDecimal.parseUnitInterval(value) else {
                throw RigError.invalidParameter("Invalid RFPOWER value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.rfPower) {
                try await rigController.setLevel(.rfPower, value: normalized)
                return .ok(command: command)
            }
            let caps = await rigController.capabilities
            if try await rigController.setDynamicPowerFraction(normalized) {
                return .ok(command: command)
            }
            // Convert to the radio's own unit. Through v1.3.1 this always
            // sent watts, which CI-V radios read as a percentage: 0.5 on a
            // 200 W IC-7851 asked for "100%", full power, and 1.0 on a
            // 10 W IC-705 asked for 10%. Hamlib sends fraction × 255 on
            // every Icom (icom.c:3558).
            switch caps.powerUnits {
            case .percentage:
                try await rigController.setPower(Int((normalized * 100).rounded()))
            case .watts:
                let watts = Int(normalized * Double(caps.maxPower))
                try await rigController.setPower(min(max(watts, 0), caps.maxPower))
            }
            return .ok(command: command)

        case "AGC":
            if await rigController.writableHamlibLevels.contains(.agc) {
                let names = ["OFF": 0, "FAST": 2, "SLOW": 3, "USER": 4, "MID": 5, "MEDIUM": 5]
                guard let requested = names[value.uppercased()] ?? RigctldDecimal.parseLevelInteger(value) else { throw RigError.invalidParameter("Invalid AGC value: \(value)") }
                try await rigController.setLevel(.agc, value: Double(requested))
                return .ok(command: command)
            }
            // Hamlib CI-V AGC codes: OFF=0, SUPERFAST=1, FAST=2, SLOW=3, USER=4, MID=5, AUTO=6
            // Also accept string names for convenience
            let agcSpeed: AGCSpeed
            switch value {
            case "0", "OFF":
                agcSpeed = .off
            case "1", "SUPERFAST":
                agcSpeed = .superfast
            case "2", "FAST":
                agcSpeed = .fast
            case "3", "SLOW":
                agcSpeed = .slow
            case "5", "MID", "MEDIUM":
                agcSpeed = .medium
            case "6", "AUTO":
                agcSpeed = .auto
            default:
                throw RigError.invalidParameter("Invalid AGC value: \(value)")
            }

            try await rigController.setAGC(agcSpeed)
            return .ok(command: command)

        case "NB":
            // Newer Yaesus: the `NL` depth in Hamlib's per-model units
            // (YaesuCATProtocol+NoiseBlankerLevel.swift).
            if let yaesu = await rigController.rawProtocol as? YaesuCATProtocol,
               await yaesu.supportsNoiseBlankerLevel {
                guard let number = Double(value) else {
                    throw RigError.invalidParameter("Invalid NB value: \(value)")
                }
                try await yaesu.setNoiseBlankerLevel(
                    try await yaesu.noiseBlankerStep(hamlibValue: number), vfo: await noiseBlankerLevelVFO())
                return .ok(command: command)
            }
            // Hamlib RIG_LEVEL_NB is a float 0.0-1.0 (rig.h). Through
            // v1.3.1 this parsed an integer 0-255, so a Hamlib client's
            // `L NB 0.5` failed. 0 turns the blanker off; our API can't
            // set the level without enabling it.
            guard let floatVal = RigctldDecimal.parseUnitInterval(value) else {
                throw RigError.invalidParameter("Invalid NB value: \(value)")
            }
            let level = Int((floatVal * 255.0).rounded())
            try await rigController.setNoiseBlanker(level == 0 ? .off : .enabled(level: level))
            return .ok(command: command)

        case "NR":
            // Hamlib RIG_LEVEL_NR is a float 0.0-1.0 (rig.h) and Hamlib
            // writes the level alone, scaled per radio (Icom sends the
            // nearest code, icom.c:3781 at 814b01163; so 0.5 is 128). Through v1.3.1 we
            // rounded, sent NR-on before the level, and turned NR off for
            // 0. Radios that can't set the level on its own keep that.
            guard let floatVal = RigctldDecimal.parseUnitInterval(value) else {
                throw RigError.invalidParameter("Invalid NR value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.noiseReduction) {
                try await rigController.setLevel(.noiseReduction, value: floatVal)
                return .ok(command: command)
            }
            do {
                try await rigController.setNoiseReductionLevel(floatVal)
            } catch RigError.unsupportedOperation {
                let level = await levelByte(floatVal)
                try await rigController.setNoiseReduction(level == 0 ? .off : .enabled(level: level))
            }
            return .ok(command: command)


        case "IFFILTER":
            // Parse IF filter value - 1=FIL1, 2=FIL2, 3=FIL3
            guard let filterNum = Int(value) else {
                throw RigError.invalidParameter("Invalid IF filter value: \(value)")
            }

            guard let filter = IFFilter(rawValue: UInt8(filterNum)) else {
                throw RigError.invalidParameter("IF filter must be 1, 2, or 3, got \(filterNum)")
            }

            try await rigController.setIFFilter(filter)
            return .ok(command: command)

        // CW levels (Phase 4.5)
        case "KEYSPD":
            guard let wpm = RigctldDecimal.parseLevelInteger(value) else {
                throw RigError.invalidParameter("Invalid KEYSPD value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.keySpeed) {
                try await rigController.setLevel(.keySpeed, value: Double(wpm))
                return .ok(command: command)
            }
            try await rigController.setCWSpeed(CWSpeed(wpm: wpm))
            return .ok(command: command)

        case "CWPITCH":
            guard let hz = RigctldDecimal.parseLevelInteger(value) else {
                throw RigError.invalidParameter("Invalid CWPITCH value: \(value)")
            }
            if await rigController.writableHamlibLevels.contains(.cwPitch) {
                try await rigController.setLevel(.cwPitch, value: Double(hz))
                return .ok(command: command)
            }
            try await rigController.setCWPitch(CWPitch(hz: hz))
            return .ok(command: command)

        // v1.1 secondary levels (Hamlib: 0.0-1.0 float). Where the model
        // declares the level and the family encodes it (Icom since v1.6.0),
        // it is set in Hamlib's units, so Icom sends the fraction's nearest
        // code (icom.c:3781 at ba5c3640c); otherwise through the 0-100 API.
        case "MICGAIN":
            if await rigController.writableHamlibLevels.contains(.micGain) {
                guard let v = RigctldDecimal.parseDouble(value) else { throw RigError.invalidParameter("Invalid MICGAIN") }
                try await rigController.setLevel(.micGain, value: await hamlibLevelFraction(v))
                return .ok(command: command)
            }
            let v = try parseFloatLevel(value, name: "MICGAIN")
            try await rigController.setMicGain(v)
            return .ok(command: command)

        case "COMP":
            if await rigController.writableHamlibLevels.contains(.compressor) {
                guard let v = RigctldDecimal.parseDouble(value) else { throw RigError.invalidParameter("Invalid COMP") }
                try await rigController.setLevel(.compressor, value: await hamlibLevelFraction(v))
                return .ok(command: command)
            }
            let v = try parseFloatLevel(value, name: "COMP")
            try await rigController.setCompressorLevel(v)
            return .ok(command: command)

        case "MONITOR_GAIN":
            // Through v1.5.0 this always went through the 0-100 API, so on
            // Icom `L MONITOR_GAIN 0.5` sent `01 27` and 0.333 sent 33%.
            if await rigController.writableHamlibLevels.contains(.monitorGain) {
                guard let v = RigctldDecimal.parseDouble(value) else { throw RigError.invalidParameter("Invalid MONITOR_GAIN") }
                try await rigController.setLevel(.monitorGain, value: await hamlibLevelFraction(v))
                return .ok(command: command)
            }
            let v = try parseFloatLevel(value, name: "MONITOR_GAIN")
            try await rigController.setMonitorGain(v)
            return .ok(command: command)

        case "VOXGAIN":
            if await rigController.writableHamlibLevels.contains(.voxGain) {
                guard let requested = RigctldDecimal.parseDouble(value) else { throw RigError.invalidParameter("Invalid VOXGAIN value: \(value)") }
                try await rigController.setLevel(.voxGain, value: await hamlibLevelFraction(requested))
                return .ok(command: command)
            }
            let v = try parseFloatLevel(value, name: "VOXGAIN")
            try await rigController.setVOXGain(v)
            return .ok(command: command)

        case "IF_SHIFT":
            // Note: Hamlib's RIG_LEVEL_IF token "IF" is already
            // claimed above for IF filter selection. We expose
            // IF *shift* under a distinct token to avoid the
            // collision.
            let v = try parseFloatLevel(value, name: "IF_SHIFT")
            try await rigController.setIFShift(v)
            return .ok(command: command)

        default:
            // Hamlib-unit levels (VOXDELAY tenths of a second, IF Hz, PBT,
            // BKINDL, ...), gated by the model's Hamlib declarations.
            if let level = HamlibLevel(rawValue: name.uppercased()) {
                // Integer levels are read with sscanf("%d") like rigctl
                // (`set_level`, rigctl_parse.c:4471 at ba5c3640c), so `L IF 0.5` is 0.
                let parsed = level.unit == .integer
                    ? RigctldDecimal.parseLevelInteger(value).map(Double.init)
                    : RigctldDecimal.parseDouble(value)
                guard let number = parsed else {
                    throw RigError.invalidParameter("Invalid \(level.rawValue) value: \(value)")
                }
                try await rigController.setLevel(level, value: number)
                return .ok(command: command)
            }
            return .error(.notImplemented, command: command)
        }
    }

    // MARK: - Level helpers (v1.1)

    /// Hamlib's 0..1 float levels (`RIG_LEVEL_FLOAT_LIST`, rig.h, less
    /// SPECTRUM_REF in dB and AGC_TIME in seconds), checked against
    /// ``HamlibLevelCode`` before any frame is sent.
    static let unitIntervalLevels: Set<String> = [
        "AF", "RF", "SQL", "APF", "NR", "PBT_IN", "PBT_OUT", "RFPOWER", "MICGAIN", "COMP", "BAL",
        "VOXGAIN", "ANTIVOX", "NOTCHF_RAW", "MONITOR_GAIN", "NB", "USB_AF", "USB_AF_INPUT",
    ]

    /// Whether rigctld level `name` is a 0..1 fraction on this radio.
    private func isUnitInterval(_ name: String) async -> Bool {
        // The newer Yaesus' NB is 0 ... 10 (level_gran_yaesu.h:9).
        if name == "NB", let yaesu = await rigController.rawProtocol as? YaesuCATProtocol,
           await yaesu.supportsNoiseBlankerLevel {
            return false
        }
        guard let level = HamlibLevel(rawValue: name) else { return true }
        return await rigController.hamlibLevelUnit(level) == .normalized
    }

    /// The 0-255 value the legacy AF/RF/SQL/NR setters take for a 0..1
    /// fraction. On Icom that byte is the CI-V code, so it is the nearest
    /// one, as `icom_level_code` sends (icom.c:3405-3418 at 814b01163).
    /// Elsewhere the protocol rescales it to its own wire range, and the
    /// fraction is truncated the way those Hamlib backends truncate
    /// `val.f * 255` (`kenwood.c:4026`, `kenwood.c:4131`).
    func levelByte(_ fraction: Double) async -> Int {
        if await rigController.rawProtocol is IcomCIVProtocol,
           let code = HamlibLevelCode.code(for: fraction) {
            return code
        }
        return min(max(Int(fraction * 255.0), 0), 255)
    }

    /// The value a 0..1 level is handed to ``RigController/setLevel(_:value:)``
    /// with, after the window check at the top of ``setLevel(name:value:command:)``.
    /// On Icom a value just outside 0 ... 1 whose nearest code is 0 or 255
    /// is that code (`icom_level_code`, `icom.c:3405-3418` at ba5c3640c), so
    /// it is clamped, as ``levelByte(_:)`` clamps it. Other families get the
    /// value as given; their protocols decide.
    func hamlibLevelFraction(_ value: Double) async -> Double {
        guard await rigController.rawProtocol is IcomCIVProtocol else { return value }
        return min(max(value, 0), 1)
    }

    /// Hamlib level values arrive as floats in [0.0, 1.0]. Our
    /// secondary-level API uses Int in [0, 100]. Map and clamp.
    func parseFloatLevel(_ raw: String, name: String) throws -> Int {
        guard let v = RigctldDecimal.parseUnitInterval(raw) else {
            throw RigError.invalidParameter("Invalid \(name) value: \(raw)")
        }
        return min(max(Int((v * 100.0).rounded()), 0), 100)
    }

    /// Formats an Int in [0, 100] as the Hamlib 0.0-1.0 float.
    func floatResponse(_ value: Int, command: RigctldCommand) -> RigctldResponse {
        RigctldResponse(value: String(format: "%.6f", Double(value) / 100.0), command: command)
    }

    /// The preamp stage for a Hamlib `L PREAMP` value: 0 is off, otherwise
    /// the value's 1-based position in ``RigCapabilities/preampLevels``.
    /// Without a list, the value is taken as the stage.
    func preampStage(forHamlibValue value: Int) async throws -> Int {
        let levels = await rigController.capabilities.preampLevels
        guard value != 0, !levels.isEmpty else { return value }
        guard let index = levels.firstIndex(of: value) else {
            throw RigError.invalidParameter("PREAMP \(value) is not one of \(levels)")
        }
        return index + 1
    }

}
