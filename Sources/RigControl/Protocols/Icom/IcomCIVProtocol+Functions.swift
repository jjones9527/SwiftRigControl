import Foundation

// MARK: - Function toggles (v1.1 parity)
//
// CI-V command map, cross-checked against Hamlib
// `rigs/icom/icom.c::icom_set_func` (lines 7056-7355) and
// `icom_defs.h` (S_FUNC_* constants):
//
//   0x16 sub-cmd family (C_CTL_FUNC):
//     0x32 — S_FUNC_APF    audio peak filter
//     0x41 — S_FUNC_ANF    auto notch filter
//     0x42 — S_FUNC_TONE   CTCSS tone encode
//     0x43 — S_FUNC_TSQL   CTCSS tone squelch
//     0x44 — S_FUNC_COMP   speech compressor
//     0x45 — S_FUNC_MON    sidetone monitor
//     0x46 — S_FUNC_VOX    voice-operated TX
//     0x48 — S_FUNC_MN     manual notch
//     0x4A — S_FUNC_AFC    auto frequency control
//     0x4C — S_FUNC_VSC    voice squelch control
//     0x50 — S_FUNC_DIAL_LK lock
//     0x5A — S_MEM_SATMODE satellite mode (not the IC-910H)
//     0x59 — S_MEM_DUALMODE dual watch (IC-9100/9700/ID-5100)
//
//   0x1A 0x07 — S_MEM_SATMODE910, satellite mode on the IC-910H.
//   0x1A 0x08 — S_MEM_BANDSCOPE, simple band scope on the IC-910H
//     (ic910.c:137-170).
//   0x07 0xC0 / 0xC1 / 0xC2 — dual watch off / on / read on the other
//     dual-receiver radios (S_DUAL_OFF / S_DUAL_ON / S_DUAL).
//
//   0x1C 0x01 — antenna tuner enable (data byte 0x00/0x01;
//     0x02 starts a tune cycle — that's `VFOOperation.tune`).
//
//   0x1A 0x05 <menu> — CI-V transceive, a menu item whose number differs
//     by model (the RIG_FUNC_TRANSCEIVE rows of each backend's extcmds).
//
//   0x27 0x10 — spectrum scope on/off (data is status, not
//     0x00/0x01).
//
// Per-radio support is gated by `capabilities.supportedFunctions`
// — RigController checks it before calling, so this code assumes
// the function is valid for the radio.

extension IcomCIVProtocol {

    /// Radios whose CI-V protocol reports the receiver overflow indicator.
    var supportsOverflowStatus: Bool {
        [.ic705, .ic7300, .ic7300mk2, .ic7610, .ic7760, .ic905, .ic9700, .icr8600].contains(radioModel)
    }

    func overflowStatus() async throws -> Bool {
        guard supportsOverflowStatus else { throw RigError.unsupportedOperation("Overflow status is not supported") }
        return try await withCATTransaction {
            // The IC-R8600 uses 18; transceivers use 07.
            let command: [UInt8] = [0x15, radioModel == .icr8600 ? 0x18 : 0x07]
            try await sendFrame(CIVFrame(to: civAddress, command: command))
            let response = try await receiveFrame()
            guard response.command == command, response.data.count == 1,
                  let value = response.data.first, value <= 1 else { throw RigError.invalidResponse }
            return value == 1
        }
    }

    /// The `1A 05` menu number of the CI-V transceive switch, from the
    /// `RIG_FUNC_TRANSCEIVE` row of each Hamlib backend's `extcmds`
    /// (`ic7300.c:153,170`, `ic705.c:159`, `ic7610.c:137`, `ic7760.c:109`,
    /// `ic785x.c:127`, `ic905.c:157`, `ic9700.c:145`, `icr8600.c:92`).
    private var civTransceiveMenuNumber: [UInt8]? {
        switch radioModel {
        case .ic705: return [0x01, 0x31]
        case .ic7300: return [0x00, 0x71]
        case .ic7300mk2: return [0x00, 0x89]
        case .ic7610: return [0x01, 0x12]
        case .ic7760: return [0x01, 0x50]
        case .ic7850, .ic7851: return [0x01, 0x55]
        case .ic905: return [0x01, 0x42]
        case .ic9700: return [0x01, 0x27]
        case .icr8600: return [0x00, 0x92]
        default: return nil
        }
    }

    /// Hamlib DSQL is a three-state digital-mode squelch, distinct from CSQL (DCS).
    var supportsDigitalSquelchMode: Bool {
        [.icr6, .icr30, .icr8600, .id31, .id51, .id52, .id52Plus, .id4100, .id5100].contains(radioModel)
    }

    func setDigitalSquelchMode(_ value: Int) async throws {
        guard supportsDigitalSquelchMode else { throw RigError.unsupportedOperation("DSQL is not supported by this radio") }
        guard (0...2).contains(value) else { throw RigError.invalidParameter("DSQL must be 0, 1 or 2") }
        try await withCATTransaction {
            try await sendFrame(CIVFrame(to: civAddress, command: [0x16, 0x5B], data: [UInt8(value)]))
            guard try await receiveFrame().isAck else { throw RigError.commandFailed("DSQL rejected") }
        }
    }

    func digitalSquelchMode() async throws -> Int {
        guard supportsDigitalSquelchMode else { throw RigError.unsupportedOperation("DSQL is not supported by this radio") }
        return try await withCATTransaction {
            try await sendFrame(CIVFrame(to: civAddress, command: [0x16, 0x5B], data: []))
            let response = try await receiveFrame()
            let bytes = response.command + response.data
            guard bytes.count == 3, Array(bytes.prefix(2)) == [0x16, 0x5B], bytes[2] <= 2 else { throw RigError.invalidResponse }
            return Int(bytes[2])
        }
    }

    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        try await withCATTransaction {
            try await setFunctionInTransaction(function, enabled: enabled)
        }
    }

    func setFunctionInTransaction(_ function: RigFunction, enabled: Bool) async throws {
        let payload = UInt8(enabled ? 0x01 : 0x00)
        let (command, data) = try icomWireCommand(for: function, write: true, payload: payload)
        let frame = CIVFrame(to: civAddress, command: command, data: data)
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed(
                "Radio rejected setFunction '\(function.rawValue)'"
            )
        }
        // As icom_set_func caches it (icom.c:7561-7580).
        if function == .satelliteMode { noteSatelliteMode(enabled) }
    }

    public func getFunction(_ function: RigFunction) async throws -> Bool {
        try await withCATTransaction {
            try await getFunctionInTransaction(function)
        }
    }

    func getFunctionInTransaction(_ function: RigFunction) async throws -> Bool {
        let value = try await readFunctionInTransaction(function)
        // As icom_get_func caches it (icom.c:7832-7856).
        if function == .satelliteMode { noteSatelliteMode(value) }
        return value
    }

    private func readFunctionInTransaction(_ function: RigFunction) async throws -> Bool {
        let (command, _) = try icomWireCommand(for: function, write: false, payload: nil)
        let frame = CIVFrame(to: civAddress, command: command, data: [])
        try await sendFrame(frame)
        let response = try await receiveFrame()
        // Response echoes the command bytes followed by the data
        // byte. For 0x16 family the data byte is at index 2 of
        // the combined command+data payload.
        let combined = response.command + response.data
        if function == .dcsSquelch || function == .advancedInterceptionPoint || function == .rttyFilter
            || function == .vfoSync || (function == .scope && radioModel == .ic910h) {
            guard combined.count == 3, Array(combined.prefix(2)) == command,
                  combined[2] == 0 || combined[2] == 1 else { throw RigError.invalidResponse }
            return combined[2] == 1
        }
        if function == .civTransceive {
            guard combined.count == command.count + 1, Array(combined.prefix(command.count)) == command,
                  let value = combined.last, value <= 1 else { throw RigError.invalidResponse }
            return value == 1
        }
        // icom_get_func (icom.c:7738) takes only the command echoed back with
        // one status byte. Through v1.4.1 any reply was read by its last
        // byte, so a bare ACK (FB) or a reply for another command read as on.
        guard combined.count == command.count + 1, Array(combined.prefix(command.count)) == command,
              let last = combined.last else {
            throw RigError.invalidResponse
        }
        return last != 0x00
    }

    /// Returns the (command, data) pair for the wire frame.
    /// `write == true` includes the on/off payload; `write ==
    /// false` returns the command bytes only, suitable for a
    /// query.
    private func icomWireCommand(
        for function: RigFunction,
        write: Bool,
        payload: UInt8?
    ) throws -> (command: [UInt8], data: [UInt8]) {
        let payloadBytes: [UInt8] = write && payload != nil ? [payload!] : []

        switch function {
        case .compressor:
            return ([0x16, 0x44], payloadBytes)
        case .vox:
            return ([0x16, 0x46], payloadBytes)
        case .ctcssTone:
            return ([0x16, 0x42], payloadBytes)
        case .ctcssSquelch:
            return ([0x16, 0x43], payloadBytes)
        case .dcsSquelch:
            return ([0x16, 0x4B], payloadBytes)
        case .advancedInterceptionPoint:
            // Hamlib calls the IC-R8600's IP+ control AIP.
            guard radioModel == .icr8600 else { throw RigError.unsupportedOperation("AIP is not supported by this radio") }
            return ([0x1A, 0x07], payloadBytes)
        case .lock:
            return ([0x16, 0x50], payloadBytes)
        case .tuner:
            // 0x1C 0x01 — same command as VFOOperation.tune but
            // with 0x00/0x01 data byte (enable/disable) rather
            // than 0x02 (start tune cycle).
            return ([0x1C, 0x01], payloadBytes)
        case .autoNotch:
            return ([0x16, 0x41], payloadBytes)
        case .manualNotch:
            return ([0x16, 0x48], payloadBytes)
        case .rttyFilter:
            guard capabilities.supportedFunctions.contains(.rttyFilter) else {
                throw RigError.unsupportedOperation("RTTY filter is not supported by this radio")
            }
            return ([0x16, 0x49], payloadBytes)
        case .monitor:
            return ([0x16, 0x45], payloadBytes)
        case .autoFrequencyControl:
            return ([0x16, 0x4A], payloadBytes)
        case .satelliteMode:
            // icom.c:7312-7323: the IC-910H uses 1A 07, the rest 16 5A.
            if radioModel == .ic910h {
                return ([0x1A, 0x07], payloadBytes)
            }
            return ([0x16, 0x5A], payloadBytes)
        case .dualWatch:
            // icom.c:7290-7303: 16 59 on the IC-9100/9700/ID-5100; every
            // other radio uses 07 C1 (on) / 07 C0 (off), read with 07 C2.
            // Through v1.3.1 all radios got 16 59.
            switch radioModel {
            case .ic9100, .ic9700, .id5100:
                return ([0x16, 0x59], payloadBytes)
            default:
                guard write else { return ([0x07, 0xC2], []) }
                return ([0x07, payload == 0x01 ? 0xC1 : 0xC0], [])
            }
        case .audioPeakFilter:
            return ([0x16, 0x32], payloadBytes)
        case .voiceSquelch:
            // Hamlib RIG_FUNC_VSC is S_FUNC_VSC 0x4C (icom_defs.h:334).
            // Through v1.3.1 this sent 0x4D.
            return ([0x16, 0x4C], payloadBytes)
        case .scope:
            // The IC-910H has a simple band scope on 1A 08 (ic910.c:142).
            if radioModel == .ic910h {
                return ([0x1A, 0x08], payloadBytes)
            }
            return ([0x27, 0x10], payloadBytes)
        case .vfoSync:
            // Hamlib S_FUNC_SYNC 0x5E (icom_defs.h:348); IC-7610 / IC-7760 only.
            guard capabilities.supportedFunctions.contains(.vfoSync) else {
                throw RigError.unsupportedOperation("SYNC is not supported by this radio")
            }
            return ([0x16, 0x5E], payloadBytes)
        case .civTransceive:
            guard let menu = civTransceiveMenuNumber else {
                throw RigError.unsupportedOperation("CI-V transceive is not supported by this radio")
            }
            return ([0x1A, 0x05] + menu, payloadBytes)
        case .scanResume:
            // RIG_FUNC_RESUME uses dedicated sub-commands rather
            // than an on/off payload: 0x0E 0xD3 (on) / 0x0E 0xD0
            // (off). Special-cased here so callers see a uniform
            // setFunction API.
            //
            // It cannot be read. Both bytes are set commands: through
            // v1.7.0 a read sent 0E D3, turning scan resume on (bench
            // IC-7100, `h currVFO`, 2026-12-25). Hamlib sets it only
            // (icom_set_func, icom.c:7445-7449 at ba5c3640c); icom_get_func
            // has no case for it and returns -RIG_EINVAL before any I/O
            // (icom.c:7807-7810), and rig_get_func refuses it first where
            // has_get_func omits it (settings.c:607; ic7100.c:242-243).
            guard write else {
                throw RigError.unsupportedOperation("Scan resume (0E D3/D0) can be set but not read")
            }
            return ([0x0E, payload == 0x01 ? 0xD3 : 0xD0], [])
        case .automaticRepeaterOffset, .reverseSplit, .mute, .beatCancel, .beatCancel2, .noiseBlanker2, .diversity:
            // No Icom CI-V equivalent. Surface this as an
            // explicit unsupported even when the caller has set
            // the capability flag — the protocol is the
            // authoritative source on what wire commands exist.
            throw RigError.unsupportedOperation(
                "Function '\(function.rawValue)' has no Icom CI-V equivalent"
            )
        }
    }
}

// Scan resume is set-only (see icomWireCommand), so the rigctld bridge
// leaves it out of has_get_func and `h` does not read it. Hamlib's
// has_get_func omits it on the IC-7100, IC-910H, IC-9100 and IC-F8101
// (ic7100.c:242, ic910.c:223, ic9100.c:139, icf8101.c:436 at ba5c3640c).
// The IC-746, IC-746PRO and IC-R8600 declare it readable (IC746_FUNC_ALL,
// ic746.c:55; icr8600.c:40) though icom_get_func cannot read it, so their
// mask keeps it, as rigctld's dump_state would; a read is still refused here.
extension IcomCIVProtocol: WriteOnlyFunctions {
    nonisolated var writeOnlyFunctions: Set<RigFunction> {
        [.ic746, .ic746pro, .icr8600].contains(radioModel) ? [] : [.scanResume]
    }
}
