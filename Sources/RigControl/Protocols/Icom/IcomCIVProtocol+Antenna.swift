import Foundation

// MARK: - Antenna selection (Phase 4.4)
//
// CI-V command map (cross-checked against Hamlib's
// `rigs/icom/icom_defs.h` and `icom_set_ant`/`icom_get_ant`):
//
//   C_CTL_ANT  0x12   — antenna selection
//     The "sub-command" position carries the 0-based antenna
//     index (0 = ANT 1, 1 = ANT 2, …). Explicit RX-option profiles
//     require a second byte; preserve it across selection. IC-7700/7800
//     manufacturer command tables override the Hamlib private-cap length/count.
//
// Our public API is 1-based (`selectAntenna(1)` → ANT 1) to
// match how the operator and the Icom front panel refer to the
// jacks. The wire conversion is `byte = index - 1`.

extension IcomCIVProtocol {

    nonisolated var hasRXAntennaOption: Bool {
        switch radioModel {
        case .ic7600, .ic7610, .ic756, .ic756pro, .ic756proII, .ic756proIII, .ic7850, .ic7851, .ic7760, .ic7700, .ic7800: true
        default: false
        }
    }

    public func selectAntenna(_ index: Int) async throws {
        try await withCATTransaction {
            try await selectAntennaInTransaction(index)
        }
    }

    func selectAntennaInTransaction(_ index: Int) async throws {
        try await selectAntennaInTransaction(index, rxOption: nil)
    }

    func selectAntenna(_ index: Int, rxOption: UInt8?) async throws {
        try await withCATTransaction {
            try await selectAntennaInTransaction(index, rxOption: rxOption)
        }
    }

    func selectAntennaInTransaction(_ index: Int, rxOption: UInt8?) async throws {
        guard capabilities.antennaCount > 1 else {
            throw RigError.unsupportedOperation("Antenna selection not supported by this radio")
        }
        guard (1...min(capabilities.antennaCount, 4)).contains(index) else {
            throw RigError.invalidParameter(
                "Antenna index \(index) out of range (1...\(capabilities.antennaCount))"
            )
        }
        let antByte = UInt8(index - 1)  // 0-based on the wire
        // These models require the RX antenna option in the same command.
        // Read and preserve it rather than changing the operator's routing.
        let option: UInt8?
        if hasRXAntennaOption {
            if let rxOption {
                guard rxOption <= 1 else { throw RigError.invalidParameter("Invalid RX antenna option") }
                option = rxOption
            } else {
                option = try await readAntennaInTransaction().option
            }
        } else {
            guard rxOption == nil else { throw RigError.unsupportedOperation("RX antenna option is not supported") }
            option = nil
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [0x12, antByte],
            data: option.map { [$0] } ?? []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Radio rejected antenna selection (\(index))")
        }
    }

    public func getAntenna() async throws -> Int {
        try await withCATTransaction {
            try await getAntennaInTransaction()
        }
    }

    func getAntennaInTransaction() async throws -> Int {
        guard capabilities.antennaCount > 1 else {
            throw RigError.unsupportedOperation("Antenna selection not supported by this radio")
        }
        return try await readAntennaInTransaction().index
    }

    func readAntenna() async throws -> (index: Int, option: UInt8?) {
        try await withCATTransaction {
            try await readAntennaInTransaction()
        }
    }

    /// Reads a per-port RX option on IC-7850/7851 without changing selection.
    /// - Parameter index: Antenna 1 through 4.
    /// - Returns: The model's binary RX option.
    /// - Throws: `RigError` for unsupported models, invalid ports or malformed replies.
    public func antennaOption(for index: Int) async throws -> UInt8 {
        try await withCATTransaction {
            guard radioModel == .ic7850 || radioModel == .ic7851 else {
                throw RigError.unsupportedOperation("Per-port antenna options are mapped only for IC-7850/7851")
            }
            guard (1...4).contains(index) else { throw RigError.invalidParameter("Antenna must be 1 through 4") }
            let selector = UInt8(4 + index)
            // Hamlib 49d0aeb icom.c:8813: 1A 05 03 (05 + zero-based port).
            try await sendFrame(CIVFrame(to: civAddress, command: [0x1a, 0x05], data: [0x03, selector]))
            let response = try await receiveFrame()
            guard response.command == [0x1a], response.data.count == 4,
                  response.data[0] == 0x05, response.data[1] == 0x03, response.data[2] == selector,
                  response.data[3] <= 1 else { throw RigError.invalidResponse }
            return response.data[3]
        }
    }

    func readAntennaInTransaction() async throws -> (index: Int, option: UInt8?) {
        try await sendFrame(CIVFrame(to: civAddress, command: [0x12]))
        let response = try await receiveFrame()
        // CIVFrame.parse stores the antenna byte in data, not command.
        let expectedCount = hasRXAntennaOption ? 2 : 1
        guard response.command == [0x12], response.data.count == expectedCount,
              let antByte = response.data.first else {
            throw RigError.invalidResponse
        }
        let index = Int(antByte) + 1
        guard (1...min(capabilities.antennaCount, 4)).contains(index) else {
            throw RigError.invalidResponse
        }
        let option = expectedCount == 2 ? response.data[1] : nil
        guard option == nil || option == 0 || option == 1 else {
            throw RigError.invalidResponse
        }
        return (index, option)
    }
}
