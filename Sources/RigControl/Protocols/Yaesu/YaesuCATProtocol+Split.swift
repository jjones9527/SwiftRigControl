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
            try await selectTXVFOInTransaction(enabled ? .b : .a)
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
            return try parseSplitStatus(response)
        }
        guard quirks.supportsFTVFOSelection else {
            throw RigError.unsupportedOperation("Split is not available over CAT on this Yaesu radio")
        }
        // Compare TX with the actual selected receiver when VS is available.
        // An FT1 response alone does not mean split if receive is also B.
        return try await getSplitRoutingInTransaction().enabled
    }

    /// Reads split state and the transmit VFO using the model's Hamlib
    /// status path. ST is authoritative for split state; TX selection comes
    /// from FT except for verified fixed split-on routes and the FT-891.
    /// Main/Sub radios preserve those VFO identities. Memory routing is not
    /// resolved by this API.
    public func getSplitRouting() async throws -> (enabled: Bool, txVFO: VFO) {
        try await withCATTransaction {
            try await getSplitRoutingInTransaction()
        }
    }

    func getSplitRoutingInTransaction() async throws -> (enabled: Bool, txVFO: VFO) {
        if quirks.supportsSTSplit {
            try await sendCommand("ST")
            let response = try await receiveResponse()
            let enabled = try parseSplitStatus(response)
            // Hamlib 49d0aeb newcat.c:8496-8574 and ft891.c:443-480.
            if receiverSettingsModel == .ft891 ||
                (quirks.supportsOffsetSplitStatus && !quirks.supportsFTVFOSelection) {
                return (enabled, enabled ? .b : .a)
            }
            if enabled {
                switch receiverSettingsModel {
                case .ftdx101d, .ftdx101mp, .ftx1: return (true, .sub)
                case .ftdx10: return (true, .b)
                default: break
                }
            }
            return (enabled, try await transmitVFO(strictStatus: true))
        }

        let receive = quirks.supportsReceiveVFOSelection
            ? try await receiveVFO()
            : .a
        let txVFO = try await transmitVFO(strictStatus: false)
        return (txVFO != receive, txVFO)
    }

    // VFO naming (A/B vs Main/Sub) comes from receiverSettingsModel while the
    // status path comes from quirks. They must agree per factory: the non-ST
    // path compares this result with receiveVFO()'s A/B, so a Main/Sub model
    // without ST split would misreport split. Every Main/Sub preset has ST.
    private func transmitVFO(strictStatus: Bool) async throws -> VFO {
        guard quirks.supportsFTVFOSelection else {
            throw RigError.unsupportedOperation("Split is not available over CAT on this Yaesu radio")
        }
        try await sendCommand("FT")
        let response = try await receiveResponse()
        guard response.count == 3, response.hasPrefix("FT"), let code = response.dropFirst(2).first else {
            throw RigError.invalidResponse
        }
        let secondary: Bool
        switch code {
        case "0": secondary = false
        case "1": secondary = true
        case "2" where !strictStatus: secondary = false
        case "3" where !strictStatus: secondary = true
        default: throw RigError.invalidResponse
        }
        switch receiverSettingsModel {
        case .ftdx101d, .ftdx101mp, .ftx1:
            return secondary ? .sub : .main
        default: return secondary ? .b : .a
        }
    }

    private func parseSplitStatus(_ response: String) throws -> Bool {
        // Hamlib newcat_get_split rejects unknown values; FT-891's own
        // backend additionally documents 2 = split +5 kHz (ft891.c:466).
        guard response.count == 3, response.hasPrefix("ST") else {
            throw RigError.invalidResponse
        }
        switch response.last {
        case "0": return false
        case "1": return true
        case "2" where quirks.supportsOffsetSplitStatus: return true
        default: throw RigError.invalidResponse
        }
    }

    /// Sets the split transmit mode while addressing VFO B safely.
    ///
    /// Non-targetable Yaesu radios apply `MD` to the selected receive VFO.
    /// Hamlib temporarily selects VFO B with `VS`, changes its mode, and
    /// restores the previous receive VFO. The FT-891 and FT-991 / FT-991A,
    /// which cannot address VFO B's mode, set the mode on VFO A and copy A to
    /// B as Hamlib does, restoring B's frequency (and on the FT-991, A's
    /// mode). Other models without that selector are rejected rather than
    /// silently changing the wrong VFO.
    ///
    /// ```swift
    /// try await yaesu.setSplitMode(.usb)
    /// ```
    ///
    /// - Parameter mode: The transmit (VFO B) mode.
    /// - Throws: `RigError.unsupportedOperation` where VFO B's mode cannot
    ///   be set safely, or a transport / response error.
    public func setSplitMode(_ mode: Mode) async throws {
        try await withCATTransaction {
            try await setSplitModeInTransaction(mode)
        }
    }

    func setSplitModeInTransaction(_ mode: Mode) async throws {
        if receiverSettingsModel == .ft891 {
            try await setFT891SplitModeInTransaction(mode)
            return
        }
        if usesFT991SplitMode {
            // YaesuCATProtocol+FT991SplitMode.
            try await setFT991SplitModeInTransaction(mode)
            return
        }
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

    /// FT-891 split mode, Hamlib `ft891_set_split_mode` (ft891.c): the radio
    /// cannot set VFO B's mode, so remember B's frequency, set the mode on A,
    /// copy A to B (`AB;`, unverified as in Hamlib) and restore B's
    /// frequency. VFO A's (receive) mode changes too, as in Hamlib.
    private func setFT891SplitModeInTransaction(_ mode: Mode) async throws {
        let bFrequency = try await getFrequencyInTransaction(vfo: .b)
        try await setModeInTransaction(mode, vfo: .a)
        try await sendCommand("AB")
        try await setFrequencyInTransaction(bFrequency, vfo: .b)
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

    func receiveVFO() async throws -> VFO {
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
