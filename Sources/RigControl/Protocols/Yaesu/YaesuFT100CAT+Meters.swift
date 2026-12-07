import Foundation

// FT-100 meters, `ft100_get_level` (ft100.c:976-1062). Opcode `00 00 00 00 F7` returns the
// 9-byte meter block `FT100_METER_INFO` (ft100.c:112-126):
// `[mic switch 1, TX forward, TX reverse, S meter, mic level, squelch, mic switch 2,
// final temperature, ALC]`.
//
// - RAWSTR is the S-meter byte; STRENGTH maps it through `FT100_STR_CAL` (ft100.c:300).
// - RFPOWER, ALC, MICGAIN and SQL are the byte over 255 (all get-only on this radio).
// - SWR is `(1 + f) / (1 - f)` with `f = sqrt(reverse / forward)`, 0 with no forward power.
//   **Quirk kept:** `f >= 1` gives infinity or a negative value, as in Hamlib.
//
// Hamlib switches to VFO B to read power while split and transmitting
// (`ft100.c:994-1002`); this library keeps no split/PTT cache, so it does not.
// Mock-tested only.

extension YaesuFT100CAT {

    private static let meterBlockLength = 9

    private static let strengthTable = FloatCalibrationTable([
        (90, 60), (105, 40), (115, 20), (120, 0), (130, -6), (140, -12), (160, -18), (180, -24), (200, -54)
    ])

    /// The nine bytes of the meter block.
    private func readMeterBlock() async throws -> [UInt8] {
        let block = try await readBlock(opcodeFrame: [0x00, 0x00, 0x00, 0x00, 0xF7], length: Self.meterBlockLength)
        return [UInt8](block)
    }

    // MARK: - SupportsSignalStrength

    public func getSignalStrength() async throws -> SignalStrength {
        try await withCATTransaction {
            let raw = Int(try await readMeterBlock()[3])
            let dB = Int(Self.strengthTable.value(forRaw: raw).rounded())
            return SignalStrength(dBRelativeToS9: dB, raw: raw)
        }
    }

    // MARK: - SupportsTXMeters

    public func getRFPowerOut() async throws -> MeterReading {
        try await withCATTransaction {
            let raw = Int(try await readMeterBlock()[1])
            return MeterReading(kind: .rfPower, raw: raw, normalized: Double(raw) / 255, rfPowerIsCalibrated: false)
        }
    }

    public func getSWR() async throws -> MeterReading {
        try await withCATTransaction {
            let block = try await readMeterBlock()
            let forward = Double(block[1]), reverse = Double(block[2])
            var ratio = 0.0
            if forward != 0 {
                let f = (reverse / forward).squareRoot()
                ratio = (1 + f) / (1 - f)
            }
            return MeterReading(kind: .swr, raw: Int(block[2]),
                                normalized: min(max((ratio - 1) / 9, 0), 1), physicalValue: ratio)
        }
    }

    public func getALC() async throws -> MeterReading {
        try await withCATTransaction {
            let raw = Int(try await readMeterBlock()[8])
            return MeterReading(kind: .alc, raw: raw, normalized: Double(raw) / 255)
        }
    }

    public func getComp() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Compressor meter is not available on this radio")
    }
    public func getVoltage() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Voltage meter is not available on this radio")
    }
    public func getCurrent() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Current meter is not available on this radio")
    }
}

// MARK: - Levels Hamlib reads from the meter block

extension YaesuFT100CAT: SupportsMeterSourcedLevels {
    func meterSourcedLevelNames() -> Set<String> { ["RFPOWER", "MICGAIN", "SQL"] }

    func meterSourcedLevel(_ name: String) async throws -> Double {
        try await withCATTransaction {
            let block = try await readMeterBlock()
            switch name {
            case "RFPOWER": return Double(block[1]) / 255
            case "MICGAIN": return Double(block[4]) / 255
            case "SQL": return Double(block[5]) / 255
            default: throw RigError.unsupportedOperation("\(name) is not read from the FT-100 meter block")
            }
        }
    }
}
