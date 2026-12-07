import Foundation

// TX meters for the FT-817/818, FT-857/857D and FT-897/897D, ported from
// Hamlib `ft817.c:1065-1112`, `ft857.c:927-956` and `ft897.c:853-985`. The three
// backends differ, so each model carries a ``TXMeterStyle``.
//
// - FT-817/818 (`ft817_get_tx_level`): `F7` reads the TX status; `0xFF` means not
//   keyed. Keyed, `BD` returns two bytes: power = high nibble of byte 0, ALC =
//   low nibble of byte 0, SWR = high nibble of byte 1 (`ft817.c:838-850`).
//   The raw bars go through the model's PWR (watts, 0...5), ALC (0...100) and SWR
//   tables. **Quirk kept:** unkeyed, every one of these levels returns the last
//   value any of them produced (`p->swr`, `ft817.c:1095`), starting at 0.
//   Hamlib's `tx_level_tv` time cache is not reproduced; each read asks the radio.
// - FT-857/857D (`ft857_get_pometer_level`): `F7` bit 7 clear means keyed, bits 3...0
//   are the power bars. The table value is in watts, divided by 2 on 144-148 MHz
//   and 5 on 420-450 MHz (`ft857.c:992-1004`). Hamlib reads the frequency from its
//   cache; this library reads it from the radio when keyed. No SWR or ALC.
// - FT-897/897D: power is `bars / 15`, SWR is 30 when `F7` bit 6 is set and 1
//   otherwise, and ALC is `BD` byte 0's high nibble (Hamlib's code comment says that
//   nibble is power; the value is still what `ft897_get_alc_level` returns). Unkeyed
//   all three are 0. **Divergence:** Hamlib decides "keyed" from its cached
//   `tx_status` for ALC; this library asks `F7` first.
//
// Hamlib exposes the FT-817/857 power as `RFPOWER` (and `RFPOWER_METER_WATTS`) and
// the FT-897's as `RFPOWER`, not as `RFPOWER_METER`; ``hamlibRFPowerLevel()``
// serves that. Mock-tested only.

extension YaesuPortableCAT {

    /// The Hamlib TX-meter routine a portable model uses.
    public enum TXMeterStyle: Sendable, Equatable {
        /// FT-817 and FT-818 (`ft817.c`).
        case ft817
        /// FT-857 and FT-857D (`ft857.c`).
        case ft857
        /// FT-897 and FT-897D (`ft897.c`).
        case ft897
    }

    private static let ft817PowerWatts = FloatCalibrationTable([
        (0, 0), (1, 0.5), (2, 0.75), (3, 1.0), (4, 1.7), (5, 2.5), (6, 3.3), (7, 4.1), (8, 5.0)
    ])
    private static let ft817ALC = FloatCalibrationTable([(0, 0), (1, 20), (2, 40), (3, 60), (4, 80), (5, 100)])
    // ft817.c:290-308 (SWR values from WA4YA / DL4YA).
    private static let ft817SWR = FloatCalibrationTable([
        (0, 1.0), (1, 1.4), (2, 1.8), (3, 2.13), (4, 2.25), (5, 3.7), (6, 6.0), (7, 7.0),
        (8, 8.0), (9, 9.0), (10, 10.0), (11, 10.0), (12, 10.0), (13, 10.0), (14, 10.0), (15, 10.0)
    ])
    private static let ft857PowerWatts = FloatCalibrationTable([
        (0, 0), (1, 10), (2, 15), (3, 20), (4, 34), (5, 50), (6, 66), (7, 82), (8, 100)
    ])

    private func requireTXMeters() throws -> TXMeterStyle {
        guard let style = txMeterStyle else {
            throw RigError.unsupportedOperation("TX meters are not implemented for this radio")
        }
        return style
    }

    // MARK: - SupportsTXMeters

    public func getRFPowerOut() async throws -> MeterReading {
        try await withCATTransaction { try await getRFPowerOutInTransaction() }
    }

    func getRFPowerOutInTransaction() async throws -> MeterReading {
        switch try requireTXMeters() {
        case .ft817:
            let bars = try await ft817Bars()
            let watts = try await ft817Value(bars?.power, table: Self.ft817PowerWatts)
            return MeterReading(kind: .rfPower, raw: bars?.power ?? 0, normalized: watts / 5, physicalValue: watts,
                                supportsNormalizedRFPower: false)
        case .ft857:
            let (bars, watts) = try await ft857PowerWatts()
            return MeterReading(kind: .rfPower, raw: bars, normalized: watts / 100, physicalValue: watts,
                                supportsNormalizedRFPower: false)
        case .ft897:
            let bars = try await ft897Bars()
            return MeterReading(kind: .rfPower, raw: bars, normalized: Double(bars) / 15,
                                rfPowerIsCalibrated: false)
        }
    }

    public func getSWR() async throws -> MeterReading {
        try await withCATTransaction { try await getSWRInTransaction() }
    }

    func getSWRInTransaction() async throws -> MeterReading {
        switch try requireTXMeters() {
        case .ft817:
            let bars = try await ft817Bars()
            let ratio = try await ft817Value(bars?.swr, table: Self.ft817SWR)
            return MeterReading(kind: .swr, raw: bars?.swr ?? 0,
                                normalized: min(max((ratio - 1) / 9, 0), 1), physicalValue: ratio)
        case .ft897:
            let status = try await ft897KeyedStatus()
            let ratio = status.map { $0 & 0x40 != 0 ? 30.0 : 1.0 } ?? 0
            return MeterReading(kind: .swr, raw: Int(status ?? 0) & 0x40,
                                normalized: min(max((ratio - 1) / 9, 0), 1), physicalValue: ratio)
        case .ft857:
            throw RigError.unsupportedOperation("SWR meter is not available on the FT-857")
        }
    }

    public func getALC() async throws -> MeterReading {
        try await withCATTransaction { try await getALCInTransaction() }
    }

    func getALCInTransaction() async throws -> MeterReading {
        switch try requireTXMeters() {
        case .ft817:
            let bars = try await ft817Bars()
            let value = try await ft817Value(bars?.alc, table: Self.ft817ALC)
            // Hamlib's ALC level is the table value, 0...100.
            return MeterReading(kind: .alc, raw: bars?.alc ?? 0, normalized: value, physicalValue: value)
        case .ft897:
            guard try await ft897KeyedStatus() != nil else {
                return MeterReading(kind: .alc, raw: 0, normalized: 0, physicalValue: 0)
            }
            let bytes = try await sendStatusCommand(opcode: 0xBD, expectedLength: 2)
            let raw = Int(bytes[bytes.startIndex] >> 4)
            return MeterReading(kind: .alc, raw: raw, normalized: Double(raw), physicalValue: Double(raw))
        case .ft857:
            throw RigError.unsupportedOperation("ALC meter is not available on the FT-857")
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

    // MARK: - Wire reads

    /// FT-817: `nil` when not keyed, else the `BD` bars (power, SWR, ALC).
    private func ft817Bars() async throws -> (power: Int, swr: Int, alc: Int)? {
        let status = try await sendStatusCommand(opcode: 0xF7, expectedLength: 1)
        guard status[status.startIndex] != 0xFF else { return nil }   // ft817_get_ptt
        let bytes = try await sendStatusCommand(opcode: 0xBD, expectedLength: 2)
        let first = Int(bytes[bytes.startIndex]), second = Int(bytes[bytes.startIndex + 1])
        return (power: (first & 0xF0) >> 4, swr: (second & 0xF0) >> 4, alc: first & 0x0F)
    }

    private func ft817Value(_ bars: Int?, table: FloatCalibrationTable) async throws -> Double {
        guard let bars else { return lastTXMeterValue }
        lastTXMeterValue = table.value(forRaw: bars)
        return lastTXMeterValue
    }

    /// FT-857: power bars and watts, both 0 when not keyed.
    private func ft857PowerWatts() async throws -> (bars: Int, watts: Double) {
        let status = try await sendStatusCommand(opcode: 0xF7, expectedLength: 1)
        let byte = status[status.startIndex]
        guard byte & 0x80 == 0 else { return (0, 0) }
        let bars = Int(byte & 0x0F)
        let frequency = try await getFrequencyInTransaction(vfo: .a)
        let divider: Double
        switch frequency {
        case 144_000_000..<148_000_000: divider = 2
        case 420_000_000..<450_000_000: divider = 5
        default: divider = 1
        }
        return (bars, Self.ft857PowerWatts.value(forRaw: bars) / divider)
    }

    /// FT-897: the `F7` byte while keyed (bit 7 clear), else nil.
    private func ft897KeyedStatus() async throws -> UInt8? {
        let status = try await sendStatusCommand(opcode: 0xF7, expectedLength: 1)
        let byte = status[status.startIndex]
        return byte & 0x80 == 0 ? byte : nil
    }

    private func ft897Bars() async throws -> Int {
        Int((try await ft897KeyedStatus() ?? 0) & 0x0F)
    }
}

extension YaesuPortableCAT: SupportsMeterSourcedLevels {
    func meterSourcedLevelNames() -> Set<String> { ["RFPOWER"] }

    /// The value Hamlib's `RFPOWER` get level returns on these radios: watts on the
    /// FT-817/818 and FT-857 (the table value), `bars / 15` on the FT-897.
    func meterSourcedLevel(_ name: String) async throws -> Double {
        try await withCATTransaction {
            let style = try requireTXMeters()
            let reading = try await getRFPowerOutInTransaction()
            return style == .ft897 ? reading.normalized : (reading.physicalValue ?? 0)
        }
    }
}
