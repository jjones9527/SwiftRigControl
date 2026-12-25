import Foundation

/// The per-model shape of Icom `27 00` scope data: Hamlib's
/// `spectrum_scope_caps` and `spectrum_scopes` (Hamlib `ba5c3640c`).
internal struct IcomSpectrumScopeCaps: Sendable, Equatable {
    /// Points in one sweep (`spectrum_line_length`).
    let lineLength: Int
    /// Points per data division over USB (`single_frame_data_length`).
    let divisionLength: Int
    /// Highest amplitude (`data_level_max`).
    let maxAmplitude: UInt8
    /// Whether the radio has a sub-receiver scope (`spectrum_scopes` lists "Sub").
    let hasSubScope: Bool
    /// Whether Hamlib declares `RIG_FUNC_SCOPE` (`27 10`, scope on/off) for
    /// the model. Starting the stream switches the scope on only on these;
    /// on the others it only enables data output (`27 11`).
    let switchesScope: Bool

    /// The models Hamlib gives a spectrum scope, and nothing else.
    static func forModel(_ model: IcomRadioModel) -> IcomSpectrumScopeCaps? {
        switch model {
        // ic7300.c:208-215 (IC-7300), 318-325 (IC-7300MK2); one scope (541, 792);
        // IC7300_FUNCS has RIG_FUNC_SCOPE (ic7300.c:48).
        case .ic7300, .ic7300mk2:
            return .init(lineLength: 475, divisionLength: 50, maxAmplitude: 160,
                         hasSubScope: false, switchesScope: true)
        // ic705.c:188-195, one scope (466), RIG_FUNC_SCOPE (42).
        case .ic705:
            return .init(lineLength: 475, divisionLength: 50, maxAmplitude: 160,
                         hasSubScope: false, switchesScope: true)
        // ic905.c:181-188, one scope (367), RIG_FUNC_SCOPE (44).
        case .ic905:
            return .init(lineLength: 475, divisionLength: 50, maxAmplitude: 160,
                         hasSubScope: false, switchesScope: true)
        // ic9700.c:174-181, Main and Sub (422-433), RIG_FUNC_SCOPE (47).
        case .ic9700:
            return .init(lineLength: 475, divisionLength: 50, maxAmplitude: 160,
                         hasSubScope: true, switchesScope: true)
        // icr8600.c:133-140, one scope (262); no RIG_FUNC_SCOPE (39-41).
        case .icr8600:
            return .init(lineLength: 475, divisionLength: 50, maxAmplitude: 160,
                         hasSubScope: false, switchesScope: false)
        // ic7610.c:174-181, Main and Sub (400-411); no RIG_FUNC_SCOPE (41).
        case .ic7610:
            return .init(lineLength: 689, divisionLength: 50, maxAmplitude: 200,
                         hasSubScope: true, switchesScope: false)
        // ic7760.c:145-152, Main and Sub (408-411), RIG_FUNC_SCOPE (39).
        case .ic7760:
            return .init(lineLength: 689, divisionLength: 50, maxAmplitude: 200,
                         hasSubScope: true, switchesScope: true)
        // ic785x.c:164-171, Main and Sub (387-398); no RIG_FUNC_SCOPE (39).
        case .ic7850, .ic7851:
            return .init(lineLength: 689, divisionLength: 50, maxAmplitude: 200,
                         hasSubScope: true, switchesScope: false)
        default:
            return nil
        }
    }
}

/// Reassembles Icom `27 00` frames into ``ScopeFrame`` sweeps.
///
/// Follows `icom_parse_spectrum_frame` (`rigs/icom/icom.c:9467-9687`,
/// Hamlib `ba5c3640c`). The bytes after `27 00` are:
///
/// ```
/// [0] scope (00 main, 01 sub)   [1] division (BCD)   [2] divisions (BCD)
/// division 1 only:
/// [3] mode (00 center, 01 fixed, 02 scroll-C, 03 scroll-F)
/// [4..]   centre or lower edge, 5 bytes BCD (6 on the IC-905's 10 GHz band)
/// [..]    span (+/- half width, always 5 bytes) or upper edge
/// [..]    out-of-range flag            -> a 15-byte header with 5-byte frequencies
/// then amplitudes
/// ```
///
/// Over USB a sweep is a header-only division 1 followed by divisions of
/// `divisionLength` points; over LAN the whole sweep is one division.
///
/// Divergence: Hamlib copies each division to its offset and fires at the
/// last division if it saw a header (`icom.c:9663`), so a lost middle
/// division leaves zeros in the line. Here divisions must arrive in order;
/// a gap drops the sweep, since a hole in a waterfall row is worse than a
/// row skipped.
internal struct IcomSpectrumScopeAssembler: Sendable {
    let caps: IcomSpectrumScopeCaps

    private struct Partial: Sendable {
        var header: ScopeFrame
        var nextDivision: Int
        var divisions: Int
        var amplitudes: [UInt8]
    }

    /// Partial sweeps by scope byte (0 main, 1 sub).
    private var partial: [UInt8: Partial] = [:]

    init(caps: IcomSpectrumScopeCaps) { self.caps = caps }

    /// Feeds the bytes after `27 00`. Returns a sweep when this division
    /// completes one; `nil` while one is in progress or when the data is
    /// malformed (which also drops that scope's partial sweep).
    mutating func ingest(_ body: [UInt8]) -> ScopeFrame? {
        guard body.count >= 3,
              let division = Self.bcdByte(body[1]), let divisions = Self.bcdByte(body[2]),
              division >= 1, divisions >= 1, division <= divisions else {
            return nil
        }
        let scope = body[0]
        guard scope == 0 || (scope == 1 && caps.hasSubScope) else { return nil }

        if division == 1 {
            partial[scope] = nil
            guard let (header, headerLength) = parseHeader(body, divisions: divisions) else { return nil }
            let data = Array(body[headerLength...])
            guard data.count <= caps.lineLength else { return nil }
            let line = Partial(header: header, nextDivision: 2, divisions: divisions, amplitudes: data)
            if divisions == 1 { return finish(line) }
            partial[scope] = line
            return nil
        }

        guard var line = partial[scope], line.nextDivision == division, line.divisions == divisions else {
            partial[scope] = nil
            return nil
        }
        let data = body[3...]
        guard line.amplitudes.count + data.count <= caps.lineLength else {
            partial[scope] = nil
            return nil
        }
        line.amplitudes += data
        line.nextDivision += 1
        if division == divisions {
            partial[scope] = nil
            return finish(line)
        }
        partial[scope] = line
        return nil
    }

    private func finish(_ line: Partial) -> ScopeFrame {
        let h = line.header
        return ScopeFrame(receiver: h.receiver, mode: h.mode, lowEdgeHz: h.lowEdgeHz,
                          highEdgeHz: h.highEdgeHz, centerHz: h.centerHz, spanHz: h.spanHz,
                          isOutOfRange: h.isOutOfRange, amplitudes: line.amplitudes,
                          maxAmplitude: caps.maxAmplitude)
    }

    /// Parses division 1's header; returns it with an empty amplitude list,
    /// and the header length.
    private func parseHeader(_ body: [UInt8], divisions: Int) -> (ScopeFrame, Int)? {
        let length = body.count
        guard length >= 15 else { return nil }
        // Header length, as `icom.c:9525-9550` decides it.
        let headerLength: Int
        if divisions > 1 {
            // A multi-division header carries no amplitudes.
            guard length <= 17 else { return nil }
            headerLength = length
        } else if length <= 17 {
            headerLength = length          // out of range: no amplitudes
        } else if length >= caps.lineLength + 15 {
            headerLength = length - caps.lineLength
        } else {
            headerLength = 15              // a partial line keeps the 5-byte header
        }

        let modeByte = body[3]
        // `icom_scope_frequency_length` (`icom.c:9447-9465`).
        let frequencyLength: Int
        switch (headerLength, modeByte) {
        case (15, _): frequencyLength = 5
        case (16, 0x00): frequencyLength = 6
        case (17, let m) where m != 0x00: frequencyLength = 6
        default: return nil
        }

        let mode: ScopeFrame.Mode
        let low, high, center, span: Int64
        let first = Array(body[4..<(4 + frequencyLength)])
        switch modeByte {
        case 0x00:
            // Centre and +/- half span; Hamlib doubles it (`icom.c:9576-9578`).
            mode = .center
            guard let c = Self.bcd(first),
                  let half = Self.bcd(Array(body[(4 + frequencyLength)..<(9 + frequencyLength)])) else {
                return nil
            }
            center = c
            span = half * 2
            low = c - half
            high = c + half
        case 0x01, 0x02, 0x03:
            mode = modeByte == 0x01 ? .fixed : modeByte == 0x02 ? .scrollCenter : .scrollFixed
            let second = Array(body[(4 + frequencyLength)..<(4 + 2 * frequencyLength)])
            guard let l = Self.signedEdge(first), let h = Self.signedEdge(second) else { return nil }
            low = l
            high = h
            span = h - l
            center = h - span / 2
        default:
            return nil
        }
        let outOfRangeIndex = modeByte == 0x00 ? 9 + frequencyLength : 4 + 2 * frequencyLength
        let header = ScopeFrame(
            receiver: body[0] == 1 ? .sub : .main, mode: mode,
            lowEdgeHz: low, highEdgeHz: high, centerHz: center, spanHz: span,
            isOutOfRange: body[outOfRangeIndex] != 0, amplitudes: [], maxAmplitude: caps.maxAmplitude)
        return (header, headerLength)
    }

    /// Little-endian packed BCD, or `nil` on a non-decimal nibble.
    static func bcd(_ bytes: [UInt8]) -> Int64? {
        var value: Int64 = 0
        for byte in bytes.reversed() {
            let high = byte >> 4, low = byte & 0x0F
            guard high <= 9, low <= 9 else { return nil }
            value = value * 100 + Int64(high) * 10 + Int64(low)
        }
        return value
    }

    /// A Fixed / Scroll edge: an `F` in the most significant digit marks a
    /// negative frequency (`icom_scope_edge_freq`, `icom.c:9422-9442`).
    static func signedEdge(_ bytes: [UInt8]) -> Int64? {
        guard let last = bytes.last, last & 0xF0 == 0xF0 else { return bcd(bytes) }
        var digits = bytes
        digits[digits.count - 1] = last & 0x0F
        return bcd(digits).map { -$0 }
    }

    private static func bcdByte(_ byte: UInt8) -> Int? {
        bcd([byte]).map(Int.init)
    }
}
