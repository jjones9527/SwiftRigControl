import Foundation

extension KenwoodProtocol {
    // MARK: - Antenna selection

    /// Selects an antenna for the operating band while preserving other routing settings.
    public func selectAntenna(_ index: Int) async throws {
        try await withCATTransaction {
            try await selectAntennaInTransaction(index)
        }
    }

    func selectAntennaInTransaction(_ index: Int) async throws {
        if levelProfile.txMeterStyle == .ts990, capabilities.antennaCount == 4 {
            guard (1...4).contains(index) else {
                throw RigError.invalidParameter("Antenna index must be 1 through 4")
            }
            let band = try await currentTS990Band()
            try await sendSetCommand("AN0\(band)\(index)99")
            return
        }
        let optionCount = try antennaOptionCount()
        guard (1...2).contains(index) else {
            throw RigError.invalidParameter("Antenna index must be 1 or 2")
        }
        try await sendSetCommand("AN\(index)" + String(repeating: "9", count: optionCount))
    }

    /// Reads the antenna selected for the operating band.
    public func getAntenna() async throws -> Int {
        try await withCATTransaction {
            try await getAntennaInTransaction()
        }
    }

    func getAntennaInTransaction() async throws -> Int {
        if levelProfile.txMeterStyle == .ts990, capabilities.antennaCount == 4 {
            try await sendCommand("AN0")
            let chars = Array(try await receiveResponse())
            guard chars.count == 7, chars[0] == "A", chars[1] == "N", chars[2] == "0",
                  (chars[3] == "0" || chars[3] == "1"),
                  let antenna = chars[4].wholeNumberValue, (1...4).contains(antenna),
                  chars.dropFirst(5).allSatisfy({ $0 == "0" || $0 == "1" }) else {
                throw RigError.invalidResponse
            }
            return antenna
        }
        let optionCount = try antennaOptionCount()
        try await sendCommand("AN")
        let response = try await receiveResponse()
        let chars = Array(response)
        guard chars.count == 3 + optionCount, chars[0] == "A", chars[1] == "N",
              chars[2] == "1" || chars[2] == "2",
              chars.dropFirst(3).allSatisfy({ $0 == "0" || $0 == "1" }) else {
            throw RigError.invalidResponse
        }
        return chars[2] == "1" ? 1 : 2
    }

    private func currentTS990Band() async throws -> Character {
        try await sendCommand("CB")
        let chars = Array(try await receiveResponse())
        guard chars.count == 3, chars[0] == "C", chars[1] == "B",
              chars[2] == "0" || chars[2] == "1" else {
            throw RigError.invalidResponse
        }
        return chars[2]
    }

    private func antennaOptionCount() throws -> Int {
        guard capabilities.antennaCount == 2 else {
            throw RigError.unsupportedOperation("Antenna selection is not supported for this Kenwood model")
        }
        switch levelProfile.txMeterStyle {
        case .ts480: return 0
        case .ts590: return 2
        case .ts890: return 3
        default: throw RigError.unsupportedOperation("Antenna selection is not supported for this Kenwood model")
        }
    }


}
