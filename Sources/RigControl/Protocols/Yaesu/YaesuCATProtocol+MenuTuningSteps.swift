extension YaesuCATProtocol {
    var usesDocumentedMenuSteps: Bool { receiverSettingsModel == .ft710 || receiverSettingsModel == .ftdx10 }

    func documentedMenuStep(vfo: VFO) async throws -> Int {
        let menu = try await documentedStepMenu(vfo: vfo)
        let index = try await settingIntegerQuery(menu.command, digits: 1)
        guard menu.values.indices.contains(index) else { throw RigError.invalidResponse }
        return menu.values[index]
    }

    func setDocumentedMenuStep(_ value: Int, vfo: VFO) async throws {
        guard [5,10,20,2500,5000,6250,9000,10000,12500,20000,25000].contains(value) else {
            throw RigError.invalidParameter("Unsupported menu tuning step")
        }
        let menu = try await documentedStepMenu(vfo: vfo)
        guard let index = menu.values.firstIndex(of: value) else { throw RigError.invalidParameter("Step is unavailable in the current mode") }
        try await sendSetCommand(menu.command + String(index))
    }

    private func documentedStepMenu(vfo: VFO) async throws -> (command: String, values: [Int]) {
        // Manufacturer CAT references: FT-710 2306-C and FTDX10 2308-F,
        // MENU chart 03/05. Hamlib's generic FS hook is unavailable on these
        // models; their documented EX menus provide mode-specific steps.
        let mode = try await getModeInTransaction(vfo: vfo)
        switch mode {
        case .fm, .fmN, .dataFM, .dataFMN: return ("EX030505", [5000,6250,10000,12500,20000,25000])
        case .am, .amN: return ("EX030504", [2500,5000,9000,10000,12500,25000])
        case .rtty, .rttyR, .dataUSB, .dataLSB: return ("EX030502", receiverSettingsModel == .ft710 ? [5,10,20] : [5,10])
        default: return ("EX030501", receiverSettingsModel == .ft710 ? [5,10,20] : [5,10])
        }
    }
}
