import Foundation

// MARK: - FT-991 / FT-991A split mode (rigctld `X`)
//
// The FT-991 cannot select VFO B for receive or address its mode, so Hamlib
// `ba5c3640c` sets the mode on VFO A and copies A to B, restoring A's mode
// and B's frequency in the same write (`ft991_set_split_mode`,
// `ft991.c:655-735`): read `FT;` and `IF;` (`ft991_get_tx_split`, and
// `FT3;` first if TX is on B or the radio is in memory mode), read `MD0;`
// and `FB;`, write the mode on VFO A, then `AB;MD0<old>;FB<old>;`. The
// FT-991 caps have that `set_split_mode` but no targetable mode
// (`ft991.c:262`), so `rig_set_split_mode` wraps it in its assisted path
// (`rig.c:5949-6023`): split off before, split on after. Measured with
// rigctl against simft991 (2026-12-27), `X USB 0` after split on:
//
//   FT2; FT;  FT;  IF;  MD0;  FB;  MD02;  AB;MD0C;FB014074500;  FT3; FT;
//
// Hamlib skips everything when its cache already holds the mode for VFO B
// (`cache.modeMainB`, `ft991.c:672-677`); we keep no mode cache and write.
// Until 2026-12-27 the bridge answered `X` with `RPRT -11` and the public
// ``YaesuCATProtocol/setSplitMode(_:)`` threw on these radios.

extension YaesuCATProtocol {

    /// Whether split mode uses ``setFT991SplitModeInTransaction(_:)``.
    nonisolated var usesFT991SplitMode: Bool { [.ft991, .ft991a].contains(receiverSettingsModel) }

    /// `ft991_set_split_mode`: the mode on VFO A, copied to B, with A's mode
    /// and B's frequency restored. Split state is left as it was.
    func setFT991SplitModeInTransaction(_ mode: Mode) async throws {
        try await sendCommand("FT")
        let transmit = try await receiveResponse()
        guard transmit.count == 3, transmit.hasPrefix("FT") else { throw RigError.invalidResponse }
        try await sendCommand("IF")
        let status = try await receiveResponse()
        let offset: Int
        switch status.count {
        case 26: offset = 21
        case 27, 40: offset = 22
        default: throw RigError.invalidResponse
        }
        let memory = Array(status)[offset] != "0"
        if transmit == "FT1" || memory {
            try await selectTXVFOInTransaction(.b)
        }
        try await sendCommand("MD0")
        let receiveMode = try await receiveResponse()
        guard receiveMode.hasPrefix("MD0"), receiveMode.count == 4 else { throw RigError.invalidResponse }
        try await sendCommand("FB")
        let transmitFrequency = try await receiveResponse()
        guard transmitFrequency.hasPrefix("FB"), transmitFrequency.dropFirst(2).allSatisfy(\.isNumber) else {
            throw RigError.invalidResponse
        }
        try await setModeInTransaction(mode, vfo: .a)
        try await sendCommand("AB;\(receiveMode);\(transmitFrequency)")
    }

    /// rigctld `X`: Hamlib's assisted path around
    /// ``setFT991SplitModeInTransaction(_:)``: split off, the mode, split on.
    func setFT991SplitModeAssisted(_ mode: Mode) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(false)
            var failure: Error?
            do {
                try await setFT991SplitModeInTransaction(mode)
            } catch {
                failure = error
            }
            try await setSplitInTransaction(true)
            if let failure { throw failure }
        }
    }
}
