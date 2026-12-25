import Foundation

// Dummy radio: VFO operations, function toggles, secondary levels, RIT/XIT, DSP, level controls and power state.

extension DummyCATProtocol {

    // MARK: - VFO operations

    public func performVFOOperation(_ op: VFOOperation) async throws {
        try requireConnected()
        // The dummy "performs" any op by mutating the in-memory
        // state where it makes sense. Real-radio surface tests
        // are in the per-vendor protocol test files; this just
        // proves the trait wires up.
        switch op {
        case .copyVFO:
            // Active VFO → other VFO.
            let other: VFO = (currentVFO == .a) ? .b : .a
            frequencyByVFO[other] = frequencyByVFO[currentVFO]
            modeByVFO[other] = modeByVFO[currentVFO]
        case .exchange:
            let aFreq = frequencyByVFO[.a]
            let bFreq = frequencyByVFO[.b]
            frequencyByVFO[.a] = bFreq
            frequencyByVFO[.b] = aFreq
        case .toggle:
            currentVFO = try Self.toggledVFO(from: currentVFO)  // DummyCATProtocol+VFOToggle
        default:
            break  // no-op for ops the dummy doesn't model
        }
    }

    // MARK: - Function toggles

    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        try requireConnected()
        functionState[function] = enabled
    }

    public func getFunction(_ function: RigFunction) async throws -> Bool {
        try requireConnected()
        return functionState[function] ?? false
    }

    // MARK: - Secondary levels (v1.1)

    public func setMicGain(_ level: Int) async throws {
        try requireConnected()
        secondaryLevels["micgain"] = level
    }
    public func getMicGain() async throws -> Int {
        try requireConnected()
        return secondaryLevels["micgain"] ?? 0
    }

    public func setCompressorLevel(_ level: Int) async throws {
        try requireConnected()
        secondaryLevels["comp"] = level
    }
    public func getCompressorLevel() async throws -> Int {
        try requireConnected()
        return secondaryLevels["comp"] ?? 0
    }

    public func setMonitorGain(_ level: Int) async throws {
        try requireConnected()
        secondaryLevels["monitor"] = level
    }
    public func getMonitorGain() async throws -> Int {
        try requireConnected()
        return secondaryLevels["monitor"] ?? 0
    }

    public func setVOXGain(_ level: Int) async throws {
        try requireConnected()
        secondaryLevels["voxgain"] = level
    }
    public func getVOXGain() async throws -> Int {
        try requireConnected()
        return secondaryLevels["voxgain"] ?? 0
    }

    public func setVOXDelay(_ level: Int) async throws {
        try requireConnected()
        secondaryLevels["voxdelay"] = level
    }
    public func getVOXDelay() async throws -> Int {
        try requireConnected()
        return secondaryLevels["voxdelay"] ?? 0
    }

    public func setIFShift(_ level: Int) async throws {
        try requireConnected()
        try requireIFShift()
        secondaryLevels["ifshift"] = level
    }
    public func getIFShift() async throws -> Int {
        try requireConnected()
        try requireIFShift()
        return secondaryLevels["ifshift"] ?? 50  // 50 = centre
    }
    private func requireIFShift() throws {
        guard capabilities.supportsIFShift else {
            throw RigError.unsupportedOperation("IF shift not supported")
        }
    }

    // MARK: - RIT / XIT

    public func setRIT(_ state: RITXITState) async throws {
        try requireConnected()
        ritState = state
    }

    public func getRIT() async throws -> RITXITState {
        try requireConnected()
        return ritState
    }

    public func setXIT(_ state: RITXITState) async throws {
        try requireConnected()
        xitState = state
    }

    public func getXIT() async throws -> RITXITState {
        try requireConnected()
        return xitState
    }

    // MARK: - DSP

    public func setAGC(_ speed: AGCSpeed) async throws {
        try requireConnected()
        agcSpeed = speed
    }

    public func getAGC() async throws -> AGCSpeed {
        try requireConnected()
        return agcSpeed
    }

    public func setNoiseBlanker(_ config: NoiseBlanker) async throws {
        try requireConnected()
        noiseBlanker = config
    }

    public func getNoiseBlanker() async throws -> NoiseBlanker {
        try requireConnected()
        return noiseBlanker
    }

    public func setNoiseReduction(_ config: NoiseReduction) async throws {
        try requireConnected()
        noiseReduction = config
    }

    public func getNoiseReduction() async throws -> NoiseReduction {
        try requireConnected()
        return noiseReduction
    }

    public func setIFFilter(_ filter: IFFilter) async throws {
        try requireConnected()
        ifFilter = filter
    }

    public func getIFFilter() async throws -> IFFilter {
        try requireConnected()
        return ifFilter
    }

    // MARK: - Level controls

    public func setAFGain(_ level: Int) async throws {
        try requireConnected()
        afGain = clamp(level)
    }

    public func getAFGain() async throws -> Int {
        try requireConnected()
        return afGain
    }

    public func setRFGain(_ level: Int) async throws {
        try requireConnected()
        rfGain = clamp(level)
    }

    public func getRFGain() async throws -> Int {
        try requireConnected()
        return rfGain
    }

    public func setSquelch(_ level: Int) async throws {
        try requireConnected()
        squelch = clamp(level)
    }

    public func getSquelch() async throws -> Int {
        try requireConnected()
        return squelch
    }

    public func setPreamp(_ level: Int) async throws {
        try requireConnected()
        preamp = max(0, min(level, 2))
    }

    public func getPreamp() async throws -> Int {
        try requireConnected()
        return preamp
    }

    public func setAttenuator(_ dB: Int) async throws {
        try requireConnected()
        attenuator = max(0, dB)
    }

    public func getAttenuator() async throws -> Int {
        try requireConnected()
        return attenuator
    }

    // MARK: - Power state

    public func setPowerState(_ on: Bool) async throws {
        // Power-state changes are always allowed — they're meta to the
        // radio's CAT loop, not part of normal operation.
        powerState = on
    }

    public func getPowerState() async throws -> Bool {
        powerState
    }
}
