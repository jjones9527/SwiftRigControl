import Foundation

// MARK: - K3 / K3S verified writes
//
// Hamlib `e49e472` ("verify K3 split after preparing VFO B") and `aa6c530`
// ("retain the K3 band-recall delay on verified writes"), k3.c:
//
// - `k3_set_freq`: skip the write when already tuned; otherwise send once,
//   wait 200 ms after a jump of more than 1 MHz for band-memory recall, and
//   read back. The K3 can drop the units digit when FINE is off, so that
//   reading also confirms the write.
// - `k3_set_split_vfo`: read `FT`; enable with `FT1`, disable with `FR0`
//   (FR cancels split), then confirm `FT`. Incompatible VFO modes or a band
//   recall can leave split off, which is reported as a refusal.
// - `k3_set_data_mode`: select DATA before `DT`, because changing `DT` can
//   recall the saved orientation; then confirm `DT` and the requested
//   DATA/DATA-REV code. The K3 has no `DT$`; `DT` serves both VFOs.
// - `k3_set_split_mode`: VFO B mode writes are confirmed with `MD$`.

extension ElecraftProtocol {

    /// K3 / K3S use upstream's verified frequency, split and data-mode paths.
    var usesK3VerifiedWrites: Bool { model == .k3 || model == .k3S }

    /// Band-recall settle time after a large K3 frequency change (200 ms).
    static let k3BandRecallDelay: UInt64 = 200_000_000

    /// Reads `FT` strictly: `FT0` or `FT1`.
    func k3ReadSplit() async throws -> Bool {
        try await sendCommand("FT")
        switch try await receiveResponse() {
        case "FT0": return false
        case "FT1": return true
        default: throw RigError.invalidResponse
        }
    }

    /// Changes K3 split with `FT1` / `FR0` and confirms `FT`.
    func setK3SplitInTransaction(_ enabled: Bool) async throws {
        if try await k3ReadSplit() == enabled { return }
        try await sendSetCommand(enabled ? "FT1" : "FR0")
        guard try await k3ReadSplit() == enabled else {
            throw RigError.commandFailed("K3 did not \(enabled ? "enter" : "leave") split")
        }
    }

    /// Writes a K3 VFO frequency once and confirms it by readback.
    func setK3FrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        let current = try await getFrequencyInTransaction(vfo: vfo)
        if current == hz { return }
        let query = (vfo == .b || vfo == .sub) ? "FB" : "FA"
        try await sendSetCommand(String(format: "\(query)%011llu", hz))
        if (current > hz ? current - hz : hz - current) > 1_000_000 {
            try await CATTransactionGate.pause(nanoseconds: Self.k3BandRecallDelay)
        }
        let applied = try await getFrequencyInTransaction(vfo: vfo)
        guard applied == hz || applied == hz / 10 * 10 else {
            throw RigError.commandFailed("K3 retained \(query) \(applied); requested \(hz)")
        }
    }

    /// Selects a K3 DATA mode with the upstream ordering and confirmation.
    /// - Parameters:
    ///   - code: `6` (DATA) or `9` (DATA-REV).
    ///   - dataSubMode: `DT` value, 0 (DATA A) through 3 (PSK D).
    func setK3DataModeInTransaction(vfo: VFO, code: Int, dataSubMode: Int) async throws {
        let query = (vfo == .b || vfo == .sub) ? "MD$" : "MD"
        let current = try await readSingleDigit(query: query)
        if current != 6 && current != 9 {
            try await sendSetCommand("\(query)6")
        }
        let subMode = try await readSingleDigit(query: "DT")
        guard (0...3).contains(subMode) else { throw RigError.invalidResponse }
        if subMode != dataSubMode {
            try await sendSetCommand("DT\(dataSubMode)")
            let applied = try await readSingleDigit(query: "DT")
            guard (0...3).contains(applied) else { throw RigError.invalidResponse }
            guard applied == dataSubMode else {
                throw RigError.commandFailed("K3 kept DT\(applied); requested DT\(dataSubMode)")
            }
        }
        if try await readSingleDigit(query: query) == code { return }
        try await sendSetCommand("\(query)\(code)")
        guard try await readSingleDigit(query: query) == code else {
            throw RigError.commandFailed("K3 kept a different \(query) mode")
        }
    }

    /// Writes a K3 VFO B mode and confirms it with `MD$` (`k3_set_split_mode`).
    func setK3VFOBModeInTransaction(code: Int) async throws {
        try await sendSetCommand("MD$\(code)")
        guard try await readSingleDigit(query: "MD$") == code else {
            throw RigError.commandFailed("K3 rejected VFO B mode MD$\(code)")
        }
    }
}

extension ElecraftProtocol {
    /// K3 / K3S mode write: packet modes and VFO B data modes use the
    /// verified DATA-first sequence; other VFO B modes are confirmed with
    /// `MD$` (upstream `k3_set_mode` / `k3_set_split_mode`).
    func setK3ModeInTransaction(_ mode: Mode, vfo: VFO, code: Int, dataSubMode: Int?) async throws {
        let isB = vfo == .b || vfo == .sub
        let isPacket = mode == .dataUSB || mode == .dataLSB
        if let dataSubMode, isPacket || isB {
            try await setK3DataModeInTransaction(vfo: vfo, code: code, dataSubMode: dataSubMode)
            return
        }
        if isB {
            try await setK3VFOBModeInTransaction(code: code)
            return
        }
        try await sendSetCommand("MD\(code)")
        if let dataSubMode {
            // RTTY / RTTY-R on VFO A keep the existing MD-then-DT order.
            try await sendSetCommand("DT\(dataSubMode)")
        }
    }
}
