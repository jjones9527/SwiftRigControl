import Foundation

extension IcomCIVProtocol {
    // MARK: - Frequency Control

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setFrequencyInTransaction(hz, vfo: vfo)
        }
    }

    func setFrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        // IC-9700 VFO A / B: 0x25, see IcomCIVProtocol+SelectedVFOFrequency.
        if let number = selectedVFOFrequencyNumber(for: vfo) {
            try await writeSelectedVFOFrequency(hz, number: number)
            return
        }

        // Radios that act on the selected VFO/band only (IC-7600, IC-7100,
        // IC-705) reach `vfo` by selecting it, then select the current VFO
        // again (IcomCIVProtocol+VFORestore).
        try await withVFOSelected(vfo) {
            let (command, data) = commandSet.setFrequencyCommand(frequency: hz)
            try await sendFrame(CIVFrame(to: civAddress, command: command, data: data))
            guard try await receiveFrame().isAck else {
                throw RigError.commandFailed("Radio rejected frequency \(hz) Hz")
            }
        }
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try await withCATTransaction {
            try await getFrequencyInTransaction(vfo: vfo)
        }
    }

    func getFrequencyInTransaction(vfo: VFO) async throws -> UInt64 {
        // IC-9700 VFO A / B: 0x25, see IcomCIVProtocol+SelectedVFOFrequency.
        // A NAK (satellite mode) falls through to the select-and-0x03 path.
        if let number = selectedVFOFrequencyNumber(for: vfo),
           let hz = try await readSelectedVFOFrequency(number: number) {
            return hz
        }

        // Select, read, select the current VFO again (IcomCIVProtocol+VFORestore).
        return try await withVFOSelected(vfo) {
            try await sendFrame(CIVFrame(to: civAddress, command: commandSet.readFrequencyCommand()))
            return try commandSet.parseFrequencyResponse(try await receiveFrame())
        }
    }

}
