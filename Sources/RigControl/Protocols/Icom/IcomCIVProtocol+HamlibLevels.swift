import Foundation

// MARK: - Hamlib-unit levels (icom_set_level / icom_get_level)
//
// Hamlib's generic Icom encoding (icom.c:3577-3680, 3795-3960, and the
// matching get path):
// - float levels in 0.0 ... 1.0 are the nearest code to v * 255, 4-digit BCD
//   big endian, read back as raw / 255. A value whose nearest code is off
//   0000-0255 is refused (icom_level_code, icom.c:3405-3418 and its use at
//   icom.c:3781 at 814b01163; upstream fc2ef3320 replaced truncation);
// - integer levels (BKINDL, IF) are sent and read unscaled as 4-digit BCD
//   (0-9999; Hamlib sends BKINDL 1515 as `15 15`). Hamlib's IF is
//   therefore the raw knob value, not Hz, on Icom;
// - AGC_TIME is an index into agc_level (or agc_level2 in AM), sent with
//   `1A 04`. Hamlib writes the index as a raw byte but reads it as BCD; the
//   Icom CI-V guides specify BCD, so both directions use BCD here
//   (indices 10-13 differ from Hamlib's write);
// - VOXDELAY is a 1-digit-pair BCD in tenths of a second through each
//   model's `1A 05` menu (or `1A 03 55` on the IC-7200);
// - USB_AF is a 0-255 level through the model's `1A 05` menu (CMD_DAT_LVL).
// Which models carry each level is gated by HamlibLevelManifest.

extension IcomCIVProtocol: SupportsHamlibLevels {

    /// `14 xx` sub-commands (icom_defs.h S_LVL_*).
    ///
    /// RFPOWER is here so rigctld's `L RFPOWER` sends Hamlib's code for the
    /// fraction (`icom.c:3946-3948`, `3781` at 814b01163) instead of going
    /// through the whole-percent ``setPower(_:)``: 0.5 is `14 0A 01 28`,
    /// not 50% = 127. The manifest still decides which models have it.
    ///
    /// MICGAIN, COMP, MONITOR_GAIN and VOXGAIN are here for the same reason
    /// (`icom.c:3951-3968`, `4074-4107` at ba5c3640c): `L MICGAIN 0.333` is
    /// code 85, where the whole-percent ``setMicGain(_:)`` would send 84, and
    /// `l MICGAIN` prints `code / 255`.
    static let hamlibLevelSubcommands: [HamlibLevel: UInt8] = [
        .ifShift: 0x04, .audioPeakFilter: 0x05, .pbtInner: 0x07, .pbtOuter: 0x08,
        .rfPower: 0x0A, .micGain: 0x0B, .compressor: 0x0E,
        .notchRaw: 0x0D, .breakInDelay: 0x0F, .balance: 0x10,
        .monitorGain: 0x15, .voxGain: 0x16, .antiVOX: 0x17,
    ]

    /// Hamlib agc_level / agc_level2 (icom.c:373-380), seconds by index.
    static let agcTimeSeconds: [Double] = [0, 0.1, 0.2, 0.3, 0.5, 0.8, 1.2, 1.6, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0]
    static let agcTimeSecondsAM: [Double] = [0, 0.3, 0.5, 0.8, 1.2, 1.6, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]

    /// `1A 05` menu for USB AF output, from each backend's extcmds.
    static func usbAFMenuItem(for model: IcomRadioModel) -> [UInt8]? {
        switch model {
        case .ic7300: return [0x00, 0x60]        // ic7300.c:155
        case .ic7300mk2: return [0x00, 0x70]     // ic7300.c:172
        case .ic9700: return [0x01, 0x06]        // ic9700.c:147
        case .ic705: return [0x01, 0x10]         // ic705.c:161
        case .ic905: return [0x01, 0x18]         // ic905.c:159
        case .ic7610: return [0x00, 0x82]        // ic7610.c:139
        case .ic7850, .ic7851: return [0x00, 0x52] // ic785x.c:129
        case .icr8600: return [0x00, 0x81]       // icr8600.c:94
        default: return nil
        }
    }

    /// The IC-R75 takes `PBT_IN`/`PBT_OUT` in Hz around code 128, as
    /// ``HamlibLevel/Unit/real`` (`icom.c:3767-3771`, `4951-4968` at
    /// 814b01163); everything else is ``HamlibLevel/unit``.
    /// - Parameters:
    ///   - level: The level.
    ///   - model: The radio's `RadioDefinition.fullName` (unused).
    /// - Returns: The unit for this radio.
    public func hamlibLevelUnit(_ level: HamlibLevel, model: String) -> HamlibLevel.Unit {
        Self.isR75PassbandTuning(level, radioModel) ? .real : level.unit
    }

    static func isR75PassbandTuning(_ level: HamlibLevel, _ model: IcomRadioModel) -> Bool {
        model == .icr75 && (level == .pbtInner || level == .pbtOuter)
    }

    public func readableHamlibLevels(model: String) -> Set<HamlibLevel> { supportedHamlibLevels }
    public func writableHamlibLevels(model: String) -> Set<HamlibLevel> { supportedHamlibLevels }

    private var supportedHamlibLevels: Set<HamlibLevel> {
        var levels = Set(Self.hamlibLevelSubcommands.keys)
        // `L IF` / `l IF` refuse without I/O where `14 04` is not defined,
        // even on the IC-7100, whose Hamlib caps declare it (see
        // RigCapabilities.supportsIFShift). dump_state still prints Hamlib's mask.
        if !capabilities.supportsIFShift { levels.remove(.ifShift) }
        levels.insert(.agcTime)
        if [.icr75, .icr8600, .icr9500].contains(radioModel) { levels.insert(.cwPitch) }
        if (try? voxDelayPrefix()) != nil { levels.insert(.voxDelay) }
        if Self.usbAFMenuItem(for: radioModel) != nil { levels.insert(.usbAF) }
        return levels
    }

    public func setHamlibLevel(_ level: HamlibLevel, value: Double, model: String) async throws {
        try await withCATTransaction {
            let (command, data) = try await hamlibLevelFrame(level, value: value)
            try await sendFrame(CIVFrame(to: civAddress, command: command, data: data))
            guard try await receiveFrame().isAck else {
                throw RigError.commandFailed("Radio rejected \(level.rawValue)")
            }
        }
    }

    public func hamlibLevel(_ level: HamlibLevel, model: String) async throws -> Double {
        try await withCATTransaction {
            let (command, prefix) = try hamlibLevelAddress(level)
            try await sendFrame(CIVFrame(to: civAddress, command: command, data: prefix))
            let response = try await receiveFrame()
            guard response.command == command, response.data.count > prefix.count,
                  Array(response.data.prefix(prefix.count)) == prefix else {
                throw RigError.invalidResponse
            }
            let raw = try Self.decodeBCD(Array(response.data.dropFirst(prefix.count)))
            switch level {
            case .agcTime:
                let table = try await currentModeIsAM() ? Self.agcTimeSecondsAM : Self.agcTimeSeconds
                guard raw < table.count else { throw RigError.invalidResponse }
                return table[raw]
            case .cwPitch where radioModel == .icr75:
                guard response.data.count == prefix.count + 2, (300...900).contains(raw) else {
                    throw RigError.invalidResponse
                }
                return Double(raw)
            case .cwPitch where radioModel == .icr8600 || radioModel == .icr9500:
                guard response.data.count == 2, (0...255).contains(raw) else { throw RigError.invalidResponse }
                return Double(Self.decodeCWPitch(byte: raw))
            case _ where Self.isR75PassbandTuning(level, radioModel):
                // icom_get_level (icom.c:4951-4968 at 814b01163): 255 is
                // +1280 Hz, otherwise (code - 128) * 10 Hz.
                return raw == 255 ? 1280 : Double(raw - 128) * 10
            case .rfPower where radioModel == .xieguG90:
                // At full power the G90 answers 02 5F (265); g90_get_level
                // clamps it to 1.0 (xiegu.c:1548-1556 at 814b01163).
                return min(Self.hamlibFraction(raw), 1)
            default:
                return level.unit == .normalized ? Self.hamlibFraction(raw) : Double(raw)
            }
        }
    }

    /// A 0..1 level read back: `(float) code / 255` (icom.c:4942 at
    /// 814b01163). Made in `Float`, as Hamlib does, so `%f` prints the same
    /// digits: as a `Double`, codes 80, 131 and 182 print one unit
    /// differently in the sixth decimal.
    static func hamlibFraction(_ code: Int) -> Double {
        Double(Float(code) / 255)
    }

    // MARK: Encoding

    /// Command bytes and the prefix that precedes the value.
    func hamlibLevelAddress(_ level: HamlibLevel) throws -> (command: [UInt8], prefix: [UInt8]) {
        switch level {
        case .antiVOX where radioModel == .ic910h:
            return ([0x1A], [0x04])                 // C_CTL_MEM S_MEM_ANTIVOX (icom.c)
        case .voxGain where radioModel == .ic910h:
            // C_CTL_MEM S_MEM_VOXGAIN (icom.c:4074-4085 at ba5c3640c,
            // icom_defs.h:409).
            return ([0x1A], [0x02])
        case .agcTime:
            return ([0x1A], [0x04])
        case .voxDelay:
            return ([0x1A], try voxDelayPrefix())
        case .usbAF:
            guard let item = Self.usbAFMenuItem(for: radioModel) else { break }
            return ([0x1A], [0x05] + item)
        case .cwPitch where radioModel == .icr75:
            return ([0x1A], [0x02, 0x10])
        case .cwPitch where radioModel == .icr8600 || radioModel == .icr9500:
            return ([0x14, 0x09], [])
        default:
            if let sub = Self.hamlibLevelSubcommands[level] { return ([0x14, sub], []) }
        }
        throw RigError.unsupportedOperation("\(level.rawValue) is not available on \(radioModel.rawValue)")
    }

    private func hamlibLevelFrame(_ level: HamlibLevel, value: Double) async throws -> (command: [UInt8], data: [UInt8]) {
        let (command, prefix) = try hamlibLevelAddress(level)
        switch level {
        case .agcTime:
            let table = try await currentModeIsAM() ? Self.agcTimeSecondsAM : Self.agcTimeSeconds
            // icom_set_level: the last index whose time is <= the request.
            let index = table.lastIndex { $0 <= value } ?? 0
            return (command, prefix + Self.encodeBCD(index, digits: 2))
        case .voxDelay:
            let tenths = Int(value.rounded())
            guard (0...99).contains(tenths) else { throw RigError.invalidParameter("VOXDELAY must be 0 ... 99 tenths") }
            return (command, prefix + Self.encodeBCD(tenths, digits: 2))
        case .cwPitch where radioModel == .icr75:
            guard value.isFinite, value.rounded() == value, (300...900).contains(value) else {
                throw RigError.invalidParameter("CWPITCH must be 300 ... 900 Hz")
            }
            return (command, prefix + Self.encodeBCD(Int(value), digits: 4))
        case .cwPitch where radioModel == .icr8600 || radioModel == .icr9500:
            guard value.isFinite, value.rounded() == value, (300...900).contains(value) else {
                throw RigError.invalidParameter("CWPITCH must be 300 ... 900 Hz")
            }
            return (command, Self.encodeBCD(Int(Self.encodeCWPitch(hz: Int(value))), digits: 4))
        case _ where Self.isR75PassbandTuning(level, radioModel):
            guard let code = Self.r75PassbandCode(hz: value) else {
                throw RigError.invalidParameter("\(level.rawValue) must be above -1290 Hz on the IC-R75 (got \(value))")
            }
            return (command, prefix + Self.encodeBCD(code, digits: 4))
        default:
            // icom_set_level: floats go out as the nearest code
            // (icom.c:3781), integers (BKINDL, IF) unscaled; both as 4-digit
            // BCD (to_bcd_be, icom.c).
            if level.unit == .normalized {
                guard let code = HamlibLevelCode.code(for: value) else {
                    throw RigError.invalidParameter("\(level.rawValue) must be 0.0 ... 1.0 (got \(value))")
                }
                return (command, prefix + Self.encodeBCD(code, digits: 4))
            }
            guard value.isFinite, (-0.5..<9999.5).contains(value) else {
                throw RigError.invalidParameter("\(level.rawValue) must map to 0 ... 9999 (got \(value))")
            }
            return (command, prefix + Self.encodeBCD(Int(value.rounded()), digits: 4))
        }
    }

    /// The IC-R75 passband-tuning code for `hz`, as icom_set_level makes
    /// it (`icom.c:3767-3777` at 814b01163): `(int)(val.f / 10.0 + 128)`,
    /// truncated toward zero from the `float` value, and capped at 255, so
    /// anything above +1270 Hz is code 255 (+1280 Hz). Hamlib sends a
    /// negative code (-1290 Hz or below) as malformed BCD; that is refused
    /// here, as is a non-finite value. The declared range is ±1280 Hz in
    /// 15 Hz steps (`icr75.c:140-141`), which Hamlib does not enforce.
    static func r75PassbandCode(hz: Double) -> Int? {
        guard hz.isFinite else { return nil }
        let code = (Double(Float(hz)) / 10 + 128).rounded(.towardZero)
        guard code >= 0 else { return nil }
        return Int(min(code, 255))
    }

    /// Whether the current VFO is in AM, for the AGC_TIME table. Reads `04`
    /// directly so no VFO is selected.
    private func currentModeIsAM() async throws -> Bool {
        try await sendFrame(CIVFrame(to: civAddress, command: [0x04], data: []))
        let response = try await receiveFrame()
        guard response.command == [0x04], let mode = response.data.first else { throw RigError.invalidResponse }
        return mode == CIVFrame.ModeCode.am
    }

    static func encodeBCD(_ value: Int, digits: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        var remaining = value
        for _ in 0..<(digits / 2) {
            let pair = remaining % 100
            bytes.insert(UInt8((pair / 10) << 4 | pair % 10), at: 0)
            remaining /= 100
        }
        return bytes
    }

    static func decodeBCD(_ bytes: [UInt8]) throws -> Int {
        try bytes.reduce(0) { total, byte in
            let high = Int(byte >> 4), low = Int(byte & 0x0F)
            guard high <= 9, low <= 9 else { throw RigError.invalidResponse }
            return total * 100 + high * 10 + low
        }
    }
}
