import Foundation

// MARK: - Function toggles (v1.1 parity)
//
// Yaesu newcat command map, cross-checked against Hamlib
// `rigs/yaesu/newcat.c::newcat_set_func` (lines 5992-6420):
//
//   "PR0" + 0/1     compressor (FT-991/FT-710/FTDX use PR0; older "PR")
//   "VX" + 0/1      VOX
//   "CT0" + 0/2     CTCSS tone (data 2 = encode-only)
//   "CT0" + 0/1     CTCSS squelch (data 1 = encode+decode)
//   "LK" + 0/1      lock (some models use 0/4 for lock-on)
//   "AC00" + 0/1    tuner enable
//   "BC0" + 0/1     auto notch
//   "BP00" + 0/1    manual notch
//   "ML0" + 000/001 monitor
//   "NB0" + 0/2     noise blanker 2
//   "CO" frame     audio peak filter (model-specific framing)
//
//   "FR0" + 0/1     FTX-1 dual watch (0 = dual receive, i.e. on)
//
// Yaesu does NOT expose AFC, SATMODE, MUTE, REV, BC, DUAL_WATCH (except FTX-1),
// SCOPE, RESUME, DIVERSITY via newcat — those throw .
// unsupportedOperation here.

extension YaesuCATProtocol {

    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        try await withCATTransaction {
            try await setFunctionInTransaction(function, enabled: enabled)
        }
    }

    func setFunctionInTransaction(_ function: RigFunction, enabled: Bool) async throws {
        if receiverSettingsModel == .ftx1, function == .ctcssTone || function == .ctcssSquelch || function == .dcsSquelch {
            try await setFTX1ToneFunction(function, enabled: enabled)
            return
        }
        let command = try yaesuCommand(for: function, set: true, enabled: enabled)
        // Verified with ID; — or, for the AC tuner command, drained
        // through it (see YaesuCATProtocol+SetCommand.swift).
        // Hamlib treats a question-mark response to CO as rejection, not busy.
        try await sendSetCommand(command, retry: function != .audioPeakFilter || receiverSettingsModel == .ftx1)
    }

    public func getFunction(_ function: RigFunction) async throws -> Bool {
        try await withCATTransaction {
            try await getFunctionInTransaction(function)
        }
    }

    func getFunctionInTransaction(_ function: RigFunction) async throws -> Bool {
        if function == .ctcssTone || function == .ctcssSquelch || function == .dcsSquelch {
            let mode = try await readCTCSSMode()
            // newcat_get_func: TONE is CT0 2 and TSQL CT0 1 (newcat.c:6859);
            // the FTX-1 uses 1 = encode, 2 = tone squelch (ftx1_func.c).
            if function == .dcsSquelch { return mode == 3 }
            if receiverSettingsModel == .ftx1 {
                return function == .ctcssTone ? mode == 1 || mode == 2 : mode == 2
            }
            return mode == (function == .ctcssTone ? 2 : 1)
        }
        let prefix = try yaesuCommand(for: function, set: false, enabled: false)
        try await sendCommand(prefix)
        let response = try await receiveResponse()
        if function == .dualWatch {
            guard response == "FR00" || response == "FR01" else { throw RigError.invalidResponse }
            return response == "FR00"
        }
        if function == .noiseBlanker2 {
            guard response == prefix + "0" || response == prefix + "1" || response == prefix + "2" else {
                throw RigError.invalidResponse
            }
            return response == prefix + "2"
        }
        if function == .audioPeakFilter {
            let onValue = try apfOnValue()
            let offResponse = prefix + String(repeating: "0", count: onValue.count)
            guard response == offResponse || response == prefix + onValue else {
                throw RigError.invalidResponse
            }
            return response == prefix + onValue
        }
        // Yaesu responses echo the prefix and trail a status
        // digit. The exact format varies (some commands return
        // multi-char payloads); we treat any non-zero last
        // digit as "on" — consistent with what `newcat_get_func`
        // does internally.
        guard let lastDigit = response.last else {
            throw RigError.invalidResponse
        }
        // LK4 is "unlocked" on the FTDX-1200/3000/5000/101; Hamlib reads
        // 0 or 4 as off (newcat_get_func RIG_FUNC_LOCK, newcat.c:6834).
        if function == .lock {
            return lastDigit != "0" && String(lastDigit) != quirks.lockOffCode
        }
        return lastDigit != "0"
    }

    /// The `CT0` mode digit.
    private func readCTCSSMode() async throws -> Int {
        try await sendCommand("CT0")
        let response = try await receiveResponse()
        guard response.hasPrefix("CT0"), response.count == 4, let mode = response.last?.wholeNumberValue,
              mode <= 3 else { throw RigError.invalidResponse }
        return mode
    }

    /// FTX-1 TONE/TSQL read-modify-write (Hamlib 49d0aeb
    /// ftx1_next_ctcss_mode, ftx1_func.c:185): TONE on keeps tone squelch
    /// and otherwise selects encode (1); TONE off clears encode or tone
    /// squelch; TSQL on selects 2; TSQL off drops back to encode. Nothing
    /// is sent when the mode would not change.
    private func setFTX1ToneFunction(_ function: RigFunction, enabled: Bool) async throws {
        let current = try await readCTCSSMode()
        var next = current
        if function == .ctcssTone {
            if enabled, current != 1, current != 2 { next = 1 }
            if !enabled, current == 1 || current == 2 { next = 0 }
        } else if function == .ctcssSquelch {
            if enabled, current != 2 { next = 2 }
            if !enabled, current == 2 { next = 1 }
        } else {
            if enabled { next = 3 }
            else if current == 3 { next = 0 }
        }
        if next != current { try await sendSetCommand("CT0\(next)") }
    }

    /// Main receiver framing from Hamlib newcat.c at 49d0aeb.
    private func apfOnValue() throws -> String {
        switch receiverSettingsModel {
        case .ft991, .ft991a, .ft710, .ft891, .ftdx10, .ftdx101d, .ftdx101mp, .ftx1:
            return "0001"
        case .ft2000, .ftdx3000, .ftdx1200, .ftdx5000:
            return "02"
        default:
            throw RigError.unsupportedOperation("APF is not implemented for this Yaesu model")
        }
    }

    private func yaesuCommand(
        for function: RigFunction,
        set: Bool,
        enabled: Bool
    ) throws -> String {
        let digit = enabled ? "1" : "0"

        switch function {
        case .compressor:
            // PR0n or PRn by model (newcat.c:6354-6366).
            let prefix = quirks.compressorHasReceiverDigit ? "PR0" : "PR"
            return set ? "\(prefix)\(digit)" : prefix
        case .vox:
            return set ? "VX\(digit)" : "VX"
        case .ctcssTone:
            // CT0 + 2/0 (2 = encode-only).
            let tonePayload = enabled ? "2" : "0"
            return set ? "CT0\(tonePayload)" : "CT0"
        case .ctcssSquelch:
            // CT0 + 1/0 (1 = encode+decode).
            return set ? "CT0\(digit)" : "CT0"
        case .dcsSquelch:
            return set ? "CT0\(enabled ? "3" : "0")" : "CT0"
        case .lock:
            // LK7 / LK4 on the FTDX-1200/3000/5000/101 (newcat.c:6227-6243).
            return set ? "LK\(enabled ? quirks.lockOnCode : quirks.lockOffCode)" : "LK"
        case .tuner:
            return set ? "AC00\(digit)" : "AC00"
        case .autoNotch:
            return set ? "BC0\(digit)" : "BC0"
        case .manualNotch:
            // BP00 + 3 digits (newcat.c:6148, "BP00%03d"). Through v1.3.1
            // this sent BP001, two digits short.
            return set ? "BP0000\(digit)" : "BP00"
        case .monitor:
            // ML0 + 3 digits (newcat.c:6254). Pre-v1.2.20 code sent
            // ML01 / ML00, two digits short.
            return set ? "ML000\(digit)" : "ML0"
        case .noiseBlanker2:
            let nbPayload = enabled ? "2" : "0"
            return set ? "NB0\(nbPayload)" : "NB0"
        case .audioPeakFilter:
            let onValue = try apfOnValue()
            let prefix = onValue.count == 4 ? "CO02" : "CO00"
            return set ? prefix + (enabled ? onValue : String(repeating: "0", count: onValue.count)) : prefix
        case .vfoSync:
            // newcat.c `SY0;` / `SY1;`, read `SY;`; FTDX-101D/MP only.
            guard receiverSettingsModel == .ftdx101d || receiverSettingsModel == .ftdx101mp else {
                throw RigError.unsupportedOperation("SYNC is not supported by this radio")
            }
            return set ? "SY\(digit)" : "SY"
        case .dualWatch where receiverSettingsModel == .ftx1:
            // FTX-1 `FR00;` dual receive (on), `FR01;` single (off), read
            // `FR;` (ftx1_vfo.c:386-440, ftx1_func.c:295).
            return set ? "FR0\(enabled ? "0" : "1")" : "FR"
        case .advancedInterceptionPoint, .automaticRepeaterOffset, .satelliteMode, .autoFrequencyControl, .beatCancel, .beatCancel2,
             .dualWatch, .voiceSquelch,
             .reverseSplit, .mute, .diversity, .scope, .scanResume, .rttyFilter, .civTransceive:
            throw RigError.unsupportedOperation(
                "Function '\(function.rawValue)' has no Yaesu newcat equivalent"
            )
        }
    }
}
