import Foundation

extension KenwoodProtocol: SupportsTXMeters {
    public func getRFPowerOut() async throws -> MeterReading {
        try await withCATTransaction {
            try await getRFPowerOutInTransaction()
        }
    }

    func getRFPowerOutInTransaction() async throws -> MeterReading {
        try requireMeter(capabilities.supportsRFPowerMeter)
        if levelProfile.txMeterStyle == .powerSDR { return try await readPowerSDRPower() }
        // SM0 is an S-meter in receive. Unlike Hamlib's cached PTT check,
        // read IF here because this backend has no coherent PTT cache.
        try await sendCommand("IF")
        let status = Array(try await receiveResponse().utf8)
        let lengthOK = status.count == 37 || (levelProfile.acceptsAnyIFReplyLength && status.count > 28)
        guard lengthOK, status.starts(with: "IF".utf8),
              status[28] == 48 || status[28] == 49 else {
            throw RigError.invalidResponse
        }
        guard status[28] == 49 else {
            return MeterReading(kind: .rfPower, raw: 0, normalized: 0, physicalValue: 0,
                                rfPowerIsCalibrated: levelProfile.txMeterStyle == .ts590 || levelProfile.txMeterStyle == .ts890,
                                supportsNormalizedRFPower: levelProfile.txMeterStyle != .ts890)
        }
        if levelProfile.txMeterStyle == .ts890 {
            // Hamlib checks EX00011 even for power, then reads SM (no receiver digit).
            let raw = try await ts890Meter().raw
            let watts = Self.ts890PowerCalibration.value(forRaw: raw).rounded()
            return MeterReading(kind: .rfPower, raw: raw, normalized: watts / 100,
                                physicalValue: watts, supportsNormalizedRFPower: false)
        }
        try await sendCommand("SM0")
        let raw = try meterDigits(try await receiveResponse(), prefix: "SM0")
        let fullScale = levelProfile.txMeterStyle == .ts480 ? 20 : 30
        guard raw <= fullScale else { throw RigError.invalidResponse }
        if levelProfile.txMeterStyle != .ts590 {
            // Hamlib has no watts calibration for TS-480 or TS-2000.
            // The meter API targets the main receiver (SM0); it has no VFO-C selector.
            return MeterReading(kind: .rfPower, raw: raw, normalized: Double(raw) / Double(fullScale),
                                rfPowerIsCalibrated: false)
        }
        // Hamlib ts590_get_level uses distinct scales for the normalized
        // value and watts; do not derive one from the other.
        let watts = Self.ts590PowerCalibration.value(forRaw: raw)
        let roundedWatts = watts < 10 ? (watts * 10).rounded() / 10 : watts.rounded()
        return MeterReading(kind: .rfPower, raw: raw, normalized: Double(raw) / 30,
                            physicalValue: roundedWatts)
    }

    public func getSWR() async throws -> MeterReading {
        try await withCATTransaction {
            try await getSWRInTransaction()
        }
    }

    func getSWRInTransaction() async throws -> MeterReading {
        try requireMeter(capabilities.supportsSWRMeter)
        if usesLegacyRMMeters { return try await readLegacySWR() }
        if levelProfile.txMeterStyle == .powerSDR { return try await readPowerSDRSWR() }
        let raw: Int
        let calibration: FloatCalibrationTable
        switch levelProfile.txMeterStyle {
        case .ts890:
            raw = try await readSelectedMeter(number: 2)
            calibration = Self.ts890SWRCalibration
        case .ts990:
            raw = try await readSelectedMeter(number: 2)
            calibration = Self.ts990SWRCalibration
        default:
            raw = try await readMeter(number: 1)
            calibration = levelProfile.txMeterStyle == .ts590 ? Self.ts590SWRCalibration : Self.ts480SWRCalibration
        }
        let value = calibration.value(forRaw: raw)
        let ratio = levelProfile.txMeterStyle == .ts990 ? (value * 10).rounded() / 10 : value
        return MeterReading(kind: .swr, raw: raw,
                            normalized: min(max((ratio - 1) / 9, 0), 1), physicalValue: ratio)
    }

    public func getALC() async throws -> MeterReading {
        try await withCATTransaction {
            try await getALCInTransaction()
        }
    }

    func getALCInTransaction() async throws -> MeterReading {
        try requireMeter(capabilities.supportsALCMeter)
        if usesLegacyRMMeters { return try await readLegacyALC() }
        if levelProfile.txMeterStyle == .ts890 {
            let raw = try await readSelectedMeter(number: 1)
            return MeterReading(kind: .alc, raw: raw, normalized: Double(raw) / 35)
        }
        let raw = try await readMeter(number: 3)
        // Hamlib allows up to 5: TS-590 uses 30/6; TS-480/2000 use 20/4.
        let divisor = levelProfile.txMeterStyle == .ts590 ? 6.0 : 4.0
        return MeterReading(kind: .alc, raw: raw, normalized: Double(raw) / divisor)
    }

    public func getComp() async throws -> MeterReading {
        try await withCATTransaction {
            try await getCompInTransaction()
        }
    }

    func getCompInTransaction() async throws -> MeterReading {
        try requireMeter(capabilities.supportsCompMeter)
        if levelProfile.txMeterStyle == .ts890 {
            let raw = try await readSelectedMeter(number: 3)
            let dB: Double
            if raw < 21 { dB = Double(raw) / 2 }
            else if raw < 51 { dB = 10 + Double(raw - 20) / 3 }
            else { dB = 20 + Double(raw - 50) / 4 }
            return MeterReading(kind: .comp, raw: raw, normalized: dB / 30, physicalValue: dB)
        }
        let raw = try await readMeter(number: 2)
        let fullScale = levelProfile.txMeterStyle == .ts590 ? 30.0 : 20.0
        return MeterReading(kind: .comp, raw: raw, normalized: Double(raw) / fullScale,
                            physicalValue: Double(raw))
    }

    public func getVoltage() async throws -> MeterReading {
        try await withCATTransaction {
            try await getVoltageInTransaction()
        }
    }

    func getVoltageInTransaction() async throws -> MeterReading {
        try requireMeter(capabilities.supportsVoltageMeter)
        guard levelProfile.txMeterStyle == .ts890 else { throw RigError.unsupportedOperation("Voltage meter") }
        let raw = try await readSelectedMeter(number: 5)
        let volts = Double(raw) * 15 / 65
        return MeterReading(kind: .voltage, raw: raw, normalized: volts / 16, physicalValue: volts)
    }

    public func getCurrent() async throws -> MeterReading {
        try await withCATTransaction {
            try await getCurrentInTransaction()
        }
    }

    func getCurrentInTransaction() async throws -> MeterReading {
        try requireMeter(capabilities.supportsCurrentMeter)
        guard levelProfile.txMeterStyle == .ts890 else { throw RigError.unsupportedOperation("Current meter") }
        let raw = try await readSelectedMeter(number: 4)
        let amps = Double(raw) * 20 / 70
        return MeterReading(kind: .current, raw: raw, normalized: amps / 25, physicalValue: amps)
    }

    private func powerSDRTransmitting() async throws -> Bool {
        try await sendCommand("ZZTX")
        let reply = try await receiveResponse()
        guard reply == "ZZTX0" || reply == "ZZTX1" else { throw RigError.invalidResponse }
        return reply == "ZZTX1"
    }

    private func readPowerSDRPower() async throws -> MeterReading {
        guard try await powerSDRTransmitting() else {
            return MeterReading(kind: .rfPower, raw: 0, normalized: 0, physicalValue: 0)
        }
        try await sendCommand("ZZRM5")
        let reply = try await receiveResponse()
        guard reply.utf8.count == 8 else { throw RigError.invalidResponse }
        let watts = try powerSDRDecimal(reply, prefix: "ZZRM5")
        // Hamlib rechecks PTT after the meter transaction to catch a TX ending.
        guard try await powerSDRTransmitting() else {
            return MeterReading(kind: .rfPower, raw: 0, normalized: 0, physicalValue: 0)
        }
        return MeterReading(kind: .rfPower, raw: Int(watts), normalized: watts / 100, physicalValue: watts)
    }

    private func readPowerSDRSWR() async throws -> MeterReading {
        if try await powerSDRTransmitting() {
            let reply: String
            do {
                try await sendCommand("ZZRM8")
                reply = try await receiveResponse()
            } catch RigError.timeout {
                return powerSDRSWRReading()
            }
            powerSDRSWR = try powerSDRDecimal(reply, prefix: "ZZRM8")
        }
        return powerSDRSWRReading()
    }

    private func powerSDRSWRReading() -> MeterReading {
        MeterReading(kind: .swr, raw: Int(powerSDRSWR),
                     normalized: min(max((powerSDRSWR - 1) / 9, 0), 1), physicalValue: powerSDRSWR)
    }

    private func powerSDRDecimal(_ reply: String, prefix: String) throws -> Double {
        let digits = reply.dropFirst(prefix.count)
        guard reply.hasPrefix(prefix), !digits.isEmpty,
              digits.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }),
              let value = Double(digits), value.isFinite, value >= 0, value < Double(Int.max) else {
            throw RigError.invalidResponse
        }
        return value
    }

    private func requireMeter(_ supported: Bool) throws {
        guard levelProfile.txMeterStyle != .none, supported else {
            throw RigError.unsupportedOperation("TX meter is not implemented for this Kenwood")
        }
    }

    /// Hamlib enables RMn1, then reads RM. Follow RM with ID as a
    /// synchronization boundary: up to six enabled meters can reply, including
    /// meters after the requested one. Consume them before another transaction.
    private func readSelectedMeter(number: Int) async throws -> Int {
        try await sendSetCommand("RM" + String(number) + "1")
        try await sendCommand("RM")
        try await sendCommand("ID")
        var selectedValue: Int?
        var invalidReply = false
        for _ in 0..<7 {
            let response = try await receiveResponse()
            if response.hasPrefix("ID") {
                let id = response.dropFirst(2)
                guard !id.isEmpty, id.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                      !invalidReply, let selectedValue else {
                    throw RigError.invalidResponse
                }
                return selectedValue
            }
            // Hamlib accepts up to four digits; its TS-890 simulator uses three.
            let digits = response.dropFirst(3)
            guard (6...7).contains(response.utf8.count), response.hasPrefix("RM"),
                  let selection = response.dropFirst(2).first,
                  let selected = Int(String(selection)), (1...6).contains(selected),
                  digits.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  let raw = Int(digits), raw <= 70 else {
                invalidReply = true
                continue
            }
            if selected == number { selectedValue = raw }
        }
        throw RigError.invalidResponse
    }

    private func readMeter(number: Int) async throws -> Int {
        if levelProfile.txMeterStyle == .ts2000 {
            try await sendCommand("RM")
            let response = try await receiveResponse()
            guard response.utf8.count == 7, response.hasPrefix("RM"),
                  let selection = response.dropFirst(2).first,
                  let selectedMeter = Int(String(selection)), (1...3).contains(selectedMeter) else {
                throw RigError.invalidResponse
            }
            let raw = try meterDigits(response, prefix: "RM" + String(selection))
            guard raw <= 20 else { throw RigError.invalidResponse }
            // ts2000_read_meter returns zero for an unselected meter;
            // do not change the front-panel selection as a side effect of reading.
            return selectedMeter == number ? raw : 0
        }
        let values = try await readTripleMeters()
        switch number {
        case 1: return values.swr
        case 2: return values.comp
        default: return values.alc
        }
    }

    private func readTripleMeters() async throws -> (swr: Int, comp: Int, alc: Int) {
        try await sendCommand("RM")
        // Consume all three frames before validating any field so a bad
        // field does not leave two replies queued for the next command.
        let swrReply = try await receiveResponse()
        let compReply = try await receiveResponse()
        let alcReply = try await receiveResponse()
        let swr = try meterDigits(swrReply, prefix: "RM1")
        let comp = try meterDigits(compReply, prefix: "RM2")
        let alc = try meterDigits(alcReply, prefix: "RM3")
        let fullScale = levelProfile.txMeterStyle == .ts590 ? 30 : 20
        guard swr <= fullScale, comp <= fullScale, alc <= fullScale else { throw RigError.invalidResponse }
        return (swr, comp, alc)
    }

    private func meterDigits(_ response: String, prefix: String) throws -> Int {
        let digits = response.dropFirst(prefix.count)
        guard response.hasPrefix(prefix), digits.utf8.count == 4,
              digits.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
              let value = Int(digits) else {
            throw RigError.invalidResponse
        }
        return value
    }

    /// The meter type (`EX00011`, 0 Kenwood or 1 IARU), then the `SM` reading.
    private func ts890Meter() async throws -> (iaru: Bool, raw: Int) {
        try await sendCommand("EX00011")
        let meterType = try await receiveResponse()
        guard meterType.utf8.count == 11, meterType.hasPrefix("EX00011"),
              meterType.suffix(3) == "000" || meterType.suffix(3) == "001" else {
            throw RigError.invalidResponse
        }
        try await sendCommand("SM")
        let raw = try meterDigits(try await receiveResponse(), prefix: "SM")
        guard raw <= 70 else { throw RigError.invalidResponse }
        return (meterType.hasSuffix("001"), raw)
    }

    /// TS-890S S-meter, `SM` on a 0...70 scale (Hamlib `ts890s.c:297-398`).
    func ts890SignalStrength() async throws -> SignalStrength {
        let meter = try await ts890Meter()
        let table = meter.iaru ? Self.ts890IARUStrength : Self.ts890KenwoodStrength
        let decibels = table.value(forRaw: meter.raw)
        guard decibels < 0 else {
            return SignalStrength(sUnits: 9, overS9: Int(decibels.rounded()), raw: meter.raw)
        }
        return SignalStrength(sUnits: max(0, 9 + Int((decibels / 6).rounded())), overS9: 0, raw: meter.raw)
    }

    /// dB relative to S9 for the factory (Kenwood) meter type.
    private static let ts890KenwoodStrength = FloatCalibrationTable([
        (0, -28.4), (3, -26), (11, -19.5), (19, -13), (27, -6.5), (35, 0), (48, 20), (59, 40), (70, 60)
    ])

    /// dB relative to S9 for the IARU meter type.
    private static let ts890IARUStrength = FloatCalibrationTable([
        (0, -54), (3, -48), (11, -36), (19, -24), (27, -12), (35, 0), (48, 20), (59, 40), (70, 60)
    ])

    private static let ts890SWRCalibration = FloatCalibrationTable([
        (0, 1), (11, 1.5), (23, 2), (35, 3), (70, 15)
    ])
    private static let ts990SWRCalibration = FloatCalibrationTable([
        (0, 1), (7, 1.5), (36, 3), (43, 6), (70, 10)
    ])
    private static let ts890PowerCalibration = FloatCalibrationTable([
        (0, 0), (5, 5), (10, 10), (19, 25), (35, 50), (59, 100), (70, 150)
    ])

    // TS480_SWR_CAL and TS2000_SWR_CAL are identical.
    private static let ts480SWRCalibration = FloatCalibrationTable([
        (0, 1), (4, 1.5), (8, 2), (12, 3), (20, 10)
    ])
    private static let ts590SWRCalibration = FloatCalibrationTable([
        (0, 1), (6, 1.5), (12, 2), (18, 3), (30, 10)
    ])
    private static let ts590PowerCalibration = FloatCalibrationTable([
        (0, 0), (3, 5), (6, 10), (8, 15), (12, 25), (17, 50), (30, 100)
    ])
}
