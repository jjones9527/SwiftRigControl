import Foundation

extension YaesuCATProtocol {
    // Hamlib 49d0aeb ftx1_scan.c:466-650, ftx1_ctcss.c:213-365,
    // ftx1_freq.c:176-468, ftx1_menu.c:80-84,256-262.
    func ftx1ReceiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        // After an exchange that stopped early, resync before the mode or
        // frequency is read (Hamlib 76082c81c, ftx1_scan.c:486,592 and
        // ftx1_freq.c:383,449@c615128f2).
        if setting == .tuningStep || setting == .repeaterOffset { try await ftx1Settle() }
        switch setting {
        case .tuningStep:
            let table = try await ftx1StepTable(vfo: vfo)
            let index = try await settingIntegerQuery(table.command, digits: 1)
            guard table.values.indices.contains(index) else { throw RigError.invalidResponse }
            return table.values[index]
        case .repeaterShift:
            let code = try await settingIntegerQuery("OS\(vfo == .b || vfo == .sub ? 1 : 0)", digits: 1)
            guard code <= 3 else { throw RigError.invalidResponse }
            return code == 1 ? 1 : code == 2 ? -1 : 0
        case .repeaterOffset:
            guard let menu = try await ftx1OffsetMenu(vfo: vfo) else { return 0 }
            let value = try await settingIntegerQuery(menu.command, digits: 4)
            guard value <= menu.max else { throw RigError.invalidResponse }
            return value * menu.unit
        case .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch:
            try ftx1MainToneReceiver(vfo)
            let dcs = setting == .dcsCode || setting == .dcsSquelch
            let values = dcs ? KenwoodFOLayout.codes : ftx1Tones
            let index = try await settingIntegerQuery(dcs ? "CN01" : "CN00", digits: 3)
            guard values.indices.contains(index) else { throw RigError.invalidResponse }
            return values[index]
        }
    }

    func setFTX1ReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        if setting == .tuningStep || setting == .repeaterOffset { try await ftx1Settle() }
        switch setting {
        case .tuningStep:
            guard [0,5,10,20,5000,6250,10000,12500,20000,25000].contains(value) else {
                throw RigError.invalidParameter("Unsupported FTX-1 tuning step")
            }
            let table = try await ftx1StepTable(vfo: vfo)
            guard let index = table.values.firstIndex(of: value) else {
                throw RigError.invalidParameter("FTX-1 step is unavailable in the current mode")
            }
            // Checked EX path: the radio answers ?; to FM DIAL STEP 4-6 even
            // when it holds that step (Hamlib 7794ae412, ftx1_scan.c:641@c615128f2).
            try await ftx1SetMenuChecked(table.command + String(index))
        case .repeaterShift:
            guard (-1...1).contains(value) else { throw RigError.invalidParameter("Invalid repeater shift") }
            try await sendSetCommand("SV0")
            try await sendSetCommand("OS\(vfo == .b || vfo == .sub ? 1 : 0)\(value == 0 ? 0 : value > 0 ? 1 : 2)")
        case .repeaterOffset:
            guard value >= 0, value <= 100_000_000 else { throw RigError.invalidParameter("Invalid FTX-1 repeater offset") }
            guard let menu = try await ftx1OffsetMenu(vfo: vfo) else {
                throw RigError.unsupportedOperation("No FTX-1 repeater offset on this band")
            }
            // Round to the menu's step: the radio silently rounds a value
            // between steps down (Hamlib fa61aaf89, ftx1_freq.c:416-423 and
            // ftx1_menu.c:569@c615128f2: 10 kHz on 28/50 MHz, one unit,
            // 50 kHz, on 144/430 MHz).
            let step = menu.unit * menu.step
            let units = (value / step + (value % step >= (step + 1) / 2 ? 1 : 0)) * menu.step
            guard units <= menu.max else {
                throw RigError.invalidParameter("FTX-1 offset exceeds the band's menu range")
            }
            try await ftx1SetMenuChecked(menu.command + String(format: "%04ld", units))
        case .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch:
            try ftx1MainToneReceiver(vfo)
            let dcs = setting == .dcsCode || setting == .dcsSquelch
            let values = dcs ? KenwoodFOLayout.codes : ftx1Tones
            guard let index = values.firstIndex(of: value) else { throw RigError.invalidParameter("Unsupported FTX-1 tone/code") }
            // The FTX-1 value commands preserve CT enable state. Main's CN
            // setting is transient in memory mode, so escape before writing.
            try await sendSetCommand("SV0")
            try await sendSetCommand((dcs ? "CN01" : "CN00") + String(format: "%03ld", index))
        }
    }

    private func ftx1StepTable(vfo: VFO) async throws -> (command: String, values: [Int]) {
        let mode = try await getModeInTransaction(vfo: vfo)
        switch mode {
        case .fm, .fmN, .dataFM: return ("EX030603", [5000,6250,10000,12500,20000,25000,0])
        case .rtty, .rttyR, .dataLSB, .dataUSB: return ("EX030602", [5,10,20])
        default: return ("EX030601", [5,10,20])
        }
    }

    private func ftx1OffsetMenu(vfo: VFO) async throws -> (command: String, unit: Int, step: Int, max: Int)? {
        let frequency = try await getFrequencyInTransaction(vfo: vfo)
        switch frequency {
        case 28_000_000...30_000_000: return ("EX010316", 1000, 10, 1000)
        case 50_000_000...54_000_000: return ("EX010317", 1000, 10, 4000)
        case 144_000_000...148_000_000: return ("EX010318", 50000, 1, 2000)
        case 420_000_000...470_000_000: return ("EX010319", 50000, 1, 2000)
        default: return nil
        }
    }

    private func ftx1MainToneReceiver(_ vfo: VFO) throws {
        guard vfo == .a || vfo == .main else {
            throw RigError.unsupportedOperation("FTX-1 tone/code mapping is verified for Main only")
        }
    }

    var ftx1Tones: [Int] {
        // The standard Yaesu tone ordering also applies to the FTX-1 and FT-991.
        YaesuReceiverSettingsProfile.models[.ft2000]!.tones
    }
}
