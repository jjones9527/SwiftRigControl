import Foundation

// MARK: - rigctld `w` / `W` (send_cmd, send_cmd_rx)
//
// A port of Hamlib's `send_cmd` action (rigctl_parse.c:5882-6483 at
// 814b01163, raw CI-V collection from 765904d4a), less the flrig and
// netrigctl branches. Hamlib's quirks are kept because clients parse the
// reply byte for byte:
//
// - Text replies are read up to `;` per `;` in the command (Kenwood/Yaesu),
//   up to `0xFD` per `xfd` in it, or line by line until the radio goes
//   quiet. Each reply prints as text followed by `\n` when the command has
//   no `;`/`xfd`, else by a NUL byte (`cmdcount == 1 ? '\n' : '\0'`,
//   rigctl_parse.c:6453), so `w FA;` answers `FA00014074000;\0`.
// - A reply with a byte above 0x7F prints as `\0xNN...` and its length,
//   and ends the read (rigctl_parse.c:6420-6449).
// - Icom: the command is hex (`xFE xFE x94 xE0 x03 xFD`, `\0xFE...`); `0xFD`
//   is appended if missing; one frame per `0xFD` sent is collected, keeping
//   only frames addressed to the command's controller, so the echo is
//   dropped (icom_collect_replies, rigctl_parse.c:6026-6083).
// - A read that times out ends the reply and is not an error, so a command
//   the radio does not answer prints nothing (and, in default mode, no RPRT).
//
// Divergence: the line-by-line read stops after `maxReads` replies; Hamlib
// would read for as long as a streaming radio keeps talking.

/// One `w` / `W` request, prepared as Hamlib prepares it.
struct RigctldRawCommand: Sendable, Equatable {
    /// Hamlib's `BUFSZ` for send_cmd.
    static let bufferSize = 512
    /// `ICOM_CIV_FRAME_MAX`.
    static let icomFrameMax = 512
    /// `ICOM_CIV_MAX_DISCARD_FRAMES`.
    static let icomMaxDiscards = 8
    /// Bound on text reads for one command (see the divergence above).
    static let maxReads = 64

    /// Bytes to write.
    let bytes: [UInt8]
    /// Hamlib's 4-byte `eom_buf`, read as a C string.
    var eom: [UInt8]
    /// `W`'s byte count, if it gave one.
    let requestedBytes: Int?
    /// One more than the number of replies expected after `;` / `xfd`.
    var commandCount = 1
    /// The `W` terminator argument (`\0xNN`), if any.
    let terminator: UInt8?

    /// Prepares a request. Throws `RIG_EINVAL` (-1) where Hamlib does.
    init(command arg1: String, reply arg2: String?, family: RawCommandFamily) throws {
        guard !arg1.isEmpty else { throw RigctldRawCommandError.invalid }
        let arg2 = arg2 ?? ""
        requestedBytes = try Self.requestedByteCount(arg2)
        terminator = Self.hexTerminator(arg2)

        // rigctld's send_cmd_term is '\r'; Kenwood and Yaesu backends send none.
        let term: UInt8 = family == .kenwoodOrYaesu ? 0 : 0x0D
        var eom: [UInt8] = [0x0A, 0x0D, 0, 0]
        var bytes: [UInt8]
        if family == .icom || Self.hasBinaryPrefix(arg1) {
            guard let decoded = Self.decodeBinary(arg1) else { throw RigctldRawCommandError.invalid }
            bytes = decoded
            eom[0] = 0
            if family == .icom, bytes.last != 0xFD { bytes.append(0xFD) }
        } else {
            bytes = Array(arg1.utf8.prefix(Self.bufferSize - 2))
            if term != 0 { bytes.append(term) }
            eom[2] = term
        }
        if arg1.contains(";") || arg2.first == ";" {
            commandCount += arg1.filter { $0 == ";" }.count
            eom[0] = UInt8(ascii: ";")
            eom[1] = 0
        } else if Self.countXFD(arg1) > 0 || Self.countXFD(arg2) > 0 {
            eom[0] = 0xFD
            eom[1] = 0
            commandCount += Self.countXFD(arg1)
        }
        self.bytes = bytes
        self.eom = eom
    }

    // MARK: - Argument scanning

    /// `strtol` on `W`'s second argument: a number must be all digits and
    /// 0..<512; anything that does not start like a number is ignored.
    static func requestedByteCount(_ arg2: String) throws -> Int? {
        let trimmed = arg2.drop(while: { $0 == " " || $0 == "\t" })
        var digits = trimmed
        if let sign = digits.first, sign == "+" || sign == "-" { digits = digits.dropFirst() }
        guard let first = digits.first, first.isASCII, first.isNumber else { return nil }
        guard let value = Int(trimmed), value >= 0, value < bufferSize else {
            throw RigctldRawCommandError.invalid
        }
        return value
    }

    /// `sscanf(arg2, "\\0x%2x")`.
    static func hexTerminator(_ arg2: String) -> UInt8? {
        guard arg2.hasPrefix("\\0x") else { return nil }
        let hex = arg2.dropFirst(3).prefix(2).prefix(while: \.isHexDigit)
        return hex.isEmpty ? nil : UInt8(hex, radix: 16)
    }

    /// `has_binary_command_prefix` (rigctl_parse.c:5910).
    static func hasBinaryPrefix(_ command: String) -> Bool {
        let text = Array(command.utf8.drop(while: { $0 == 0x20 || (0x09...0x0D).contains($0) }))
        if text.count >= 2, text[0] == UInt8(ascii: "x") || text[0] == UInt8(ascii: "X"),
           isHex(text[1]) { return true }
        return text.count >= 3 && text[0] == UInt8(ascii: "\\") && text[1] == UInt8(ascii: "0")
            && (text[2] == UInt8(ascii: "x") || text[2] == UInt8(ascii: "X"))
    }

    /// `decode_binary_command` (rigctl_parse.c:5927-5988): groups of hex
    /// pairs, each led by `x` or `\0x`, separated by spaces or nothing.
    static func decodeBinary(_ command: String) -> [UInt8]? {
        let text = Array(command.utf8)
        var index = 0
        var decoded: [UInt8] = []
        func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }
        while true {
            while index < text.count, isSpace(text[index]) { index += 1 }
            guard index < text.count else { break }
            if text[index] == UInt8(ascii: "\\"), index + 2 < text.count, text[index + 1] == UInt8(ascii: "0"),
               text[index + 2] == UInt8(ascii: "x") || text[index + 2] == UInt8(ascii: "X") {
                index += 3
            } else if text[index] == UInt8(ascii: "x") || text[index] == UInt8(ascii: "X") {
                index += 1
            } else {
                return nil
            }
            var inGroup = 0
            while index < text.count, isHex(text[index]) {
                guard index + 1 < text.count, isHex(text[index + 1]),
                      decoded.count + 1 < bufferSize * 5 else { return nil }
                decoded.append(hexValue(text[index]) << 4 | hexValue(text[index + 1]))
                inGroup += 1
                index += 2
            }
            guard inGroup > 0 else { return nil }
            if index < text.count {
                let next = text[index]
                guard isSpace(next) || next == UInt8(ascii: "\\") || next == UInt8(ascii: "x")
                        || next == UInt8(ascii: "X") else { return nil }
            }
        }
        return decoded.isEmpty ? nil : decoded
    }

    /// `count_xfd`: case-insensitive occurrences of `xfd`.
    static func countXFD(_ text: String) -> Int {
        let lower = Array(text.lowercased().utf8)
        guard lower.count >= 3 else { return 0 }
        return (0...(lower.count - 3)).filter { lower[$0] == 0x78 && lower[$0 + 1] == 0x66 && lower[$0 + 2] == 0x64 }.count
    }

    private static func isHex(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x46).contains(byte) || (0x61...0x66).contains(byte)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8 {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        default: return byte - 0x61 + 10
        }
    }

    // MARK: - Reply text

    /// `\0xNN` per byte and the length (rigctl_parse.c:6343-6356, 6440).
    static func hexReply(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "\\0x%02X", $0) }.joined() + " \(bytes.count)\n"
    }

    /// The `eom_buf` C string: its bytes up to the first NUL.
    var stopset: [UInt8] { Array(eom.prefix(while: { $0 != 0 })) }

    /// The controller address Icom replies are collected for: the byte
    /// after the `0xFE` preamble's destination (rigctl_parse.c:6303-6316).
    var icomController: UInt8 {
        var index = 0
        while index < bytes.count, bytes[index] == 0xFE { index += 1 }
        return index >= 2 && index + 1 < bytes.count ? bytes[index + 1] : 0xE0
    }
}

/// Why a raw command was refused before it reached the radio.
enum RigctldRawCommandError: Error, Equatable {
    /// `RIG_EINVAL`.
    case invalid
}

/// One `read_string` result.
enum RigctldRawRead: Sendable, Equatable {
    case bytes([UInt8])
    case timeout
    case failure(RigctldProtocol.ReturnCode)
}

/// Where a raw reply is read from.
protocol RigctldRawReader: Sendable {
    /// `read_string(rp, buf, max, stopset, ...)`: at most `max - 1` bytes,
    /// ending after any byte in `stopset`; a timeout discards what came.
    func readString(max: Int, stopset: [UInt8]) async -> RigctldRawRead
}

extension RigctldRawCommand {

    /// The text Hamlib prints after `Reply: `, and the return code.
    func collectReply(family: RawCommandFamily, reader: any RigctldRawReader)
        async -> (text: String, code: RigctldProtocol.ReturnCode) {
        if family == .icom { return await collectIcomReplies(reader: reader) }
        var text = ""
        var commandCount = self.commandCount
        var eom = self.eom
        var simulatedLast = 0
        var reads = 0
        var lastCode: RigctldProtocol.ReturnCode = .ok
        while true {
            reads += 1
            var rxBytes = requestedBytes ?? Self.bufferSize
            if let terminator { eom[0] = terminator }
            if rxBytes > 0 && rxBytes != Self.bufferSize {
                rxBytes += 1
                eom[0] = 0
            }
            let count: Int
            var buffer: [UInt8] = []
            if family == .simulated {
                // rigctl_parse.c:6381-6393: a read after an empty one echoes
                // the command; a read after a full one is empty.
                buffer = simulatedLast == 0 ? bytes : []
                count = buffer.count
                simulatedLast = count
            } else {
                let stop = Array(eom.prefix(while: { $0 != 0 }))
                switch await reader.readString(max: rxBytes, stopset: stop) {
                case .bytes(let read): buffer = read; count = read.count
                case .timeout: return (text, .ok)
                case .failure(let code): lastCode = code; return (text, lastCode)
                }
            }
            if buffer.contains(where: { $0 > 0x7F }) {
                return (text + Self.hexReply(buffer), .ok)
            }
            // printf("%s"): the reply up to its first NUL.
            text += String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
            text += commandCount == 1 ? "\n" : "\u{0}"
            let more = count > 0 && rxBytes == Self.bufferSize && eom[0] != UInt8(ascii: ";") && eom[0] != 0xFD
            if more {
                if reads >= Self.maxReads { return (text, .ok) }
                continue
            }
            commandCount -= 1
            if commandCount > 1 { continue }
            return (text, .ok)
        }
    }

    /// icom_collect_replies (rigctl_parse.c:6026-6083) and its output.
    private func collectIcomReplies(reader: any RigctldRawReader)
        async -> (text: String, code: RigctldProtocol.ReturnCode) {
        let expected = bytes.filter { $0 == 0xFD }.count
        let limit = requestedBytes ?? Self.bufferSize
        let controller = icomController
        var kept: [UInt8] = []
        var frames = 0
        var discarded = 0
        while frames < expected && kept.count < limit {
            switch await reader.readString(max: Self.icomFrameMax, stopset: [0xFD]) {
            case .timeout:
                return (kept.isEmpty ? "" : Self.hexReply(kept), .ok)
            case .failure(let code):
                return ("", code)
            case .bytes(let frame):
                if frame.isEmpty { return (kept.isEmpty ? "" : Self.hexReply(kept), .ok) }
                if frame.count >= 4, frame[0] == 0xFE, frame[1] == 0xFE, frame[2] != controller {
                    discarded += 1
                    if discarded > Self.icomMaxDiscards * expected { return ("", .protocolError) }
                    continue
                }
                kept += frame.prefix(limit - kept.count)
                frames += 1
            }
        }
        return (kept.isEmpty ? "" : Self.hexReply(kept), .ok)
    }
}
