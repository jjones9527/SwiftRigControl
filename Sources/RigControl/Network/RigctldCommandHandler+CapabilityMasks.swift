import Foundation

// MARK: - dump_state function and level masks
//
// netrigctl copies these masks into the client's rig caps, and Hamlib's
// rig_set_func / rig_get_level refuse anything outside them before
// sending (rig_has_set_func / rig_has_get_level). The previous fixed
// masks (functions 0x1000, levels 0xffffffff) blocked every function but
// the tuner and advertised levels we cannot serve. Each bit below is set
// only when the bridge handles the token and the radio's protocol or
// capabilities provide it. Bit positions: Hamlib rig.h RIG_FUNC_* and
// RIG_LEVEL_* (CONSTANT_64BIT_FLAG(n)).

extension RigctldCommandHandler {

    /// `has_get_func` and `has_set_func`. Most backends read every
    /// function they set; write-only functions (binary Yaesu CAT) are left
    /// out of the get mask, as Hamlib's has_get_func is narrower there.
    func hamlibFunctionMasks() async -> (get: UInt64, set: UInt64) {
        let proto = await rigController.rawProtocol
        let caps = await rigController.capabilities
        var bits: [Int] = caps.supportedFunctions.compactMap(Self.hamlibFunctionBit)
        if proto is KenwoodProtocol, ["Kenwood TS-570D", "Kenwood TS-570S"].contains(await rigController.radioName) { bits.append(0) }
        if let radio = proto as? IcomCIVProtocol, await radio.supportsDigitalSquelchMode { bits.append(39) }
        if proto is any SupportsNoiseBlanker { bits.append(1) }      // NB
        if let radio = proto as? TenTecOrionProtocol, radio.radioModel != .eagle,
           await rigController.readableHamlibLevels.contains(.noiseReduction) { bits.append(1) }
        if await rigController.radioName == "Ten-Tec Eagle" { bits.append(9) }
        if proto is any SupportsNoiseReduction { bits.append(9) }    // NR
        if let radio = proto as? TenTecLegacyProtocol, radio.supportsLocalTuningStep { bits.append(9) }
        if proto is TenTecLegacyProtocol, await rigController.radioName == "Ten-Tec Jupiter (TT-538)" { bits += [1, 9] }
        if caps.supportsCWKeyer, proto is any SupportsCWKeyer { bits += [6, 7] } // SBKIN, FBKIN
        if let kenwood = proto as? KenwoodProtocol, kenwood.levelProfile.tunerForm == .powerSDR {
            bits.append(20)                                          // SQL (ZZSO)
        }
        if caps.supportsRIT { bits.append(24) }                      // RIT
        if caps.supportsXIT { bits.append(31) }                      // XIT
        if let kenwood = proto as? KenwoodProtocol, case .switchOnly = kenwood.clarifierStyle {
            bits += [24, 31]                                         // RT/XT switches only
        }
        let writeOnly = Set(((proto as? any WriteOnlyFunctions)?.writeOnlyFunctions ?? []).compactMap(Self.hamlibFunctionBit))
        let mask = { (bits: [Int]) in bits.reduce(UInt64(0)) { $0 | (UInt64(1) << UInt64($1)) } }
        var readOnly: [Int] = []
        if let radio = proto as? IcomCIVProtocol, await radio.supportsOverflowStatus { readOnly.append(47) }
        return (get: mask(bits.filter { !writeOnly.contains($0) } + readOnly), set: mask(bits))
    }

    /// `has_get_level` and `has_set_level`, as dump_state prints them.
    ///
    /// A catalog radio with a Hamlib model reports its backend's masks
    /// (`HamlibLevelManifest.masks`), including levels the bridge does not
    /// serve, as rigctld would, less the levels the manifest generator
    /// excludes for that radio (the QCX/QDX's TS-480 VOXDELAY, SLOPE_LOW,
    /// SLOPE_HIGH, BKIN_DLYMS and METER). Other radios (the dummy radio,
    /// custom definitions) report what the bridge serves.
    func hamlibLevelMasks() async -> (get: UInt64, set: UInt64) {
        if let declared = Self.hamlibDeclaredLevelMasks[rigController.radio.fullName] { return declared }
        return await servedHamlibLevelMasks()
    }

    /// The levels the bridge serves for this radio (handled token and a
    /// protocol or capability that provides it), limited to what the
    /// model's Hamlib backend declares. `h` reads only these.
    func servedHamlibLevelMasks() async -> (get: UInt64, set: UInt64) {
        let proto = await rigController.rawProtocol
        let caps = await rigController.capabilities
        // Read/write levels, gated by the protocol trait that serves them.
        var readWrite: [Int] = []
        if proto is any SupportsPreamp { readWrite.append(0) }               // PREAMP
        if proto is any SupportsAttenuator { readWrite.append(1) }           // ATT
        if proto is any SupportsVOXDelay { readWrite.append(2) }             // VOXDELAY
        if proto is any SupportsAFGain { readWrite.append(3) }               // AF
        if proto is any SupportsRFGain { readWrite.append(4) }               // RF
        if proto is any SupportsSquelch { readWrite.append(5) }              // SQL
        if proto is any SupportsIFShift, caps.supportsIFShift { readWrite.append(6) } // IF
        if proto is any SupportsNoiseReductionLevel || proto is any SupportsNoiseReduction {
            readWrite.append(8)                                              // NR
        }
        if caps.supportsCWKeyer, proto is any SupportsCWKeyer { readWrite += [11, 14] } // CWPITCH, KEYSPD
        if caps.powerControl, proto is any SupportsPower { readWrite.append(12) } // RFPOWER
        if proto is any SupportsMicGain { readWrite.append(13) }             // MICGAIN
        if proto is any SupportsCompressorLevel { readWrite.append(16) }     // COMP
        if proto is any SupportsAGC { readWrite.append(17) }                 // AGC
        if proto is any SupportsVOXGain { readWrite.append(21) }             // VOXGAIN
        if proto is any SupportsMonitorGain { readWrite.append(37) }         // MONITOR_GAIN
        if proto is any SupportsNoiseBlanker { readWrite.append(38) }        // NB
        // Read-only meters.
        var readOnly: [Int] = []
        if caps.supportsSignalStrength { readOnly += [26, 30] }              // RAWSTR, STRENGTH
        if caps.supportsSWRMeter { readOnly.append(28) }                     // SWR
        if caps.supportsALCMeter { readOnly.append(29) }                     // ALC
        if caps.supportsRFPowerMeter {                                       // RFPOWER_METER(_WATTS)
            // The FT-817 and FT-857 declare only the watts level (`ft817.c:337`, `ft857.c:288`).
            readOnly += proto is YaesuPortableCAT ? [39] : [32, 39]
        }
        if caps.supportsCompMeter { readOnly.append(33) }                    // COMP_METER
        if caps.supportsVoltageMeter { readOnly.append(34) }                 // VD_METER
        if caps.supportsCurrentMeter { readOnly.append(35) }                 // ID_METER
        if let metered = proto as? any SupportsMeterSourcedLevels {
            let bits = ["SQL": 5, "CWPITCH": 11, "RFPOWER": 12, "MICGAIN": 13, "COMP": 16, "TEMP_METER": 48]
            readOnly += await metered.meterSourcedLevelNames().compactMap { bits[$0] }
        }
        // Hamlib-unit levels the model declares and the family encodes.
        readOnly += await rigController.readableHamlibLevels.map(\.hamlibBit)
        let settable = await rigController.writableHamlibLevels.map(\.hamlibBit)
        let mask = { (bits: [Int]) in bits.reduce(UInt64(0)) { $0 | (UInt64(1) << UInt64($1)) } }
        // Never advertise what the model's Hamlib backend does not declare
        // (RigctldCommandHandler+DeclaredLevels).
        let declared = Self.hamlibDeclaredLevelMasks[rigController.radio.fullName] ?? (get: ~0, set: ~0)
        return (get: mask(readWrite + readOnly) & declared.get, set: mask(readWrite + settable) & declared.set)
    }

    /// Hamlib RIG_FUNC_* bit for each bridged ``RigFunction`` (rig.h:1327-1378).
    static func hamlibFunctionBit(_ function: RigFunction) -> Int? {
        switch function {
        case .compressor: return 2
        case .vox: return 3
        case .ctcssTone: return 4
        case .ctcssSquelch: return 5
        case .dcsSquelch: return 33
        case .automaticRepeaterOffset: return 15
        case .advancedInterceptionPoint: return 10
        case .autoNotch: return 8
        case .audioPeakFilter: return 11
        case .monitor: return 12
        case .manualNotch: return 13
        case .lock: return 16
        case .mute: return 17
        case .rttyFilter: return 14
        case .voiceSquelch: return 18
        case .reverseSplit: return 19
        case .beatCancel: return 22
        case .beatCancel2: return 36
        case .autoFrequencyControl: return 25
        case .satelliteMode: return 26
        case .scope: return 27
        case .scanResume: return 28
        case .tuner: return 30
        case .noiseBlanker2: return 32
        case .dualWatch: return 37
        case .diversity: return 38
        case .vfoSync: return 48
        case .civTransceive: return 42
        }
    }
}
