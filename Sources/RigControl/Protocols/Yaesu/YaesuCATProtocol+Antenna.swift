import Foundation

extension YaesuCATProtocol {
    /// Selects an antenna on an explicitly mapped model's main receiver.
    /// - Parameter index: A transmit/combined choice in the model's antenna count.
    /// - Throws: `RigError` for an unmapped model, invalid choice or radio rejection.
    public func selectAntenna(_ index: Int) async throws {
        try await selectAntenna(index, vfo: .main)
    }

    /// Selects an antenna without changing the operating receiver or routing menus.
    /// Main/A and Sub/B are aliases on the mapped dual-receiver models.
    /// - Parameters:
    ///   - index: Transmit/combined choice; sparse RX-only identity 5 uses the RX API.
    ///   - vfo: Explicit receiver. Single-target models accept Main/A only.
    /// - Throws: `RigError` for invalid choices, unsupported targets or transport errors.
    public func selectAntenna(_ index: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            let profile = try antennaProfile()
            let receiver = try antennaReceiver(vfo, profile: profile)
            guard (1...profile.count).contains(index) else {
                throw RigError.invalidParameter("Antenna index must be 1 through \(profile.count)")
            }
            try await sendSetCommand("AN\(receiver)\(index)")
        }
    }

    /// Reads the main receiver's selection, independently of RX/menu routing.
    /// - Returns: AN's antenna selection; FT-2000/5000/9000 report the TX choice.
    /// - Throws: `RigError` for unsupported models, malformed replies or transport errors.
    public func getAntenna() async throws -> Int {
        try await withCATTransaction {
            try await readAntennaSelection(vfo: .main).selection
        }
    }

    /// Reads selection and known TX/RX routes for an explicit receiver.
    /// FTDX-101 ANT3 menu values with conflicting firmware documentation return
    /// an unknown TX route instead of assuming a connector.
    ///
    /// ```swift
    /// let routing = try await radio.antennaRouting(vfo: .sub)
    /// ```
    /// - Parameter vfo: Receiver to address.
    /// - Returns: Radio selection and independently known antenna routes.
    /// - Throws: `RigError` for unsupported targets, malformed replies or transport errors.
    public func antennaRouting(vfo: VFO) async throws -> AntennaRouting {
        try await withCATTransaction { try await antennaRoutingInTransaction(vfo: vfo) }
    }

    /// Enables/disables the dedicated RX input on FT-2000/FTDX-5000/FTDX-9000.
    /// Reads current state first and verifies both the RX flag and unchanged TX
    /// choice afterward. The RX selection is never resent after uncertain delivery.
    ///
    /// - Important: Provisional. Enabling sends `AN<r>5` per the FTDX-5000/9000
    ///   CAT tables; disabling re-sends the current TX choice on the assumption
    ///   that it clears the RX flag, which no manufacturer table states. No
    ///   FT-2000 CAT table has been cited for this setter. Hardware confirmation
    ///   is pending; an unmet postcondition throws instead of guessing.
    /// - Parameters:
    ///   - enabled: Whether the dedicated RX input should be selected.
    ///   - vfo: Receiver; FT-2000 accepts Main/A only.
    /// - Throws: `RigError` for unsupported models, rejection or an unmet postcondition.
    public func setReceiveAntenna(_ enabled: Bool, vfo: VFO = .main) async throws {
        try await withCATTransaction {
            let profile = try antennaProfile()
            let receiver = try antennaReceiver(vfo, profile: profile)
            guard profile.rxFlag else {
                throw RigError.unsupportedOperation("Dedicated RX-input control is not mapped")
            }
            let before = try await readAntennaSelection(vfo: vfo)
            if before.rxOnly == enabled { return }
            // CAT AN tables define 5=RX and 1...count=combined/TX choice.
            // Readback is mandatory: AN05 repeat behavior is firmware dependent.
            try await sendSetCommand("AN\(receiver)\(enabled ? 5 : before.selection)", retry: false)
            let after = try await readAntennaSelection(vfo: vfo)
            guard after.rxOnly == enabled, after.selection == before.selection else {
                throw RigError.commandFailed("Antenna routing did not reach the requested RX state")
            }
        }
    }

    func currentAntennaRouting() async throws -> AntennaRouting {
        try await withCATTransaction {
            let receiver = try await currentAntennaReceiver()
            return try await antennaRoutingInTransaction(vfo: receiver)
        }
    }

    func selectCurrentAntenna(_ index: Int) async throws {
        try await withCATTransaction {
            let profile = try antennaProfile()
            guard (1...profile.count).contains(index) else { throw RigError.invalidParameter("Invalid antenna index") }
            let vfo = try await currentAntennaReceiver()
            let receiver = try antennaReceiver(vfo, profile: profile)
            try await sendSetCommand("AN\(receiver)\(index)")
        }
    }

    private func currentAntennaReceiver() async throws -> VFO {
        guard try antennaProfile().targeted else { return .main }
        try await sendCommand("VS")
        switch try await receiveResponse() {
        case "VS0": return .main
        case "VS1": return .sub
        default: throw RigError.invalidResponse
        }
    }

    // Compatibility helpers used by existing bridge fixtures.
    func ft2000AntennaRouting() async throws -> (current: Int, tx: Int, rx: Int) {
        guard receiverSettingsModel == .ft2000 else { throw RigError.unsupportedOperation("Not FT-2000") }
        let route = try await antennaRouting(vfo: .main)
        // FT-2000 routes are always decoded from AN, never left unknown.
        guard let tx = route.transmit, let rx = route.receive else { throw RigError.invalidResponse }
        return (route.selected, tx, rx)
    }

    func ftdx3000AntennaRouting() async throws -> (current: Int, tx: Int, rx: Int) {
        guard receiverSettingsModel == .ftdx3000 else { throw RigError.unsupportedOperation("Not FTDX-3000") }
        let route = try await antennaRouting(vfo: .main)
        // FTDX-3000 decodes EX032 for ANT3, so both routes are always known.
        guard let tx = route.transmit, let rx = route.receive else { throw RigError.invalidResponse }
        return (tx, tx, rx)
    }

    private struct AntennaProfile {
        let count: Int
        let targeted: Bool
        let rxFlag: Bool
    }

    private func antennaProfile() throws -> AntennaProfile {
        let profile: AntennaProfile
        switch receiverSettingsModel {
        case .ft2000: profile = .init(count: 2, targeted: false, rxFlag: true)
        case .ft950, .ftdx1200: profile = .init(count: 2, targeted: false, rxFlag: false)
        case .ftdx3000: profile = .init(count: 3, targeted: false, rxFlag: false)
        case .ftdx5000, .ftdx9000: profile = .init(count: 4, targeted: true, rxFlag: true)
        case .ftdx101d, .ftdx101mp: profile = .init(count: 3, targeted: true, rxFlag: false)
        default: throw RigError.unsupportedOperation("Antenna selection is not mapped for this Yaesu model")
        }
        guard capabilities.antennaCount == profile.count else {
            throw RigError.unsupportedOperation("Antenna capability does not match the mapped model")
        }
        return profile
    }

    private func antennaReceiver(_ vfo: VFO, profile: AntennaProfile) throws -> Int {
        switch vfo {
        case .a, .main: return 0
        case .b, .sub:
            guard profile.targeted else { throw RigError.unsupportedOperation("Antenna receiver is not targetable") }
            return 1
        }
    }

    private func readAntennaSelection(vfo: VFO) async throws -> (selection: Int, rxOnly: Bool) {
        let profile = try antennaProfile()
        let receiver = try antennaReceiver(vfo, profile: profile)
        try await sendCommand("AN\(receiver)")
        let chars = Array(try await receiveResponse())
        // Manufacturer AN tables: AN <receiver> <choice> <RX flag/fixed zero>.
        guard chars.count == 5, chars[0] == "A", chars[1] == "N",
              chars[2] == Character(String(receiver)),
              let selection = chars[3].asciiValue, (49...(48 + profile.count)).contains(Int(selection)),
              chars[4] == "0" || (profile.rxFlag && chars[4] == "1") else {
            throw RigError.invalidResponse
        }
        return (Int(selection) - 48, chars[4] == "1")
    }

    private func antennaRoutingInTransaction(vfo: VFO) async throws -> AntennaRouting {
        let state = try await readAntennaSelection(vfo: vfo)
        var tx: Int? = state.selection
        var rx = state.rxOnly ? 5 : state.selection
        if receiverSettingsModel == .ftdx3000, state.selection == 3 {
            try await sendCommand("EX032")
            switch try await receiveResponse() {
            case "EX0320": tx = 3
            case "EX0321": tx = 1
            case "EX0322": tx = 2
            default: throw RigError.invalidResponse
            }
            rx = 3
        }
        if receiverSettingsModel == .ftdx101d || receiverSettingsModel == .ftdx101mp, state.selection == 3 {
            try await sendCommand("EX030103")
            let reply = try await receiveResponse()
            guard ["EX0301030", "EX0301031", "EX0301032", "EX0301033"].contains(reply) else {
                throw RigError.invalidResponse
            }
            // CAT 2308-L says 1=RX ANT; the operating guide/addendum define
            // 1/2/3 differently. Without firmware identity, only TRX is unambiguous.
            tx = reply == "EX0301030" ? 3 : nil
            rx = 3
        }
        return AntennaRouting(selected: state.selection, transmit: tx, receive: rx)
    }
}
