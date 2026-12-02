import Foundation

extension YaesuCATProtocol: SupportsReceiverSettings {
    private var receiverSettingsProfile: YaesuReceiverSettingsProfile? {
        receiverSettingsModel.flatMap { YaesuReceiverSettingsProfile.models[$0] }
    }

    /// Settings with a verified query on the configured model.
    public var readableReceiverSettings: Set<ReceiverSetting> {
        receiverSettingsModel == .ftx1 ? Set(ReceiverSetting.allCases) : receiverSettingsProfile?.settings ?? []
    }
    /// Settings with a verified write on the configured model.
    public var writableReceiverSettings: Set<ReceiverSetting> { readableReceiverSettings }

    /// Reads a mapped newcat setting with model-specific units and targeting.
    /// - Parameters:
    ///   - setting: Setting to query.
    ///   - vfo: Receiver selection; unsupported targeting is rejected.
    /// - Returns: Setting in the integer units documented by `ReceiverSetting`.
    /// - Throws: Unsupported, malformed-response or transport errors.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        try await withCATTransaction {
            if receiverSettingsModel == .ftx1 { return try await ftx1ReceiverSetting(setting, vfo: vfo) }
            let profile = try settingsProfile(setting, vfo: vfo)
            if setting == .tuningStep, usesDocumentedMenuSteps { return try await documentedMenuStep(vfo: vfo) }
            if isFT991ToneSetting(setting) { return try await ft991ReceiverTone(setting, vfo: vfo) }
            let second = vfo == .b || vfo == .sub
            switch setting {
            case .tuningStep:
                let mode = try await getModeInTransaction(vfo: vfo)
                guard let steps = profile.steps[mode], steps.count >= 2 else { throw RigError.unsupportedOperation("No tuning-step pair for mode") }
                let fast = try await settingIntegerQuery("FS", digits: 1)
                guard fast <= 1 else { throw RigError.invalidResponse }
                return steps[fast]
            case .repeaterShift:
                let value = try await settingIntegerQuery("OS\(second ? 1 : 0)", digits: 1)
                guard value <= 2 else { throw RigError.invalidResponse }
                return value == 1 ? 1 : value == 2 ? -1 : 0
            case .repeaterOffset:
                guard let command = try await offsetCommand(profile, vfo: vfo) else { return 0 }
                return try await settingIntegerQuery(command, digits: profile.offsetUnit == 100000 ? 3 : 4) * profile.offsetUnit
            case .ctcssTone, .ctcssSquelch:
                let command = "CN\(second ? 1 : 0)" + (profile.longToneIndex ? "0" : "")
                let index = try await settingIntegerQuery(command, digits: profile.longToneIndex ? 3 : 2)
                guard profile.tones.indices.contains(index) else { throw RigError.invalidResponse }
                return profile.tones[index]
            case .dcsCode, .dcsSquelch:
                throw RigError.unsupportedOperation("newcat DCS hook is a stub")
            }
        }
    }

    /// Writes a model-validated newcat setting under one CAT transaction.
    /// - Parameters:
    ///   - setting: Setting to write.
    ///   - value: Setting value; zero CTCSS disables its function as in Hamlib.
    ///   - vfo: Receiver selection; unsupported targeting is rejected.
    /// - Throws: Unsupported, invalid-value, rejection or transport errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            if receiverSettingsModel == .ftx1 {
                try await setFTX1ReceiverSetting(setting, value: value, vfo: vfo)
                return
            }
            let profile = try settingsProfile(setting, vfo: vfo)
            if setting == .tuningStep, usesDocumentedMenuSteps {
                try await setDocumentedMenuStep(value, vfo: vfo)
                return
            }
            if isFT991ToneSetting(setting) {
                try await setFT991ReceiverTone(setting, value: value, vfo: vfo)
                return
            }
            let qualifier = vfo == .b || vfo == .sub ? "1" : "0"
            switch setting {
            case .tuningStep:
                guard value > 0, profile.steps.values.contains(where: { $0.contains(value) }) else {
                    throw RigError.invalidParameter("Unsupported tuning step")
                }
                let mode = try await getModeInTransaction(vfo: vfo)
                guard let steps = profile.steps[mode], steps.count >= 2, steps.contains(value) else {
                    throw RigError.invalidParameter("Step is unavailable in the current mode")
                }
                // Hamlib accepts any requested step and rounds to slow/fast.
                // Swift requires an exact advertised value to avoid silent rounding.
                try await sendSetCommand("FS\(value == steps[0] ? 0 : 1)")
            case .repeaterShift:
                guard (-1...1).contains(value) else { throw RigError.invalidParameter("Invalid duplex direction") }
                try await sendSetCommand("OS\(qualifier)\(value == 0 ? 0 : value > 0 ? 1 : 2)")
            case .repeaterOffset:
                let limit = profile.offsetUnit == 100000 ? 999 : 9999
                guard value >= 0, value % profile.offsetUnit == 0, value / profile.offsetUnit <= limit else {
                    throw RigError.invalidParameter("Offset must fit the model's exact EX command units")
                }
                guard let command = try await offsetCommand(profile, vfo: vfo) else {
                    throw RigError.unsupportedOperation("No repeater offset command on this band")
                }
                try await sendSetCommand(command + String(format: profile.offsetUnit == 100000 ? "%03ld" : "%04ld", value / profile.offsetUnit))
            case .ctcssTone, .ctcssSquelch:
                guard value == 0 || profile.tones.contains(value) else { throw RigError.invalidParameter("Unsupported CTCSS tone") }
                if value == 0 { try await sendSetCommand("CT\(qualifier)0") }
                else {
                    let index = profile.tones.firstIndex(of: value)!
                    let tone = "CN\(qualifier)" + (profile.longToneIndex ? "0" : "")
                        + String(format: profile.longToneIndex ? "%03ld" : "%02ld", index)
                    try await sendSetCommand(tone + ";CT\(qualifier)2")
                    if setting == .ctcssSquelch { try await sendSetCommand("CT\(qualifier)1") }
                }
            case .dcsCode, .dcsSquelch:
                throw RigError.unsupportedOperation("newcat DCS hook is a stub")
            }
        }
    }

    private func settingsProfile(_ setting: ReceiverSetting, vfo: VFO) throws -> YaesuReceiverSettingsProfile {
        guard let profile = receiverSettingsProfile, profile.settings.contains(setting) else {
            throw RigError.unsupportedOperation("Unmapped Yaesu \(setting.rawValue)")
        }
        let second = vfo == .b || vfo == .sub
        let isTone = setting == .ctcssTone || setting == .ctcssSquelch
        guard !second || (isTone ? profile.targetableTone : profile.targetableMode) else {
            throw RigError.unsupportedOperation("Setting cannot directly target receiver B on this model")
        }
        return profile
    }

    func settingIntegerQuery(_ command: String, digits: Int) async throws -> Int {
        try await sendCommand(command)
        let reply = try await receiveResponse()
        let suffix = reply.dropFirst(command.count)
        guard reply.hasPrefix(command), suffix.count == digits,
              suffix.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let value = Int(suffix) else {
            throw RigError.invalidResponse
        }
        return value
    }

    private func offsetCommand(_ profile: YaesuReceiverSettingsProfile, vfo: VFO) async throws -> String? {
        let frequency = try await getFrequencyInTransaction(vfo: vfo)
        // FT-450's EX050 is global, including outside the repeater bands.
        if profile.offsetUnit == 100000 { return profile.offsetCommands[0] }
        let bands: [ClosedRange<UInt64>] = [28_000_000...29_700_000, 50_000_000...54_000_000,
            144_000_000...148_000_000, 430_000_000...450_000_000]
        guard let index = bands.firstIndex(where: { $0.contains(frequency) }),
              !profile.offsetCommands[index].isEmpty else { return nil }
        return profile.offsetCommands[index]
    }
}
