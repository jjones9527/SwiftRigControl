import Foundation

// QMX VFO and split routing.
//
// QMX CAT 1.04_004 `FR` / `FT` setters select whole configurations, not
// independent Kenwood receive / transmit VFOs: `FR0` simplex A, `FR1`
// simplex B, `FR2` split A-receive / B-transmit. Reverse split does not
// exist. Hamlib cd545fb9f and fa018a65c replaced the inherited Kenwood
// FR/FT and IF paths with this model (`qmx.c:332-451`, upstream master
// c615128f2). Before that our adapter sent Kenwood `FT1` / `FT0` and read
// split from `IF`.

extension QRPLabsQMXProtocol: ReadsSelectedVFO {

    /// Reads the receive VFO with `FR` (`qrplabs_qmx_get_vfo`,
    /// `qmx.c:335-347`@c615128f2). Split reports VFO A.
    func selectedVFO() async throws -> VFO {
        try await withCATTransaction { try await readReceiveVFO() }
    }

    /// Reads split state and the transmit VFO from the radio.
    ///
    /// Queries `SP`, `FR` and `FT`. The QMX has only three valid
    /// combinations: simplex A, simplex B (transmit B), and split A/B. A
    /// front-panel change between the queries is retried, as Hamlib does.
    ///
    /// ```swift
    /// let routing = try await qmx.getSplitRouting()
    /// // (enabled: false, txVFO: .b) on simplex B
    /// ```
    /// - Returns: Whether split is on, and the VFO that transmits.
    /// - Throws: `RigError.invalidResponse` if three attempts never read a
    ///   coherent combination, or a transport error.
    public func getSplitRouting() async throws -> (enabled: Bool, txVFO: VFO) {
        try await withCATTransaction {
            let selection = try await readSelection()
            return (selection.split, selection.tx)
        }
    }

    /// `FR2` turns split on; split off re-selects the current receive VFO
    /// with `FR0` / `FR1`, so simplex B stays on B
    /// (`qrplabs_qmx_set_split_vfo`, `qmx.c:372-402`@c615128f2, with
    /// RIG_VFO_CURR resolved through `FR` at `qmx.c:379-383`).
    func setSelectionSplit(_ enabled: Bool) async throws {
        if enabled {
            try await kenwood.sendSetCommand("FR2")
        } else {
            try await kenwood.selectVFO(try await readReceiveVFO())
        }
    }

    /// `SP` / `FR` / `FT` as one coherent selection
    /// (`qrplabs_qmx_get_split_vfo`, `qmx.c:404-451`@c615128f2).
    func readSelection() async throws -> (split: Bool, rx: VFO, tx: VFO) {
        for _ in 0..<3 {
            let split = try await readSelector("SP")
            let receive = try await readSelector("FR")
            let transmit = try await readSelector("FT")
            // Simplex A (0/0/0), simplex B (0/1/1) or split A/B (1/0/1);
            // anything else is a front-panel change racing the queries.
            if (!split && receive == transmit) || (split && !receive && transmit) {
                return (split, receive ? .b : .a, transmit ? .b : .a)
            }
        }
        throw RigError.invalidResponse
    }

    private func readReceiveVFO() async throws -> VFO {
        try await readSelector("FR") ? .b : .a
    }

    /// Reads a three-character `XX0` / `XX1` reply (`qmx.c:338-341`).
    private func readSelector(_ command: String) async throws -> Bool {
        let response = try await transact(command)
        guard response.count == 3, response.hasPrefix(command) else {
            throw RigError.invalidResponse
        }
        switch response.last {
        case "0": return false
        case "1": return true
        default: throw RigError.invalidResponse
        }
    }
}
