import Foundation

// MARK: - Antenna selection (Phase 4.4)
//
// CI-V command map (cross-checked against Hamlib's
// `rigs/icom/icom_defs.h` and `icom_set_ant`/`icom_get_ant`):
//
//   C_CTL_ANT  0x12   — antenna selection
//     The "sub-command" position carries the 0-based antenna
//     index (0 = ANT 1, 1 = ANT 2, …). The IC-7600 and IC-7610
//     also require an RX-antenna option byte; preserve it across selection.
//
// Our public API is 1-based (`selectAntenna(1)` → ANT 1) to
// match how the operator and the Icom front panel refer to the
// jacks. The wire conversion is `byte = index - 1`.

extension IcomCIVProtocol {

    nonisolated var hasRXAntennaOption: Bool {
        radioModel == .ic7600 || radioModel == .ic7610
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
        guard (1...capabilities.antennaCount).contains(index) else {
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
        guard (1...capabilities.antennaCount).contains(index) else {
            throw RigError.invalidResponse
        }
        let option = expectedCount == 2 ? response.data[1] : nil
        guard option == nil || option == 0 || option == 1 else {
            throw RigError.invalidResponse
        }
        return (index, option)
    }
}
