import Foundation

// MARK: - Passband read (the width rigctld `m` prints)
//
// Hamlib's Elecraft `get_mode` returns the radio's filter width, not a
// nominal one (Hamlib master ba5c3640c):
//
// - K2: `k2_get_mode` (`rigs/kenwood/k2.c:429-482`) sends `MD;`, then
//   `K22;`, `FW;`, `K20;` and returns the first four digits of the extended
//   `FWxxxxnm` reply. In basic mode (`K20`) the K2 only reports `0000` or
//   `2500` for SSB (KIO2 Programmer's Reference rev E, "FW"), so the extended
//   read is the only one that gives the width.
// - K3 / K3S / K4 / KX2 / KX3: `k3_get_mode` (`rigs/kenwood/k3.c:1051-1173`)
//   sends `BW;` (`BW$;` for VFO B on the K3, K3S and K4, `k3.c:1066-1076`) after the mode read
//   and returns the value times 10 Hz (`k3.c:1161-1170`).
//
// Before this, the rigctld bridge printed a nominal width (2400 for SSB)
// for every Elecraft; the real K2 in FL2 printed `USB` / `2400` where
// Hamlib 4.7.2 printed `USB` / `1600` (bench recheck 2026-12-27).
//
// The K2 read leaves the radio at `K20`, as Hamlib's does: our K2 connect
// saves the extension level and selects `K20` (ElecraftProtocol+Handshake,
// as `k2_open` ends at `K20`, `k2.c:681-712`), and every K2 parser here
// expects basic-mode replies, so `K20` is the level the session assumes.
// Disconnect restores the saved level, untouched by this read. Two deliberate differences
// from Hamlib's bytes: `K22;` / `K20;` are the K2's plain writes with the
// 100 ms gap (Hamlib follows `K20;` with an `ID;` check, `kenwood.c:451-474`;
// moving K2 sets to that check waits for ROADMAP 5.8.1), and `K20;` is still
// sent when the `FW` read fails, so a bad reply can't leave the radio in K22
// (Hamlib returns before `K20;`, `k2.c:458-463`).

extension ElecraftProtocol {

    /// Reads the receive passband in hertz, as Hamlib's `get_mode` does.
    ///
    /// - Parameter vfo: The VFO. Only the K3, K3S and K4 read VFO B
    ///   separately (`BW$`); the K2, KX2 and KX3 report the one filter.
    /// - Returns: The filter width in hertz.
    /// - Throws: `RigError.invalidResponse` for a malformed reply, or the
    ///   transport's error.
    func readPassband(vfo: VFO) async throws -> Int {
        try await withCATTransaction {
            try await readPassbandInTransaction(vfo: vfo)
        }
    }

    func readPassbandInTransaction(vfo: VFO) async throws -> Int {
        if isK2 {
            return try await readK2FilterWidth()
        }
        let isB = (vfo == .b || vfo == .sub) && family == .k3
        let query = isB ? "BW$" : "BW"
        try await sendCommand(query)
        let reply = try await receiveResponse()
        guard reply.utf8.count == query.utf8.count + 4,
              let units = Self.fourDigits(after: query, in: reply) else {
            throw RigError.invalidResponse
        }
        return units * 10
    }

    /// `K22;`, `FW;`, `K20;`: the K2's extended filter read
    /// (`k2_get_mode`, `k2.c:451-470`).
    ///
    /// - Returns: The `xxxx` bandwidth of the `FWxxxxnm` reply, in hertz.
    /// - Throws: `RigError.invalidResponse` unless the reply is the
    ///   eight-character extended form Hamlib requires (`k2.c:458`).
    func readK2FilterWidth() async throws -> Int {
        try await readK2Filter().width
    }

    /// `K22;`, `FW;`, `K20;`, returning both fields of the extended
    /// `FWxxxxnm` reply (KIO2 Programmer's Reference rev E, "FW"): the width
    /// in hertz and the ASCII filter-number byte `n` (FL1-FL4 are `1`-`4`).
    /// The number isn't checked here; `m` uses only the width, as
    /// `k2_get_mode` does.
    ///
    /// - Returns: The width and the filter-number byte.
    /// - Throws: As ``readK2FilterWidth()``.
    func readK2Filter() async throws -> (width: Int, slot: UInt8) {
        try await sendSetCommand("K22")
        let result: (width: Int, slot: UInt8)
        do {
            try await sendCommand("FW")
            let reply = try await receiveResponse()
            let bytes = Array(reply.utf8)
            guard bytes.count == 8, let value = Self.fourDigits(after: "FW", in: reply) else {
                throw RigError.invalidResponse
            }
            result = (value, bytes[6])
        } catch {
            try? await sendSetCommand("K20")
            throw error
        }
        try await sendSetCommand("K20")
        return result
    }

    /// The four ASCII digits right after `prefix` in `reply`, or `nil`.
    static func fourDigits(after prefix: String, in reply: String) -> Int? {
        guard reply.hasPrefix(prefix) else { return nil }
        let digits = reply.utf8.dropFirst(prefix.utf8.count).prefix(4)
        guard digits.count == 4, digits.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(String(decoding: digits, as: UTF8.self))
    }
}
