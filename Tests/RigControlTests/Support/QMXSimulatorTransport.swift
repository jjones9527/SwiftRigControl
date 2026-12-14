import Foundation
@testable import RigControl

/// Stateful QRP Labs QMX CAT simulator, mirroring the `peer` in Hamlib's
/// `tests/testqmx.c` (upstream master c615128f2). It models the QMX's single
/// shared operating mode and its whole-VFO selector: `FR0` simplex A, `FR1`
/// simplex B, `FR2` split A-receive / B-transmit, read back through `SP`,
/// `FR` and `FT`.
actor QMXSimulatorTransport: SerialTransport {
    var isOpen = false
    /// Every command written, terminator included.
    var writes: [String] = []
    /// Commands the simulator does not implement (testqmx fails on these).
    var unexpected: [String] = []

    /// 0 = simplex A, 1 = simplex B, 2 = split A/B (testqmx `selection`).
    var selection = 0
    /// Current `MD` digit.
    var mode: Character = "2"
    /// Firmware without AM: `MD5;` answers `?;` (testqmx `no_am`).
    var noAM = false
    /// A mode digit the radio accepts silently but does not apply.
    var silentlyIgnoredMode: Character?
    /// `SP;` reports split, then the panel switches to simplex A.
    var raceToSimplexA = false
    /// Persistent impossible `SP1` + `FT0` (testqmx `force_bad_split`).
    var forceBadSplit = false
    var swr = 0
    var power = 0

    private var replies: [String] = []

    func configure(_ change: @Sendable (isolated QMXSimulatorTransport) -> Void) {
        change(self)
    }

    func resetWrites() { writes.removeAll() }

    func open() { isOpen = true }
    func close() { isOpen = false }
    func flush() { replies.removeAll() }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}

    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        let command = String(decoding: data, as: UTF8.self)
        writes.append(command)
        if let reply = respond(to: String(command.dropLast())) {
            replies.append(reply)
        }
    }

    func read(timeout: TimeInterval) throws -> Data {
        try readUntil(terminator: 0x3B, timeout: timeout)
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) throws -> Data {
        guard !replies.isEmpty else { throw RigError.timeout }
        return Data(replies.removeFirst().utf8)
    }

    private func respond(to command: String) -> String? {
        switch command {
        case "ID": return "ID020;"
        case "AI0": return nil
        case "MMDisplay/controls|Pwr/SWR display|Power fullscale": return "MM6W;"
        case "MD": return "MD\(mode);"
        case "SW": return swr > 0 ? "SW\(swr);" : "SW;"
        case "PC": return power > 0 ? "PC\(power);" : "PC;"
        case "FA": return "FA00014074000;"
        case "FB": return "FB00014076000;"
        case "FR": return "FR\(selection == 1 ? 1 : 0);"
        case "FT": return "FT\(forceBadSplit ? 0 : (selection != 0 ? 1 : 0));"
        case "SP":
            let reply = "SP\(forceBadSplit ? 1 : (selection == 2 ? 1 : 0));"
            if raceToSimplexA {
                selection = 0
                raceToSimplexA = false
            }
            return reply
        case "FR0", "FR1", "FR2":
            selection = Int(String(command.last!))!
            return nil
        default:
            if command.count == 3, command.hasPrefix("MD"), let digit = command.last,
               "1235679".contains(digit) {
                if noAM && digit == "5" { return "?;" }
                if silentlyIgnoredMode == digit { return nil }
                mode = digit
                return nil
            }
            unexpected.append(command)
            return "?;"
        }
    }
}
