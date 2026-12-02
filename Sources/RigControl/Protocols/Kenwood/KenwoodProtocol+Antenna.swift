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
    /// TS-2000's AN0 fixed-band result maps to logical antenna 1, as in Hamlib;
    /// it does not identify an HF antenna connector on a VHF/UHF band.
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
              chars[2] == "1" || chars[2] == "2" ||
                (chars[2] == "0" && receiverSettingsModel == .ts2000),
              chars.dropFirst(3).allSatisfy({ $0 == "0" || $0 == "1" }) else {
            throw RigError.invalidResponse
        }
        return chars[2] == "2" ? 2 : 1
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
        // Explicit registrations: ts2000.c:1926-1927, ts870s.c:676-677,
        // ts570.c:1071-1072/1264-1265 at Hamlib 49d0aeb. None has AN options.
        switch receiverSettingsModel {
        case .ts2000, .ts870s, .ts570d, .ts570s, .tx500, .pihpsdr: return 0
        default: break
        }
        switch levelProfile.txMeterStyle {
        case .ts480: return 0
        case .ts590: return 2
        case .ts890: return 3
        default: throw RigError.unsupportedOperation("Antenna selection is not supported for this Kenwood model")
        }
    }


}
