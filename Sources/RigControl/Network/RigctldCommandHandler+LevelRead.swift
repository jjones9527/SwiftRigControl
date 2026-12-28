import Foundation

// rigctld `l` (get level) dispatch. Split from
// `RigctldCommandHandler+LevelControl.swift` to keep both files under the
// 500-line soft cap; the shared helpers stay there.

extension RigctldCommandHandler {

    /// Get a level value
    func getLevel(name: String, command: RigctldCommand) async throws -> RigctldResponse {
        let normalized = name.uppercased()
        try requireHamlibDeclaredLevel(normalized, set: false)

        // Levels the backend serves from a meter block (FT-100, FT-817 family, FT-1000MP).
        if let value = try await rigController.meterSourcedLevel(normalized) {
            let text = normalized == "CWPITCH" ? String(Int(value)) : String(format: "%.6f", value)
            return RigctldResponse(value: text, command: command)
        }

        switch normalized {
        case "AF":
            // AF gain: return 0.0-1.0 float (Hamlib convention)
            if await rigController.readableHamlibLevels.contains(.audioGain) {
                let value = try await rigController.level(.audioGain)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            let level = try await rigController.afGain()
            return RigctldResponse(value: String(format: "%.6f", Double(level) / 255.0), command: command)

        case "RF":
            // RF gain: return 0.0-1.0 float. The Eagle reads it through the
            // HamlibLevel path (`?RMG`, tt565_get_level, orion.c:1632): its
            // caps declare RF readable (orion.h:456 at ba5c3640c), and the
            // regenerated manifest now carries that get-only level.
            if await rigController.readableHamlibLevels.contains(.rfGain) {
                let value = try await rigController.level(.rfGain)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            let level = try await rigController.rfGain()
            return RigctldResponse(value: String(format: "%.6f", Double(level) / 255.0), command: command)

        case "SQL":
            // Squelch: return 0.0-1.0 float
            if await rigController.readableHamlibLevels.contains(.squelch) {
                let value = try await rigController.level(.squelch)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            let level = try await rigController.squelch()
            return RigctldResponse(value: String(format: "%.6f", Double(level) / 255.0), command: command)

        case "PREAMP":
            // The list value for the current stage (0 = off), as Hamlib
            // reports it; the bare stage on radios without preampLevels.
            if await rigController.readableHamlibLevels.contains(.preamp) {
                let value = try await rigController.level(.preamp)
                return RigctldResponse(value: String(Int(value)), command: command)
            }
            let stage = try await rigController.preamp()
            let levels = await rigController.capabilities.preampLevels
            let reported = stage > 0 && stage <= levels.count ? levels[stage - 1] : stage
            return RigctldResponse(value: String(reported), command: command)

        case "ATT":
            // Attenuator: return dB value
            if await rigController.readableHamlibLevels.contains(.attenuator) {
                let value = try await rigController.level(.attenuator)
                return RigctldResponse(value: String(Int(value)), command: command)
            }
            let dB = try await rigController.attenuator()
            return RigctldResponse(value: String(dB), command: command)

        case "RFPOWER":
            // RF output power as a 0..1 fraction, reported as the radio
            // gives it: no Hamlib get_level path raises a low reading to
            // 0.05 (icom.c:4942, k3.c, kenwood_get_level, newcat), so a
            // radio set to 0 W now reads 0.000000. Readings above full
            // scale are still capped at 1.0, as g90_get_level does
            // (xiegu.c:1548-1556 at 814b01163).
            if await rigController.readableHamlibLevels.contains(.rfPower) {
                let value = try await rigController.level(.rfPower)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            if let fraction = try await rigController.dynamicPowerFraction() {
                return RigctldResponse(value: String(format: "%.6f", fraction), command: command)
            }
            let level = try await rigController.power()
            let caps = await rigController.capabilities
            let fullScale: Int
            switch caps.powerUnits {
            case .percentage: fullScale = 100
            case .watts: fullScale = caps.maxPower
            }
            let normalized = Double(level) / Double(fullScale)
            return RigctldResponse(value: String(format: "%.6f", min(max(normalized, 0), 1)), command: command)

        case "AGC":
            if await rigController.readableHamlibLevels.contains(.agc) {
                let value = try await rigController.level(.agc)
                return RigctldResponse(value: String(Int(value)), command: command)
            }
            let agc = try await rigController.agc()
            // Return Hamlib CI-V AGC codes: OFF=0, FAST=2, SLOW=3, MID=5, AUTO=6
            let value: String
            switch agc {
            case .off:    value = "0"
            case .superfast: value = "1"
            case .fast:   value = "2"
            case .slow:   value = "3"
            case .medium: value = "5"
            case .auto:   value = "6"
            }
            return RigctldResponse(value: value, command: command)

        case "NB":
            // Newer Yaesus read the `NL` depth (YaesuCATProtocol+NoiseBlankerLevel).
            if let yaesu = await rigController.rawProtocol as? YaesuCATProtocol,
               await yaesu.supportsNoiseBlankerLevel {
                let step = try await yaesu.noiseBlankerLevel(vfo: await noiseBlankerLevelVFO())
                let value = await yaesu.hamlibNoiseBlankerValue(step: step)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            // Hamlib float 0.0-1.0; an enabled blanker without a level
            // reads as full scale.
            let level: Int
            switch try await rigController.noiseBlanker() {
            case .off: level = 0
            case .enabled(let value): level = value ?? 255
            }
            return RigctldResponse(value: String(format: "%.6f", Double(level) / 255.0), command: command)

        case "NR":
            // Hamlib reads the level whether or not NR is on.
            if await rigController.readableHamlibLevels.contains(.noiseReduction) {
                let value = try await rigController.level(.noiseReduction)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            let fraction: Double
            do {
                fraction = try await rigController.noiseReductionLevel()
            } catch RigError.unsupportedOperation {
                switch try await rigController.noiseReduction() {
                case .off: fraction = 0
                case .enabled(let value): fraction = Double(value) / 255.0
                }
            }
            return RigctldResponse(value: String(format: "%.6f", fraction), command: command)

        // Hamlib RIG_LEVEL_STRENGTH: calibrated dB relative to S9
        // (S9 = 0, S0 = -54). RAWSTR: the radio's raw reading. Through
        // v1.3.1 neither was implemented, so WSJT-X / fldigi S-meter
        // polls got `RPRT -4`.
        case "STRENGTH":
            let strength = try await rigController.signalStrength(cached: false)
            let dB = strength.calibratedDBRelativeToS9 ?? (strength.decibels - 54)
            return RigctldResponse(value: String(dB), command: command)

        case "RAWSTR":
            // The Pegasus reads RAWSTR with its own `?X` query (tt550.c:1236-1255).
            if let tenTec = await rigController.rawProtocol as? TenTecLegacyProtocol,
               await tenTec.readsRawStrengthSeparately {
                return RigctldResponse(value: String(try await tenTec.pegasusRawSignalStrength()), command: command)
            }
            let strength = try await rigController.signalStrength(cached: false)
            return RigctldResponse(value: String(strength.raw), command: command)


        case "IFFILTER":
            let filter = try await rigController.ifFilter()
            // Map IFFilter to numeric value: 1=FIL1, 2=FIL2, 3=FIL3
            let value = String(filter.rawValue)
            return RigctldResponse(value: value, command: command)

        // MARK: TX meters (Phase 4.5)
        // Hamlib expects floats per the RIG_LEVEL_* spec in
        // include/hamlib/rig.h. We return six-digit precision and
        // honor each meter's documented range.

        case "SWR":
            let reading = try await rigController.swr()
            // Hamlib: SWR is the X:1 ratio as a float ≥ 1.0.
            let ratio = reading.swrRatio ?? 1.0
            return RigctldResponse(value: String(format: "%.6f", ratio), command: command)

        case "ALC":
            let reading = try await rigController.alc()
            return RigctldResponse(value: String(format: "%.6f", reading.normalized), command: command)

        case "RFPOWER_METER":
            // Fraction of max output, 0.0…1.0.
            let reading = try await rigController.rfPowerOut()
            guard reading.supportsNormalizedRFPower else {
                throw RigError.unsupportedOperation("Normalized RF power is not available")
            }
            return RigctldResponse(value: String(format: "%.6f", reading.normalized), command: command)

        case "RFPOWER_METER_WATTS":
            // Actual watts (Hamlib's RFPOWER_METER_WATTS).
            let reading = try await rigController.rfPowerOut()
            guard let watts = reading.watts else {
                throw RigError.unsupportedOperation("Calibrated RF power in watts is not available")
            }
            return RigctldResponse(value: String(format: "%.6f", watts), command: command)

        case "COMP_METER":
            let reading = try await rigController.comp()
            // Hamlib expects dB (float).
            let dB = reading.dB ?? 0
            return RigctldResponse(value: String(format: "%.6f", dB), command: command)

        case "VD_METER":
            let reading = try await rigController.voltage()
            let v = reading.volts ?? 0
            return RigctldResponse(value: String(format: "%.6f", v), command: command)

        case "ID_METER":
            let reading = try await rigController.current()
            let a = reading.amps ?? 0
            return RigctldResponse(value: String(format: "%.6f", a), command: command)

        // MARK: CW levels (Phase 4.5)

        case "KEYSPD":
            if await rigController.readableHamlibLevels.contains(.keySpeed) {
                let value = try await rigController.level(.keySpeed)
                return RigctldResponse(value: String(Int(value)), command: command)
            }
            let speed = try await rigController.cwSpeed()
            return RigctldResponse(value: String(speed.wpm), command: command)

        case "CWPITCH":
            if await rigController.readableHamlibLevels.contains(.cwPitch) {
                let value = try await rigController.level(.cwPitch)
                return RigctldResponse(value: String(Int(value)), command: command)
            }
            let pitch = try await rigController.cwPitch()
            return RigctldResponse(value: String(pitch.hz), command: command)

        // v1.1 secondary levels (return Hamlib 0.0-1.0 float).
        case "MICGAIN":
            if await rigController.readableHamlibLevels.contains(.micGain) {
                let value = try await rigController.level(.micGain)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            return floatResponse(try await rigController.micGain(), command: command)
        case "COMP":
            if await rigController.readableHamlibLevels.contains(.compressor) {
                let value = try await rigController.level(.compressor)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            return floatResponse(try await rigController.compressorLevel(), command: command)
        case "MONITOR_GAIN":
            if await rigController.readableHamlibLevels.contains(.monitorGain) {
                let value = try await rigController.level(.monitorGain)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            return floatResponse(try await rigController.monitorGain(), command: command)
        case "VOXGAIN":
            if await rigController.readableHamlibLevels.contains(.voxGain) {
                let value = try await rigController.level(.voxGain)
                return RigctldResponse(value: String(format: "%.6f", value), command: command)
            }
            return floatResponse(try await rigController.voxGain(), command: command)
        case "IF_SHIFT":
            return floatResponse(try await rigController.ifShift(), command: command)

        default:
            if let level = HamlibLevel(rawValue: name.uppercased()) {
                let number = try await rigController.level(level)
                // Hamlib prints floats with %f and integers with %d.
                let text = level.unit == .integer ? String(Int(number.rounded())) : String(format: "%f", number)
                return RigctldResponse(value: text, command: command)
            }
            return .error(.notImplemented, command: command)
        }
    }
}
