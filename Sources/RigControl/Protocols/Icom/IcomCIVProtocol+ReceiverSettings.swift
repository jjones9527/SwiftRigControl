extension IcomCIVProtocol: SupportsReceiverSettings {
    /// Model-specific settings with a generic CI-V read mapping.
    public var readableReceiverSettings: Set<ReceiverSetting> {
        IcomReceiverSettingsProfile.models[radioModel]?.read ?? []
    }

    /// Model-specific settings with a generic CI-V write mapping.
    public var writableReceiverSettings: Set<ReceiverSetting> {
        IcomReceiverSettingsProfile.models[radioModel]?.write ?? []
    }

    /// Reads a mapped receiver setting with strict width and BCD validation.
    /// - Parameters:
    ///   - setting: Setting to query, in its documented integer units.
    ///   - vfo: Receiver/VFO supported by this model's selection command.
    /// - Returns: Decoded setting value.
    /// - Throws: Unsupported, malformed-response or transport errors.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        try await withCATTransaction {
            guard let profile = IcomReceiverSettingsProfile.models[radioModel],
                  profile.read.contains(setting) else {
                throw RigError.unsupportedOperation("CI-V read \(setting.rawValue)")
            }
            try requireReachableReceiver(vfo)
            let command = receiverSettingCommand(setting, writing: false)
            // Select, read, select the current VFO again (IcomCIVProtocol+VFORestore).
            let reply = try await withVFOSelected(vfo) {
                try await sendFrame(CIVFrame(to: civAddress, command: command, data: []))
                return try await receiveFrame()
            }
            guard reply.command == [command[0]] else { throw RigError.invalidResponse }
            var bytes = reply.data
            if command.count == 2 {
                guard bytes.first == command[1] else { throw RigError.invalidResponse }
                bytes.removeFirst()
            }
            switch setting {
            case .tuningStep:
                guard bytes.count == 1, let step = profile.steps.first(where: { $0.value == bytes[0] }) else {
                    throw RigError.invalidResponse
                }
                return step.key
            case .repeaterShift:
                guard bytes.count == 1 else { throw RigError.invalidResponse }
                switch bytes[0] {
                case 0, 1, 0x10, 0x13: return 0
                case 0x11: return -1
                case 0x12: return 1
                default: throw RigError.invalidResponse
                }
            case .repeaterOffset:
                guard bytes.count == profile.offsetBytes else { throw RigError.invalidResponse }
                return try Self.decodeSettingBCD(bytes.reversed()) * 100
            case .ctcssTone, .ctcssSquelch:
                guard bytes.count == 3 else { throw RigError.invalidResponse }
                let tone = try Self.decodeSettingBCD(bytes)
                guard profile.tones.contains(tone) else { throw RigError.invalidResponse }
                return tone
            case .dcsCode, .dcsSquelch:
                // Hamlib icom.c:8170: polarity is separate from the two BCD code bytes.
                guard bytes.count == 3, [0x00, 0x01, 0x10, 0x11].contains(bytes[0]) else {
                    throw RigError.invalidResponse
                }
                let code = try Self.decodeSettingBCD(bytes.dropFirst())
                guard profile.codes.contains(code) else { throw RigError.invalidResponse }
                return code
            }
        }
    }

    /// Writes a model-validated setting; tone enable flags are unchanged.
    /// - Parameters:
    ///   - setting: Setting to write.
    ///   - value: Value in the documented integer units; DCS uses normal polarity.
    ///   - vfo: Receiver/VFO supported by this model's selection command.
    /// - Throws: Unsupported, invalid-value, rejection or transport errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            guard let profile = IcomReceiverSettingsProfile.models[radioModel],
                  profile.write.contains(setting) else {
                throw RigError.unsupportedOperation("CI-V write \(setting.rawValue)")
            }
            // Validate before VFO selection so invalid requests issue no writes.
            let bytes: [UInt8]
            switch setting {
            case .tuningStep:
                guard let code = profile.steps[value] else { throw RigError.invalidParameter("Unsupported tuning step") }
                bytes = [code]
            case .repeaterShift:
                guard (-1...1).contains(value) else { throw RigError.invalidParameter("Invalid repeater shift") }
                bytes = [value == 0 ? 0x10 : value == -1 ? 0x11 : 0x12]
            case .repeaterOffset:
                guard value >= 0, value % 100 == 0,
                      value / 100 < Int(pow10: profile.offsetBytes * 2) else {
                    throw RigError.invalidParameter("Offset must fit the model's BCD field in exact 100 Hz units")
                }
                bytes = Self.encodeSettingBCD(value / 100, count: profile.offsetBytes).reversed()
            case .ctcssTone, .ctcssSquelch:
                guard profile.tones.contains(value) else { throw RigError.invalidParameter("Unsupported CTCSS tone") }
                bytes = Self.encodeSettingBCD(value, count: 3)
            case .dcsCode, .dcsSquelch:
                guard profile.codes.contains(value) else { throw RigError.invalidParameter("Unsupported DCS code") }
                bytes = Self.encodeSettingBCD(value, count: 3)
            }
            try requireReachableReceiver(vfo)
            try await withVFOSelected(vfo) {
                try await sendFrame(CIVFrame(to: civAddress,
                    command: receiverSettingCommand(setting, writing: true), data: bytes))
                guard try await receiveFrame().isAck else { throw RigError.commandFailed("CI-V setting rejected") }
            }
        }
    }

    /// Refuses receiver B on radios that cannot select it, before any I/O.
    ///
    /// Receiver B is reachable without a select when it already is the
    /// selected VFO (``currentVFO``, set by `07 01` / `07 D1`): the command
    /// then acts on it, as Hamlib's does: for `RIG_VFO_CURR` or the current
    /// VFO `rig_set_ts` calls the backend with no `set_vfo`
    /// (`rig.c:7123-7127` at `ba5c3640c`; `rig_set_rptr_shift`,
    /// `rig_set_rptr_offs` and `tones.c` `rig_set_ctcss_tone` /
    /// `rig_set_dcs_code` alike), and `icom_set_ts` (`icom.c:7215`) sends a
    /// bare `10 nn`. Through the 2026-12-26 parity run a rigctld `V VFOB`
    /// on the IC-7000, IC-703, IC-718, IC-7200, IC-7410, IC-R75, IC-R7100,
    /// ID-51, ID-52 (PLUS), G90 and X6100/X6200 (no select-and-restore
    /// routing) made every later `N`, `C`, `D`, `R` and `O` fail with
    /// RPRT -11.
    private func requireReachableReceiver(_ vfo: VFO) throws {
        let selects = capabilities.requiresVFOSelection && vfoSelectCommand(vfo) != nil
        if !selects, vfo == .b || vfo == .sub, !selectsSameVFO(vfo, currentVFO) {
            throw RigError.unsupportedOperation("Setting cannot target receiver B on this model")
        }
    }

    private func receiverSettingCommand(_ setting: ReceiverSetting, writing: Bool) -> [UInt8] {
        // Hamlib 49d0aeb icom.c:5617-5808,7133-7222,7970-8310.
        switch setting {
        case .tuningStep: [0x10]
        case .repeaterShift: [0x0F]
        case .repeaterOffset: [writing ? 0x0D : 0x0C]
        case .ctcssTone: [0x1B, 0x00]
        case .ctcssSquelch: [0x1B, 0x01]
        case .dcsCode, .dcsSquelch: [0x1B, 0x02]
        }
    }

    private static func encodeSettingBCD(_ value: Int, count: Int) -> [UInt8] {
        var remainder = value
        var bytes = [UInt8](repeating: 0, count: count)
        for index in bytes.indices.reversed() {
            bytes[index] = UInt8((remainder / 10 % 10) << 4 | remainder % 10)
            remainder /= 100
        }
        return bytes
    }

    private static func decodeSettingBCD(_ bytes: some Sequence<UInt8>) throws -> Int {
        try bytes.reduce(0) { value, byte in
            guard byte >> 4 <= 9, byte & 0x0F <= 9 else { throw RigError.invalidResponse }
            return value * 100 + Int(byte >> 4) * 10 + Int(byte & 0x0F)
        }
    }
}

private extension Int {
    init(pow10 exponent: Int) {
        self = (0..<exponent).reduce(1) { value, _ in value * 10 }
    }
}
