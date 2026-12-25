import Foundation

// MARK: - MemoryChannel <-> NativeChannel
//
// The Kenwood HF, Yaesu newcat and Kenwood handheld backends read and write a
// channel's stored contents only through their ports of Hamlib's own
// `get_channel` / `set_channel` (``NativeChannel``). Their
// `getMemoryChannel` / `setMemoryChannel` translate here.
//
// Reading keeps only what ``MemoryChannel`` can hold; fields it has no place
// for (RIT/XIT, tuning step, a repeater shift without an offset, scan group,
// transmit mode) are dropped. Writing is strict, as on Icom
// (`IcomCIVProtocol.fieldsBeyondFrequencyAndMode`): a field set on the channel
// that the radio's `set_channel` does not store fails that channel with
// `RigError.unsupportedOperation` before any I/O, and a value outside what the
// record can carry (a tone not in the radio's list, a name too long) with
// `RigError.invalidParameter`. Fields ``MemoryChannel`` cannot carry are
// written as the routine writes an unset `channel_t` field (zero, off).

/// What one radio's Hamlib `set_channel` routine stores, in ``MemoryChannel`` terms.
struct NativeChannelStorage: Sendable {
    /// `rig_strrmode` names the routine can write.
    var modes: Set<String>
    /// Longest name the record carries (Hamlib `chan_desc_sz`); 0 for none.
    var nameLength = 0
    /// Whether a transmit frequency (split) is stored.
    var split = false
    /// CTCSS encode tones the record can carry, tenths of a hertz; nil when not stored.
    var ctcssTones: [Int]?
    /// CTCSS squelch tones the record can carry; nil when not stored.
    var ctcssSquelchTones: [Int]?
    /// DCS codes the record can carry; nil when not stored.
    var dcsCodes: [Int]?
    /// The record has one squelch-type field: at most one of tone, tone squelch and DCS.
    var oneToneSetting = false
    /// Largest repeater offset in hertz, or nil when no shift and offset are stored.
    var maxDuplexOffset: Int?
    /// Whether the scan-skip (lockout) flag is stored.
    var skip = false
}

/// `rig_strrmode` names (misc.c:460-520 at ba5c3640c) for the modes the native
/// channel routines read and write.
enum HamlibModeName {
    static let modes: [String: Mode] = [
        "LSB": .lsb, "USB": .usb, "CW": .cw, "CWR": .cwR, "FM": .fm, "FMN": .fmN, "WFM": .wfm,
        "AM": .am, "AMN": .amN, "RTTY": .rtty, "RTTYR": .rttyR, "PKTLSB": .dataLSB, "PKTUSB": .dataUSB,
        "PKTFM": .dataFM, "PKTFMN": .dataFMN, "PKTAM": .dataAM, "C4FM": .c4fm, "D-STAR": .dstar,
        "PSK": .psk, "PSKR": .pskR, "AMS": .amSync, "USBD2": .dataUSB2, "USBD3": .dataUSB3,
        "LSBD2": .dataLSB2, "LSBD3": .dataLSB3,
    ]

    static func name(for mode: Mode) -> String? {
        modes.first(where: { $0.value == mode })?.key
    }
}

extension MemoryChannel {

    /// The channel a native read returned, as a ``MemoryChannel``.
    ///
    /// - Parameters:
    ///   - native: The record.
    ///   - crossTones: Whether the backend reports a cross tone in the four
    ///     tone fields as `thd74_channel_tones` does (thd74.c:2234 at
    ///     ba5c3640c). Other backends fill them independently (`thd72` sets
    ///     only `dcs_code` for plain DCS, thd72.c:1380; `ftx1` both CTCSS
    ///     fields for TSQL), so their combinations are not read as cross.
    /// - Throws: `RigError.invalidResponse` for a mode ``Mode`` has no case for
    ///   (the record's mode field did not decode).
    init(native: NativeChannel, crossTones: Bool = false) throws {
        guard let mode = HamlibModeName.modes[native.mode] else { throw RigError.invalidResponse }
        // kenwood_get_channel reports a split with a zero transmit frequency when
        // the MW1 side holds zeros (kenwood.c:6673-6682 at ba5c3640c); zero is not a frequency.
        let split = native.split && native.txFrequency > 0
        // A shift with no offset (newcat records carry only the direction) has no
        // MemoryChannel form and is dropped.
        let offset = abs(native.offset)
        let duplex: Int? = switch native.shift {
        case "+" where offset > 0: offset
        case "-" where offset > 0: -offset
        default: nil
        }
        let dcs = native.dcsCode != 0 ? native.dcsCode : native.dcsSquelch
        let cross = crossTones ? Self.crossToneMode(native) : nil
        self.init(
            number: native.number,
            frequency: UInt64(native.frequency.rounded()),
            mode: mode,
            name: native.name.isEmpty ? nil : native.name,
            splitEnabled: split ? true : nil,
            txFrequency: split ? UInt64(native.txFrequency.rounded()) : nil,
            toneFrequency: native.ctcssTone > 0 ? Double(native.ctcssTone) / 10 : nil,
            toneSqelchFrequency: native.ctcssSquelch > 0 ? Double(native.ctcssSquelch) / 10 : nil,
            dcsCode: dcs > 0 ? dcs : nil,
            crossToneMode: cross,
            duplexOffset: duplex,
            skipScan: native.skip ? true : nil
        )
    }

    /// The cross tone in Hamlib's four tone fields, as `thd74_channel_tones`
    /// sets them for cross selectors 0-3 (thd74.c:2244-2265 at ba5c3640c) and
    /// `thd75_channel_tones_to_me` reads them back (thd74.c:2097-2121); nil for
    /// TONE (`ctcss_tone`), TSQL (`ctcss_sql`), DCS (both DCS fields) or none.
    static func crossToneMode(_ native: NativeChannel) -> CrossToneMode? {
        let tone = native.ctcssTone > 0, squelch = native.ctcssSquelch > 0
        let code = native.dcsCode > 0, codeSquelch = native.dcsSquelch > 0
        switch (tone, squelch, code, codeSquelch) {
        case (true, true, false, false): return .toneToTone
        case (true, false, false, true): return .toneToDCS
        case (false, true, true, false): return .dcsToTone
        case (false, false, true, false): return .dcsTransmitOnly
        default: return nil
        }
    }

    /// The native record for this channel, or a refusal before any I/O.
    ///
    /// - Parameters:
    ///   - storage: What the radio's `set_channel` stores.
    ///   - radio: Name used in error messages.
    /// - Throws: `RigError.unsupportedOperation` naming every field set here that
    ///   the radio does not store; `RigError.modeNotSupported` for a mode it cannot
    ///   store; `RigError.invalidParameter` for a value the record cannot carry.
    func nativeChannel(storing storage: NativeChannelStorage, radio: String) throws -> NativeChannel {
        let hasName = !(name ?? "").isEmpty
        let isSplit = splitEnabled == true || txFrequency != nil
        let hasOffset = (duplexOffset ?? 0) != 0
        var refused: [String] = []
        if hasName && storage.nameLength == 0 { refused.append("name") }
        if isSplit && !storage.split { refused.append("split") }
        if toneFrequency != nil && storage.ctcssTones == nil { refused.append("tone") }
        if toneSqelchFrequency != nil && storage.ctcssSquelchTones == nil { refused.append("tone squelch") }
        if dcsCode != nil && storage.dcsCodes == nil { refused.append("DCS code") }
        // No native writer ported here stores a cross tone (the TH-D74/D75,
        // whose Hamlib routine does, have no CAT write; see THD72Protocol).
        if crossToneMode != nil { refused.append("cross tone") }
        if hasOffset && storage.maxDuplexOffset == nil { refused.append("duplex offset") }
        if skipScan == true && !storage.skip { refused.append("scan skip") }
        if lockout == true { refused.append("lockout") }
        if filterSelection != nil { refused.append("filter") }
        if powerLevel != nil { refused.append("power level") }
        guard refused.isEmpty else {
            throw RigError.unsupportedOperation(
                "\(radio) memory channels cannot store \(refused.joined(separator: ", "))")
        }

        let mode = try Self.foldingDataFlag(mode, dataMode)
        guard let modeName = HamlibModeName.name(for: mode), storage.modes.contains(modeName) else {
            throw RigError.modeNotSupported(mode, frequency: frequency)
        }
        guard frequency > 0 else { throw RigError.invalidParameter("A memory channel needs a frequency") }

        var native = NativeChannel(number: number, frequency: Double(frequency), mode: modeName)
        if let name, hasName {
            guard name.count <= storage.nameLength else {
                throw RigError.invalidParameter("\(radio) memory names hold \(storage.nameLength) characters")
            }
            // The name is the last field of a `;`- or CR-terminated frame.
            guard name.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) && $0 != ";" && $0 != "," }) else {
                throw RigError.invalidParameter("Memory names must be printable ASCII without ';' or ','")
            }
            native.name = name
        }
        if isSplit {
            guard splitEnabled == true, let txFrequency, txFrequency > 0 else {
                throw RigError.invalidParameter("A split channel needs splitEnabled and a transmit frequency")
            }
            native.split = true
            native.txFrequency = Double(txFrequency)
            native.txMode = modeName  // MemoryChannel has no transmit mode
        }

        func tenths(_ hz: Double?, in list: [Int]?, _ field: String) throws -> Int {
            guard let hz else { return 0 }
            let value = Int((hz * 10).rounded())
            guard let list, list.contains(value) else {
                throw RigError.invalidParameter("\(radio) cannot store a \(field) of \(hz) Hz")
            }
            return value
        }
        native.ctcssTone = try tenths(toneFrequency, in: storage.ctcssTones, "tone")
        native.ctcssSquelch = try tenths(toneSqelchFrequency, in: storage.ctcssSquelchTones, "tone squelch")
        if let dcsCode {
            guard storage.dcsCodes?.contains(dcsCode) == true else {
                throw RigError.invalidParameter("\(radio) cannot store DCS code \(dcsCode)")
            }
            native.dcsCode = dcsCode
            native.dcsSquelch = dcsCode
        }
        let toneSettings = [toneFrequency != nil, toneSqelchFrequency != nil, dcsCode != nil].filter { $0 }.count
        if storage.oneToneSetting && toneSettings > 1 {
            throw RigError.invalidParameter("\(radio) memory channels store one of tone, tone squelch and DCS")
        }

        if let duplexOffset, duplexOffset != 0, let maximum = storage.maxDuplexOffset {
            guard abs(duplexOffset) <= maximum else {
                throw RigError.invalidParameter("\(radio) cannot store a duplex offset of \(duplexOffset) Hz")
            }
            native.shift = duplexOffset > 0 ? "+" : "-"
            native.offset = abs(duplexOffset)
        }
        native.skip = skipScan == true
        return native
    }

    /// The channel's mode with its `dataMode` flag folded in, as on Icom
    /// (`IcomCIVProtocol.memoryMode`).
    static func foldingDataFlag(_ mode: Mode, _ dataMode: Bool?) throws -> Mode {
        let dataVariants: [Mode: Mode] = [.usb: .dataUSB, .lsb: .dataLSB, .fm: .dataFM, .fmN: .dataFMN, .am: .dataAM]
        let isData = dataVariants.values.contains(mode)
        switch dataMode {
        case nil:
            return mode
        case false?:
            guard !isData else { throw RigError.invalidParameter("dataMode false contradicts mode \(mode)") }
            return mode
        case true?:
            if isData { return mode }
            guard let folded = dataVariants[mode] else {
                throw RigError.invalidParameter("Mode \(mode) has no DATA variant")
            }
            return folded
        }
    }
}
