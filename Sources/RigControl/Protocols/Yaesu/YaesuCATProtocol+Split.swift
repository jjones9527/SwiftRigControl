import Foundation

extension YaesuCATProtocol {
    // MARK: - Split Operation

    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(enabled)
        }
    }

    func setSplitInTransaction(_ enabled: Bool) async throws {
        // Hamlib `newcat_set_split_vfo` (newcat.c:2770-2905): `ST1;` /
        // `ST0;` where the radio has ST (and on the FT-891, ft891.c:377),
        // otherwise split is the TX VFO: `FT` to VFO B for on, VFO A for
        // off (`newcat_set_tx_vfo`, newcat.c:8248-8320; the FT-991 and
        // FTDX-10 force exactly that pair). `ST` is not `FT`: on the
        // FT-950 / FT-2000 / FT-991(A) / FTDX-3000/5000/1200 `FT0;` /
        // `FT1;` toggle the TX function, so the FT path uses
        // ``selectVFO(_:)``'s per-family digits. Through v1.3.1 these
        // radios threw here.
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }

        if quirks.supportsSTSplit {
            try await sendSetCommand(enabled ? "ST1" : "ST0")
        } else if quirks.supportsFTVFOSelection {
            try await selectVFOInTransaction(enabled ? .b : .a)
        } else {
            throw RigError.unsupportedOperation("Split is not available over CAT on this Yaesu radio")
        }
    }

    public func getSplit() async throws -> Bool {
        try await withCATTransaction {
            try await getSplitInTransaction()
        }
    }

    func getSplitInTransaction() async throws -> Bool {
        if quirks.supportsSTSplit {
            try await sendCommand("ST")
            let response = try await receiveResponse()
            // STx; 0 is off; 1 is on, and 2 on the FT-891 is split +5 kHz
            // (ft891.c:466).
            guard response.hasPrefix("ST"), let code = response.dropFirst(2).first else {
                throw RigError.invalidResponse
            }
            return code != "0"
        }
        guard quirks.supportsFTVFOSelection else {
            throw RigError.unsupportedOperation("Split is not available over CAT on this Yaesu radio")
        }
        // Without ST, Hamlib reports split when the TX VFO (`FT;`) is not
        // the receive VFO (newcat.c:2908-2950). We receive on VFO A, as
        // setSplit leaves it, so split is TX on VFO B. Hamlib reads `0` /
        // `1` (newcat.c:8345-8370); `2` / `3` are accepted as well.
        try await sendCommand("FT")
        let response = try await receiveResponse()
        guard response.hasPrefix("FT"), let code = response.dropFirst(2).first else {
            throw RigError.invalidResponse
        }
        switch code {
        case "0", "2": return false
        case "1", "3": return true
        default: throw RigError.invalidResponse
        }
    }

    /// Reads split state and the transmit VFO using the model's Hamlib
    /// status path. `ST` radios use VFO B for split transmit; other models
    /// report the TX VFO through `FT`. When `VS` is available, the selected
    /// receive VFO is included in the split-off result.
    public func getSplitRouting() async throws -> (enabled: Bool, txVFO: VFO) {
        try await withCATTransaction {
            try await getSplitRoutingInTransaction()
        }
    }

    func getSplitRoutingInTransaction() async throws -> (enabled: Bool, txVFO: VFO) {
        let receive = quirks.supportsReceiveVFOSelection
            ? try await receiveVFO()
            : .a

        if quirks.supportsSTSplit {
            try await sendCommand("ST")
            let response = try await receiveResponse()
            guard response.hasPrefix("ST"), let code = response.dropFirst(2).first else {
                throw RigError.invalidResponse
            }
            switch code {
            case "0": return (false, receive)
            case "1", "2": return (true, .b)
            default: throw RigError.invalidResponse
            }
        }

        guard quirks.supportsFTVFOSelection else {
            throw RigError.unsupportedOperation("Split is not available over CAT on this Yaesu radio")
        }
        try await sendCommand("FT")
        let response = try await receiveResponse()
        guard response.hasPrefix("FT"), let code = response.dropFirst(2).first else {
            throw RigError.invalidResponse
        }
        let txVFO: VFO
        switch code {
        case "0", "2": txVFO = .a
        case "1", "3": txVFO = .b
        default: throw RigError.invalidResponse
        }
        return (txVFO != receive, txVFO)
    }

    /// Sets the split transmit mode while addressing VFO B safely.
    ///
    /// Non-targetable Yaesu radios apply `MD` to the selected receive VFO.
    /// Hamlib temporarily selects VFO B with `VS`, changes its mode, and
    /// restores the previous receive VFO. Models without that selector are
    /// rejected rather than silently changing the wrong VFO.
    public func setSplitMode(_ mode: Mode) async throws {
        try await withCATTransaction {
            try await setSplitModeInTransaction(mode)
        }
    }

    func setSplitModeInTransaction(_ mode: Mode) async throws {
        if quirks.hasTargetableMode {
            try await setModeInTransaction(mode, vfo: .b)
            return
        }
        let original = try await receiveVFO()
        guard original != .b else {
            try await setModeInTransaction(mode, vfo: .b)
            return
        }
        guard quirks.supportsReceiveVFOSelection else {
            throw RigError.unsupportedOperation(
                "Split mode is not safely targetable on this Yaesu radio"
            )
        }
        try await selectReceiveVFO(.b)
        do {
            try await setModeInTransaction(mode, vfo: .a)
        } catch {
            try? await selectReceiveVFO(original)
            throw error
        }
        try await selectReceiveVFO(original)
    }

    /// Reads the split transmit mode while preserving the selected receive VFO.
    public func getSplitMode() async throws -> Mode {
        try await withCATTransaction {
            try await getSplitModeInTransaction()
        }
    }

    func getSplitModeInTransaction() async throws -> Mode {
        if quirks.hasTargetableMode {
            return try await getModeInTransaction(vfo: .b)
        }
        let original = try await receiveVFO()
        guard original != .b else {
            return try await getModeInTransaction(vfo: .b)
        }
        guard quirks.supportsReceiveVFOSelection else {
            throw RigError.unsupportedOperation(
                "Split mode is not safely targetable on this Yaesu radio"
            )
        }
        try await selectReceiveVFO(.b)
        do {
            let mode = try await getModeInTransaction(vfo: .a)
            try await selectReceiveVFO(original)
            return mode
        } catch {
            try? await selectReceiveVFO(original)
            throw error
        }
    }

    private func receiveVFO() async throws -> VFO {
        guard quirks.supportsReceiveVFOSelection else {
            throw RigError.unsupportedOperation(
                "Receive VFO selection is not supported by this Yaesu radio"
            )
        }
        try await sendCommand("VS")
        let response = try await receiveResponse()
        guard response.count == 3, response.hasPrefix("VS") else {
            throw RigError.invalidResponse
        }
        switch response.dropFirst(2).first {
        case "0": return .a
        case "1": return .b
        default: throw RigError.invalidResponse
        }
    }

    private func selectReceiveVFO(_ vfo: VFO) async throws {
        guard quirks.supportsReceiveVFOSelection else {
            throw RigError.unsupportedOperation(
                "Receive VFO selection is not supported by this Yaesu radio"
            )
        }
        let digit = (vfo == .b || vfo == .sub) ? "1" : "0"
        try await sendSetCommand("VS\(digit)")
    }

}
