import Foundation

extension KenwoodProtocol: SupportsReceiverSettings {
    private var receiverSettingsProfile: KenwoodReceiverSettingsProfile? {
        receiverSettingsModel.flatMap { KenwoodReceiverSettingsProfile.models[$0] }
    }

    /// CTCSS settings with a mapped query for this model.
    public var readableReceiverSettings: Set<ReceiverSetting> {
        guard let profile = receiverSettingsProfile else { return [] }
        return profile.squelch ? [.ctcssTone, .ctcssSquelch] : [.ctcssTone]
    }
    /// CTCSS settings with a mapped value setter for this model.
    public var writableReceiverSettings: Set<ReceiverSetting> { readableReceiverSettings }

    /// Reads a CTCSS value from IF, TN or CN using the model's index base.
    /// - Parameters:
    ///   - setting: Transmit tone or receive squelch tone.
    ///   - vfo: Main or a directly targetable TS-990 sub receiver.
    /// - Returns: Tone frequency in tenths of Hz.
    /// - Throws: Unsupported, malformed-response or transport errors.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        try await withCATTransaction {
            let profile = try toneProfile(setting, vfo: vfo)
            let dual = receiverSettingsModel == .ts990s
            let qualifier = dual ? (vfo == .b || vfo == .sub ? "1" : "0") : ""
            let command: String
            let offset: Int
            if setting == .ctcssSquelch { command = "CN" + qualifier; offset = command.count }
            else if dual || receiverSettingsModel == .ts890s { command = "TN" + qualifier; offset = command.count }
            else { command = "IF"; offset = 34 }
            try await sendCommand(command)
            let reply = try await receiveResponse()
            guard reply.hasPrefix(command), reply.count == (command == "IF" ? 37 : offset + 2) else { throw RigError.invalidResponse }
            let token = String(reply.dropFirst(offset).prefix(2))
            guard token.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let raw = Int(token),
                  profile.tones.indices.contains(raw - profile.base) else { throw RigError.invalidResponse }
            return profile.tones[raw - profile.base]
        }
    }

    /// Sets the stored CTCSS frequency without altering function-enable flags.
    /// - Parameters:
    ///   - setting: Transmit tone or receive squelch tone.
    ///   - value: Allowed tone in tenths of Hz.
    ///   - vfo: Main or a directly targetable TS-990 sub receiver.
    /// - Throws: Unsupported, invalid-value or transport errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            let profile = try toneProfile(setting, vfo: vfo)
            guard let index = profile.tones.firstIndex(of: value) else { throw RigError.invalidParameter("Unsupported CTCSS tone") }
            let raw = index + profile.base
            let qualifier = receiverSettingsModel == .ts990s ? (vfo == .b || vfo == .sub ? "1" : "0") : ""
            let command: String
            if setting == .ctcssSquelch { command = "CN" + qualifier + String(format: "%02ld", raw) }
            else if profile.toneWriteStyle == 1 { command = "EX057" + String(format: "%04ld", raw) }
            else { command = "TN" + qualifier + String(format: "%02ld", raw) }
            // kenwood_transaction(NULL reply) verifies sets through ID;
            // use the existing bounded rejection/verification path.
            try await sendSetCommand(command)
        }
    }

    private func toneProfile(_ setting: ReceiverSetting, vfo: VFO) throws -> KenwoodReceiverSettingsProfile {
        guard let profile = receiverSettingsProfile,
              setting == .ctcssTone || setting == .ctcssSquelch && profile.squelch else {
            throw RigError.unsupportedOperation("Unmapped Kenwood receiver setting")
        }
        guard vfo == .a || vfo == .main || receiverSettingsModel == .ts990s else {
            throw RigError.unsupportedOperation("CTCSS cannot directly target receiver B on this model")
        }
        return profile
    }
}
