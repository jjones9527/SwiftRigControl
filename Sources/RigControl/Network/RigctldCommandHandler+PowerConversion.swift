import Foundation

// rigctld `power2mW` (`2`) and `mW2power` (`4`), per model as Hamlib computes
// them (see HamlibPowerConversion). Through v1.5.0 every radio but the FTX-1
// and K4 used one catalog wattage, ignored the frequency and mode and
// truncated to whole watts: 50% AM on an IC-7300 at 7.074 MHz gave 50000 mW
// where Hamlib gives 12500 (the AM range's 25 W, ic7300.c).
//
// Divergence: Hamlib rigctld ends the client's connection after the positive
// `RIG_ETRUNC` of an over-range `mW2power` (rigctld.c:1659 loops only while
// the code is 0 or a negative soft error). We answer the same `RPRT 10` and
// keep the connection.

extension RigctldCommandHandler {

    /// `rig_power2mW` for this radio.
    func powerToMilliwatts(_ power: Double, frequency: UInt64, mode: String,
                           command: RigctldCommand) async throws -> RigctldResponse {
        guard let model = HamlibPowerConversion.models[rigController.radio.fullName] else {
            return try await catalogPowerToMilliwatts(power, command: command)
        }
        let fraction = Float(power)
        let hz = Double(frequency)
        let outcome: HamlibPowerConversion.Outcome
        switch model.backend {
        case .generic:
            outcome = HamlibPowerConversion.genericPower2mW(fraction, frequency: hz, mode: mode, model: model)
        case .icom:
            outcome = HamlibPowerConversion.icomPower2mW(fraction, frequency: hz, mode: mode, model: model)
        case .newcat:
            let watts = HamlibPowerConversion.newcatFullScaleWatts(rigID: try await newcatRigID())
            outcome = HamlibPowerConversion.scaledPower2mW(fraction, fullScaleMilliwatts: watts * 1000)
        case .k3:
            let watts = try await (rigController.rawProtocol as? ElecraftProtocol)?.k3PowerScaleWatts() ?? 15
            outcome = HamlibPowerConversion.k3Power2mW(fraction, maxWatts: watts)
        case .k4:
            outcome = HamlibPowerConversion.k4Power2mW(fraction, maxMilliwatts: try await k4MaxMilliwatts())
        case .ft817:
            outcome = HamlibPowerConversion.ft817Power2mW(fraction)
        case .ftx1:
            return try await catalogPowerToMilliwatts(power, command: command)
        }
        return response(outcome, command: command)
    }

    /// `rig_mW2power` for this radio.
    func milliwattsToPower(_ milliwatts: Int, frequency: UInt64, mode: String,
                           command: RigctldCommand) async throws -> RigctldResponse {
        guard let model = HamlibPowerConversion.models[rigController.radio.fullName] else {
            return try await catalogMilliwattsToPower(milliwatts, command: command)
        }
        // rigctl reads the mW with sscanf("%u"), so "-5" wraps; rig_mW2power
        // refuses 0 before any backend (src/rig.c:7545).
        let mw = UInt32(truncatingIfNeeded: milliwatts)
        guard mw != 0 else { return .error(.invalidParam, command: command) }
        let hz = Double(frequency)
        let outcome: HamlibPowerConversion.Outcome
        switch model.backend {
        case .generic, .k3:
            outcome = HamlibPowerConversion.genericMW2power(mw, frequency: hz, mode: mode, model: model)
        case .icom:
            outcome = HamlibPowerConversion.icomMW2power(mw)
        case .newcat:
            let watts = HamlibPowerConversion.newcatFullScaleWatts(rigID: try await newcatRigID())
            outcome = HamlibPowerConversion.scaledMW2power(mw, fullScaleMilliwatts: watts * 1000)
        case .k4:
            outcome = HamlibPowerConversion.k4MW2power(mw, maxMilliwatts: try await k4MaxMilliwatts())
        case .ft817:
            outcome = HamlibPowerConversion.scaledMW2power(mw, fullScaleMilliwatts: 6000)
        case .ftx1:
            return try await catalogMilliwattsToPower(milliwatts, command: command)
        }
        return response(outcome, command: command)
    }

    private func response(_ outcome: HamlibPowerConversion.Outcome, command: RigctldCommand) -> RigctldResponse {
        switch outcome {
        case .value(let text):
            return RigctldResponse(value: text, command: command)
        case .code(HamlibPowerConversion.truncated):
            return RigctldResponse(positiveTruncationFor: command)
        case .code:
            return .error(.invalidParam, command: command)
        }
    }

    private func newcatRigID() async throws -> Int? {
        try await (rigController.rawProtocol as? YaesuCATProtocol)?.newcatRigID()
    }

    private func k4MaxMilliwatts() async throws -> Int {
        let watts = try await rigController.dynamicPowerScaleWatts() ?? 10
        return Int((watts * 1000).rounded())
    }

    /// The FTX-1 head scale (`ftx1_power2mW`, ftx1_audio.c:1612-1631), or the
    /// catalog `maxPower` for a radio without a Hamlib model.
    private func catalogPowerToMilliwatts(_ power: Double, command: RigctldCommand) async throws -> RigctldResponse {
        // With no FTX-1 head it is ENAVAIL (Hamlib a0dc55d87): the scale call
        // throws unsupportedOperation.
        if let scale = try await rigController.dynamicPowerScaleWatts() {
            return RigctldResponse(value: String(Int(power * scale * 1000 + 0.5)), command: command)
        }
        let caps = await rigController.capabilities
        return RigctldResponse(value: String(Int(power * Double(caps.maxPower)) * 1000), command: command)
    }

    /// `ftx1_mW2power` (ftx1_audio.c:1634-1653) caps at 1; the catalog
    /// fallback clamps to 0...1.
    private func catalogMilliwattsToPower(_ milliwatts: Int, command: RigctldCommand) async throws -> RigctldResponse {
        guard milliwatts != 0 else { return .error(.invalidParam, command: command) }
        if let scale = try await rigController.dynamicPowerScaleWatts() {
            let fraction = min(Double(milliwatts) / 1000 / scale, 1)
            return RigctldResponse(value: String(format: "%.6f", fraction), command: command)
        }
        let caps = await rigController.capabilities
        let normalized = Double(milliwatts) / 1000.0 / Double(caps.maxPower)
        return RigctldResponse(value: String(format: "%.6f", min(max(normalized, 0.0), 1.0)), command: command)
    }
}
