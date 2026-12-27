import Foundation

// MARK: - Antenna selection (Phase 4.4)
//
// Elecraft CAT wire format (cross-checked against Hamlib's
// `kenwood_set_ant` / `kenwood_get_ant` — Elecraft K-series use
// the Kenwood-derived `AN` command):
//
//   K2  with KAT-2 / K2/100 with external tuner:  `AN<n>;` /
//   `AN;` for query. `<n>` is the ASCII digit '1' or '2'.
//   K3/K3S: `AN<n>;` for ANT 1 or 2.
//   KX2/KX3: `AN<n>;` for ANT 1 or 2, as Hamlib registers it (k3.c:873-874, 1031-1032).
//   K4: `AN<n>;` for ANT 1 through 4, as Hamlib `K4_ANTS` (`k3.c:63` at
//   `ba5c3640c`); ports beyond ANT 1 need the KAT4.
//
// The KAT-2 internal tuner (K2) and the KAT100 external tuner
// (K2/100) are required for antenna selection on the K2.
// Without them, the radio either ignores the AN command or
// returns an error. Our capability flag (`antennaCount: 2` on
// the K2 definition) advertises potential support; callers
// without the tuner installed will see `commandFailed` at
// runtime. This matches Hamlib's `K2_ANTS = RIG_ANT_1|RIG_ANT_2`
// posture.

extension ElecraftProtocol {

    public func selectAntenna(_ index: Int) async throws {
        try await withCATTransaction {
            try await selectAntennaInTransaction(index)
        }
    }

    func selectAntennaInTransaction(_ index: Int) async throws {
        guard capabilities.antennaCount >= 1 else {
            throw RigError.unsupportedOperation("Antenna selection not supported by this radio")
        }
        guard (1...capabilities.antennaCount).contains(index) else {
            throw RigError.invalidParameter(
                "Antenna index \(index) out of range (1...\(capabilities.antennaCount))"
            )
        }
        // K2, K3/K3S and K4 all use the short AN form.
        let command = "AN\(index)"
        try await sendSetCommand(command)
    }

    public func getAntenna() async throws -> Int {
        try await withCATTransaction {
            try await getAntennaInTransaction()
        }
    }

    func getAntennaInTransaction() async throws -> Int {
        guard capabilities.antennaCount >= 1 else {
            throw RigError.unsupportedOperation("Antenna selection not supported by this radio")
        }
        try await sendCommand("AN")
        let response = try await receiveResponse()
        // Response: `AN<n>;`. Strip the prefix; parse one ASCII digit.
        guard response.hasPrefix("AN"), response.count == 3,
              let antChar = response.dropFirst(2).first, antChar.isASCII,
              let antDigit = antChar.wholeNumberValue,
              (1...capabilities.antennaCount).contains(antDigit) else {
            throw RigError.invalidResponse
        }
        return antDigit
    }
}
