import Foundation

extension YaesuFT1000MPCAT {
    // These helpers run while the public operation owns the CAT gate.
    func relativeMeter(selector: UInt8,
                       kind: MeterReading.Kind) async throws -> MeterReading {
        let raw = try await readMeter(selector: selector)
        return MeterReading(kind: kind, raw: raw, normalized: Double(raw) / 255.0)
    }

    func readMeter(selector: UInt8) async throws -> Int {
        guard family == .ft1000mp else {
            throw RigError.unsupportedOperation("FT-920 CAT does not expose this meter")
        }
        let response = try await readBlock(
            frame: [selector, selector, selector, selector, 0xF7],
            length: 5
        )
        return Int(response[response.startIndex])
    }

    func validateClarifierOffset(_ offset: Int) throws {
        guard (-9_999...9_999).contains(offset) else {
            throw RigError.invalidParameter("RIT/XIT offset must be between -9999 and +9999 Hz")
        }
    }

    func setClarifierEnabled(_ enabled: Bool, transmit: Bool) async throws {
        let selector: UInt8
        if transmit {
            selector = enabled ? 0x81 : 0x80
        } else {
            selector = enabled ? 0x01 : 0x00
        }
        try await transport.write(Data([0x00, 0x00, 0x00, selector, 0x09]))
    }

    func setClarifierOffset(_ offset: Int) async throws {
        let magnitude = abs(offset)
        let tens = magnitude % 1_000 / 10
        let kilohertz = magnitude / 1_000
        let lowBCD = UInt8((tens / 10) << 4 | (tens % 10))
        let highBCD = UInt8((kilohertz / 10) << 4 | (kilohertz % 10))
        let sign: UInt8 = offset < 0 ? 0xFF : 0x00
        try await transport.write(Data([lowBCD, highBCD, sign, 0xFF, 0x09]))
    }

    // MARK: - Status decoding

    func readVFOStatus() async throws -> Data {
        let length = family == .ft920 ? 28 : 32
        return try await readBlock(frame: [0x00, 0x00, 0x00, 0x03, 0x10], length: length)
    }

    func readFlags() async throws -> Data {
        let parameter: UInt8 = family == .ft920 ? 0x01 : 0x00
        let length = family == .ft920 ? 8 : 5
        return try await readBlock(frame: [0x00, 0x00, 0x00, parameter, 0xFA], length: length)
    }

    func readBlock(frame: [UInt8], length: Int) async throws -> Data {
        try await transport.flush()
        try await transport.write(Data(frame))
        return try await transport.readExact(count: length, timeout: Self.responseTimeout)
    }

    internal static func frequency(fromStatus status: Data, vfo: VFO,
                                   family: Family) throws -> UInt64 {
        let offset: Int
        switch (family, vfo) {
        case (.ft1000mp, .b), (.ft1000mp, .sub): offset = 0x11
        case (.ft1000mp, _): offset = 0x01
        case (.ft920, .b), (.ft920, .sub): offset = 0x0F
        case (.ft920, _): offset = 0x01
        }
        guard status.count >= offset + 4 else { throw RigError.invalidResponse }
        var raw: UInt64 = 0
        for byte in status[offset..<(offset + 4)] {
            raw = (raw << 8) | UInt64(byte)
        }
        return family == .ft1000mp ? raw * 10 / 16 : raw
    }

    internal static func mode(fromStatus status: Data, vfo: VFO,
                              family: Family) throws -> Mode {
        let modeOffset: Int
        switch (family, vfo) {
        case (.ft1000mp, .b), (.ft1000mp, .sub): modeOffset = 0x17
        case (.ft1000mp, _): modeOffset = 0x07
        case (.ft920, .b), (.ft920, .sub): modeOffset = 0x15
        case (.ft920, _): modeOffset = 0x07
        }
        guard status.count > modeOffset else { throw RigError.invalidResponse }
        if family == .ft920 {
            switch status[modeOffset] & 0x7F {
            case 0x00: return .lsb
            case 0x40: return .usb
            case 0x01: return .cwR
            case 0x41: return .cw
            case 0x02: return .am
            case 0x03: return .fm
            case 0x04: return .dataLSB
            case 0x05: return .dataUSB
            case 0x06: return .dataFM
            default: throw RigError.invalidResponse
            }
        }

        guard status.count > modeOffset + 1 else { throw RigError.invalidResponse }
        let extended = status[modeOffset + 1] & 0x80 != 0
        switch status[modeOffset] & 0x07 {
        case 0x00: return .lsb
        case 0x01: return .usb
        case 0x02: return extended ? .cw : .cwR
        case 0x03: return .am
        case 0x04: return .fm
        case 0x05: return extended ? .rttyR : .rtty
        case 0x06: return extended ? .dataFM : .dataLSB
        default: throw RigError.invalidResponse
        }
    }

    internal static func clarifierOffset(fromStatus status: Data,
                                         family: Family) throws -> Int {
        guard status.count >= 7 else { throw RigError.invalidResponse }
        let raw = UInt16(status[5]) << 8 | UInt16(status[6])
        if family == .ft920 {
            return Int(Int16(bitPattern: raw))
        }
        return Int(Int16(bitPattern: raw)) * 10 / 16
    }

    internal static func clarifierEnabled(fromStatus status: Data,
                                          transmit: Bool) throws -> Bool {
        guard status.count > 9 else { throw RigError.invalidResponse }
        let mask: UInt8 = transmit ? 0x01 : 0x02
        return status[9] & mask != 0
    }

    /// Piecewise-linear interpolation of Hamlib's `FT1000MP_STR_CAL` table.
    internal static func signalDBRelativeToS9(raw: Int) -> Double {
        let points: [(raw: Int, dB: Double)] = [
            (0, -60), (17, -54), (17, -48), (34, -42), (51, -36),
            (68, -30), (85, -24), (102, -18), (119, -12),
            (136, -6), (160, 0), (255, 60),
        ]
        let value = max(0, min(255, raw))
        guard value > points[0].raw else { return points[0].dB }
        for index in 1..<points.count where value <= points[index].raw {
            let lower = points[index - 1]
            let upper = points[index]
            guard upper.raw != lower.raw else { return upper.dB }
            let fraction = Double(value - lower.raw) / Double(upper.raw - lower.raw)
            return lower.dB + fraction * (upper.dB - lower.dB)
        }
        return points[points.count - 1].dB
    }


}

// MARK: - Levels Hamlib reads from the meter selectors

/// `ft1000mp_get_level` (ft1000mp.c:1566-1660) sends the selector in all four parameter
/// bytes with opcode `F7` and returns the first reply byte: `0x80` RFPOWER, `0x83` COMP,
/// `0x86` MICGAIN and `0xF1` CWPITCH. Float levels are the byte over 255; CWPITCH is the raw
/// byte. (`0xF3` IF is not ported.) The FT-920 shares this actor but not the selectors.
extension YaesuFT1000MPCAT {
    func meterSourcedLevelNames() -> Set<String> {
        family == .ft1000mp ? ["RFPOWER", "COMP", "MICGAIN", "CWPITCH"] : []
    }

    func meterSourcedLevel(_ name: String) async throws -> Double {
        let selectors: [String: UInt8] = ["RFPOWER": 0x80, "COMP": 0x83, "MICGAIN": 0x86, "CWPITCH": 0xF1]
        guard let selector = selectors[name] else {
            throw RigError.unsupportedOperation("\(name) is not read from the FT-1000MP meter block")
        }
        let raw = try await withCATTransaction { try await readMeter(selector: selector) }
        return name == "CWPITCH" ? Double(raw) : Double(raw) / 255
    }
}
