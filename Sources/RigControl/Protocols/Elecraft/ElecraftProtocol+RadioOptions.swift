import Foundation

// What an Elecraft radio reports about itself, read once per connection:
// the auto-info mode to restore on close, the MCU firmware revision (`RVM`),
// and whether `OM` lists the K3S RF board. Hamlib reads all three in
// `elecraft_open` (`rigs/kenwood/elecraft.c` at 814b01163); here the last
// two are read the first time a command needs them.

extension ElecraftProtocol {

    /// Reads the CAT auto-info mode digit with `AI;`.
    ///
    /// `kenwood_safe_transaction(rig, "AI", ai, sizeof(ai), 3)` and a digit
    /// in `ai[2]` (`elecraft.c:384-390`). Any failure means "don't restore".
    ///
    /// - Returns: The digit, or nil when the reply was missing or malformed.
    func readAutoInfoMode() async -> Character? {
        guard (try? await sendCommand("AI")) != nil,
              let reply = try? await receiveResponse(),
              reply.utf8.count == 3, reply.hasPrefix("AI"),
              let digit = reply.last, digit.isASCII, digit.isNumber else { return nil }
        return digit
    }

    /// The MCU firmware revision as major × 100 + minor (5.67 is 567).
    ///
    /// `elecraft_open` parses `RVM` into `fw_rev_uint` (`elecraft.c:311-330`).
    /// A `?` reply, which a radio gives for a command it doesn't know, is
    /// nil. Cached until the next connect.
    ///
    /// - Throws: `RigError.invalidResponse` for a reply other than `RVMnn.nn`.
    func mcuRevision() async throws -> Int? {
        if let cachedMCURevision { return cachedMCURevision }
        try await sendCommand("RVM")
        let reply = try await receiveResponse()
        if reply == "?" {
            cachedMCURevision = .some(nil)
            return nil
        }
        let version = Array(reply.dropFirst(3).utf8)
        guard reply.hasPrefix("RVM"), version.count == 5, version[2] == UInt8(ascii: "."),
              [version[0], version[1], version[3], version[4]].allSatisfy({ (48...57).contains($0) }) else {
            throw RigError.invalidResponse
        }
        let major = Int(version[0] - 48) * 10 + Int(version[1] - 48)
        let minor = Int(version[3] - 48) * 10 + Int(version[4] - 48)
        let revision = major * 100 + minor
        cachedMCURevision = .some(revision)
        return revision
    }

    /// Whether the MCU revision is at least `minimum` and is a real
    /// revision: Hamlib treats `99.99` as a placeholder, not a release
    /// (`elecraft.c:592-596`, `611-615`).
    func mcuRevisionIsAtLeast(_ minimum: Int) async throws -> Bool {
        guard let revision = try await mcuRevision() else { return false }
        return revision >= minimum && revision != 9999
    }

    /// Whether this is a K3S, from the `R` (K3S RF board) in the `OM` reply.
    ///
    /// Hamlib decides it from `OM`, not from the model chosen, so a K3S
    /// opened as a K3 still counts (`elecraft.c:209-237`, any of the K3,
    /// K3S, KX2 and KX3 models; the K4 never).
    ///
    /// - Throws: `RigError.invalidResponse` if `OM` isn't 15 printable characters.
    func isK3SRFBoard() async throws -> Bool {
        guard !isK2, !isK4 else { return false }
        return try await optionModules().contains("R")
    }

    /// The `OM` option letters after the prefix, cached until the next
    /// connect. `kenwood_safe_transaction(rig, "OM", buf, ..., 15)`
    /// (`elecraft.c:213`).
    ///
    /// - Throws: `RigError.invalidResponse` if `OM` isn't 15 printable characters.
    func optionModules() async throws -> String {
        if let cachedOptionModules { return cachedOptionModules }
        try await sendCommand("OM")
        let options = try await receiveResponse()
        guard options.hasPrefix("OM"), options.utf8.count == 15,
              options.utf8.allSatisfy({ $0 >= 32 && $0 <= 126 }) else {
            throw RigError.invalidResponse
        }
        let letters = String(options.dropFirst(2))
        cachedOptionModules = letters
        return letters
    }

    /// Whether this radio uses `k3_set_level` / `k3_get_level` for RFPOWER
    /// and runs in K22 extended mode: the K3, K3S, KX2 and KX3. The K2 uses
    /// `kenwood_set_level` and the K4 `k4_set_level`.
    var usesK3PowerForm: Bool { !isK2 && !isK4 }

    /// Saves the `K2` extension level and selects K22, as `elecraft_open`
    /// does (`elecraft.c:170-190` at 814b01163), so `PC` carries the range
    /// digit (`PCnnnr`). Hamlib does this for every Elecraft but the XG3;
    /// here only for ``usesK3PowerForm`` radios, the ones whose RFPOWER
    /// needs it. A missing or unknown `K2` reply means "don't restore"
    /// (Hamlib fails the open if the read errors), and a `K22` failure is
    /// ignored, as Hamlib ignores it.
    func selectExtendedMode() async throws {
        guard usesK3PowerForm else { return }
        if (try? await sendCommand("K2")) != nil,
           let reply = try? await receiveResponse(),
           reply.utf8.count == 3, reply.hasPrefix("K2"),
           let digit = reply.last, ("0"..."3").contains(digit) {
            savedExtensionLevel = digit
        }
        try? await sendSetCommand("K22")
    }

    /// Puts back the `K2` level read at connect (`elecraft_close`,
    /// `elecraft.c:411-415`). Errors are ignored, as Hamlib ignores them.
    func restoreExtensionLevel() async {
        guard let level = savedExtensionLevel, await transport.isOpen else { return }
        try? await sendCommand("K2\(level)")
    }
}
