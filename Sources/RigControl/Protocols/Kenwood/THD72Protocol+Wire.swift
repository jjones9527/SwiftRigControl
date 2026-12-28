import Foundation

extension THD72Protocol {
    // MARK: - FO string helpers

    // Wire helpers run only while a public operation owns the CAT gate.

    /// Fetches the packed frequency-object string for the given VFO.
    /// Command: `FO n` — response: `FO n,<52-char payload>`
    func fetchFOString(vfo: VFO) async throws -> String {
        let vfoChar = vfoCharacter(vfo)
        try await sendCommand("FO \(vfoChar)")
        let response = try await receiveResponse()
        // Response starts with "FO n," — payload begins at index 5
        guard response.hasPrefix("FO \(vfoChar),"), response.count >= 17 else {
            throw RigError.invalidResponse
        }
        return response
    }

    /// Writes back a modified FO string to set frequency, mode, or other fields.
    /// The radio echoes the command; consume that echo.
    func sendFOString(_ foString: String) async throws {
        try await sendCommand(foString)
        _ = try await receiveResponse()  // consume echo
    }

    /// TH-D74/D75: `freq` rounded to the band's tuning step, as Hamlib's
    /// `thd74_set_freq` (thd74.c:495-526 at ba5c3640c): the fine step
    /// (`thd74tuningstep_fine`) when fine tuning is on, else the receive step
    /// (`thd74tuningstep`), read from the same `FO` record
    /// (`b,freq,offset,rx step,tx step,mode,fine on,fine step,...`, `thd7x_parse_fo`).
    /// Hamlib answers RIG_EPROTO for a record it cannot parse; here an
    /// unreadable step leaves the frequency as given (the radio decides).
    static func thd74RoundedToStep(_ hz: UInt64, record: String) -> UInt64 {
        let fields = record.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count > 7, fields[3].count == 1, fields[6].count == 1, fields[7].count == 1,
              let fine = Int(fields[6]), (0...1).contains(fine) else { return hz }
        let step: Int
        if fine == 1 {
            guard let index = Int(fields[7]), fineSteps.indices.contains(index) else { return hz }
            step = fineSteps[index]
        } else {
            // `thd7x_step_field`: 0-9, then A and B for 10 and 11.
            guard let code = fields[3].first, let index = Int(String(code), radix: 12),
                  code.isNumber || code == "A" || code == "B", steps.indices.contains(index) else { return hz }
            step = steps[index]
        }
        // `round(freq / ts) * ts`: halves round away from zero.
        let units = (Double(hz) / Double(step)).rounded(.toNearestOrAwayFromZero)
        return UInt64(units) * UInt64(step)
    }

    /// Parses the 10-digit frequency from an FO response string.
    /// Frequency starts at character index 5 (after "FO n,").
    func parseFrequency(from foString: String) throws -> UInt64 {
        let chars = Array(foString)
        guard chars.count >= 15 else { throw RigError.invalidResponse }
        let freqString = String(chars[5..<15])
        guard let freq = UInt64(freqString) else { throw RigError.invalidResponse }
        return freq
    }

    /// Parses the mode from the mode-field of an FO response string.
    /// Position depends on the ``Family`` variant — 51 for TH-D72,
    /// 31 for TH-D74.
    /// 0 = FM, 1 = FM-N, 2 = AM
    func parseMode(from foString: String) throws -> Mode {
        let offset = family.modeCharOffset
        let minLen = family.minimumResponseLength
        guard foString.count >= minLen else { throw RigError.invalidResponse }
        let modeChar = foString[foString.index(foString.startIndex, offsetBy: offset)]
        switch modeChar {
        case "0": return .fm
        case "1": return .fmN
        case "2": return .am
        default:  throw RigError.invalidResponse
        }
    }

    /// Maps a Mode to the TH-D72 mode index used in the FO string.
    func modeToTHD72Index(_ mode: Mode) throws -> Int {
        switch mode {
        case .fm:  return 0
        case .fmN: return 1
        case .am:  return 2
        default:
            throw RigError.unsupportedOperation("Mode \(mode) not supported by TH-D72")
        }
    }

    /// TH-D74/TH-D75 `MD band,mode` mapping from Hamlib `thd74_mode_table`.
    func modeToTHD74Index(_ mode: Mode) throws -> Int {
        switch mode {
        case .fm: return 0
        case .dstar: return 1
        case .am: return 2
        case .lsb: return 3
        case .usb: return 4
        case .cw: return 5
        case .fmN: return 6
        case .wfm: return 8
        case .cwR: return 9
        default:
            throw RigError.unsupportedOperation("Mode \(mode) not supported by TH-D74/TH-D75")
        }
    }

    func modeFromTHD74Index(_ index: Int) throws -> Mode {
        switch index {
        case 0: return .fm
        case 1, 7: return .dstar
        case 2: return .am
        case 3: return .lsb
        case 4: return .usb
        case 5: return .cw
        case 6: return .fmN
        case 8: return .wfm
        case 9: return .cwR
        default: throw RigError.invalidResponse
        }
    }

    func vfoCharacter(_ vfo: VFO) -> String {
        switch vfo {
        case .a, .main: return "0"
        case .b, .sub:  return "1"
        }
    }

    // MARK: - Transport

    /// Writes `command` and records the prefix its reply must carry.
    func sendCommand(_ command: String) async throws {
        var data = command.data(using: .ascii) ?? Data()
        data.append(THD72Protocol.terminator)
        expectReply(to: command)
        try await transport.write(data)
    }

    /// Reads the reply to the last command, reading past replies with another
    /// prefix (an APRS / NMEA line, a late reply) as thd72.c's and thd74.c's
    /// `kenwood_transaction` does (`KenwoodReplyMatching.swift`).
    func receiveResponse() async throws -> String {
        try await readMatchingReply()
    }

    /// Reads one reply, unchecked.
    func readReplyFrame() async throws -> String {
        let data = try await transport.readUntil(
            terminator: THD72Protocol.terminator,
            timeout: responseTimeout
        )
        var responseData = data
        if responseData.last == THD72Protocol.terminator {
            responseData.removeLast()
        }
        guard let response = String(data: responseData, encoding: .ascii) else {
            throw RigError.invalidResponse
        }
        return response
    }
}
