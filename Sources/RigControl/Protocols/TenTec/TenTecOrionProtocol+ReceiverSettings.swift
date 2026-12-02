import Foundation

extension TenTecOrionProtocol: SupportsReceiverSettings {
    /// Orion and Orion II expose receiver tuning increments through RMI/RSI.
    public var readableReceiverSettings: Set<ReceiverSetting> {
        radioModel == .orion || radioModel == .orionII ? [.tuningStep] : []
    }
    /// Settings with a verified Orion-family write command.
    public var writableReceiverSettings: Set<ReceiverSetting> { readableReceiverSettings }

    /// Reads the main or sub receiver's tuning increment.
    /// - Parameters:
    ///   - setting: Must be tuningStep.
    ///   - vfo: A/Main selects Main; Sub selects Sub. B is ambiguous and rejected.
    /// - Returns: Tuning increment in Hz.
    /// - Throws: Unsupported, malformed-response or transport errors.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        try await withCATTransaction {
            let command = try tuningStepCommand(setting, vfo: vfo)
            try await sendQuery(Array(command.utf8))
            let reply = String(decoding: try await readResponse(), as: UTF8.self)
            let digits = reply.dropFirst(command.count)
            guard reply.hasPrefix(command), !digits.isEmpty,
                  digits.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let hz = Int(digits),
                  Self.tuningSteps.contains(hz) else { throw RigError.invalidResponse }
            return hz
        }
    }

    /// Sets a supported receiver tuning increment.
    /// - Parameters:
    ///   - setting: Must be tuningStep.
    ///   - value: Advertised increment in Hz.
    ///   - vfo: A/Main selects Main; Sub selects Sub.
    /// - Throws: Unsupported, invalid-value or transport errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            let command = try tuningStepCommand(setting, vfo: vfo)
            guard Self.tuningSteps.contains(value) else { throw RigError.invalidParameter("Unsupported Orion tuning step") }
            // Hamlib 49d0aeb orion.c:898-944 and orion.h tuning_steps.
            try await sendSet(Array((command + String(value)).utf8))
        }
    }

    private static let tuningSteps: Set<Int> = [1,10,100,1000,10000,100000]

    private func tuningStepCommand(_ setting: ReceiverSetting, vfo: VFO) throws -> String {
        guard readableReceiverSettings.contains(setting), vfo != .b else { throw RigError.unsupportedOperation("Unmapped Orion setting/receiver") }
        return vfo == .sub ? "RSI" : "RMI"
    }
}
