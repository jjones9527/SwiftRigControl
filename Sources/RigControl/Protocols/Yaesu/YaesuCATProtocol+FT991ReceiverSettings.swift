import Foundation

extension YaesuCATProtocol {
    // These hooks differ from generic newcat: enable state gates readback,
    // and DCS has an implemented CN01 mapping (ft991.c:816-1230).
    func isFT991ToneSetting(_ setting: ReceiverSetting) -> Bool {
        (receiverSettingsModel == .ft991 || receiverSettingsModel == .ft991a)
            && [.ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch].contains(setting)
    }

    func ft991ReceiverTone(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        try ft991MainReceiver(vfo)
        if setting == .ctcssTone || setting == .dcsCode {
            let mode = try await getModeInTransaction(vfo: .a)
            guard [.fm, .fmN, .c4fm].contains(mode) else { return 0 }
        }
        let enabled = try await settingIntegerQuery("CT0", digits: 1)
        guard enabled <= 4 else { throw RigError.invalidResponse }
        let dcs = setting == .dcsCode || setting == .dcsSquelch
        let active: Bool
        switch setting {
        case .ctcssTone: active = enabled == 1 || enabled == 2
        case .ctcssSquelch: active = enabled == 1
        case .dcsCode: active = enabled == 3 || enabled == 4
        case .dcsSquelch: active = enabled == 3
        default: active = false
        }
        guard active else { return 0 }
        let values = dcs ? KenwoodFOLayout.codes : ftx1Tones
        let index = try await settingIntegerQuery(dcs ? "CN01" : "CN00", digits: 3)
        guard values.indices.contains(index) else { throw RigError.invalidResponse }
        return values[index]
    }

    func setFT991ReceiverTone(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try ft991MainReceiver(vfo)
        let dcs = setting == .dcsCode || setting == .dcsSquelch
        let values = dcs ? KenwoodFOLayout.codes : ftx1Tones
        guard value == 0 || values.contains(value) else { throw RigError.invalidParameter("Unsupported FT-991 tone/code") }
        guard value != 0 else { try await sendSetCommand("CT00"); return }
        // Hamlib's SQL setter consults the current mode. Require a valid
        // tone-capable mode instead of accepting a write that cannot apply.
        if setting == .ctcssSquelch {
            let mode = try await getModeInTransaction(vfo: .a)
            guard [.fm, .fmN, .c4fm].contains(mode) else { throw RigError.unsupportedOperation("CTCSS squelch requires FM/C4FM") }
        }
        let index = values.firstIndex(of: value)!
        let enabled = setting == .ctcssTone ? 2 : setting == .ctcssSquelch ? 1 : setting == .dcsCode ? 4 : 3
        // Intentional divergence from Hamlib ft991.c:977's short CN0xxx:
        // Yaesu FT-991A CAT Reference 1711-D, p.5 requires both P1 and P2
        // before the three-digit index, for SQL as well as TX tone.
        let command = dcs ? "CN01" : "CN00"
        try await sendSetCommand(command + String(format: "%03ld", index) + ";CT0\(enabled)")
    }

    private func ft991MainReceiver(_ vfo: VFO) throws {
        guard vfo == .a || vfo == .main else { throw RigError.unsupportedOperation("FT-991 tone/code targets the active receiver only") }
    }
}
