import Foundation

extension TenTecOrionProtocol: SupportsAntennaRouting {
    /// Selects ANT1/2 for the main receiver while preserving the other receiver.
    /// - Parameter index: Antenna 1 or 2; the RX-only input is read but not selected here.
    /// - Throws: `RigError` for unsupported models, malformed state or invalid choice.
    public func selectAntenna(_ index: Int) async throws { try await selectAntenna(index, vfo: .main) }

    /// Selects ANT1/2 for an explicit receiver, preserving its peer and RX-only assignment.
    /// - Parameters:
    ///   - index: Antenna 1 or 2.
    ///   - vfo: Main/A or Sub/B receiver.
    /// - Throws: `RigError` for unsupported models, invalid choice or malformed state.
    public func selectAntenna(_ index: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            try antennaModelGuard()
            guard (1...2).contains(index) else { throw RigError.invalidParameter("Antenna must be 1 or 2") }
            var assignments = try await readAntennaAssignments()
            let target: UInt8 = (vfo == .a || vfo == .main) ? 1 : 2
            for position in assignments.indices { assignments[position] &= ~target }
            assignments[index - 1] |= target
            // Hamlib orion.c:2212 re-encodes ?KA, but forces ANT3=N.
            // Preserve the peer receiver's RX-only input instead.
            let letters: [UInt8] = [78, 77, 83, 66] // N M S B
            try await sendSet([75, 65] + assignments.map { letters[Int($0)] })
        }
    }

    /// Reads the main receiver's selected input, including RX-only antenna 3.
    /// - Returns: Antenna 1, 2 or RX-only input 3.
    /// - Throws: `RigError` for unsupported models or malformed status.
    public func getAntenna() async throws -> Int { try await antennaRouting(vfo: .main).selected }

    /// Reads a receiver's antenna without inventing a transmit route.
    /// - Parameter vfo: Main/A or Sub/B receiver.
    /// - Returns: Selected receive input; separate TX route remains unknown.
    /// - Throws: `RigError` for unsupported models or ambiguous assignments.
    public func antennaRouting(vfo: VFO) async throws -> AntennaRouting {
        try await withCATTransaction {
            try antennaModelGuard()
            let assignments = try await readAntennaAssignments()
            let target: UInt8 = (vfo == .a || vfo == .main) ? 1 : 2
            let index = assignments.firstIndex { $0 & target != 0 }!
            return AntennaRouting(selected: index + 1, transmit: nil, receive: index + 1)
        }
    }

    private func antennaModelGuard() throws {
        guard (radioModel == .orion || radioModel == .orionII), capabilities.antennaCount == 2 else {
            throw RigError.unsupportedOperation("Antenna routing is mapped only for Orion/Orion II")
        }
    }

    private func readAntennaAssignments() async throws -> [UInt8] {
        try await sendQuery([75, 65])
        let response = try await readResponse()
        guard response.count == 5, response.prefix(2) == [75, 65] else { throw RigError.invalidResponse }
        var result: [UInt8] = []
        for byte in response.dropFirst(2) {
            switch byte {
            case 78: result.append(0)
            case 77: result.append(1)
            case 83: result.append(2)
            case 66: result.append(3)
            default: throw RigError.invalidResponse
            }
        }
        guard result.filter({ $0 & 1 != 0 }).count == 1,
              result.filter({ $0 & 2 != 0 }).count == 1 else { throw RigError.invalidResponse }
        return result
    }
}
