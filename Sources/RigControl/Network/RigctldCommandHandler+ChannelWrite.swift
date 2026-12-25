import Foundation

// MARK: - rigctld `H` (set_channel)
//
// rigctl_parse.c:1159 `rigctl_prepare_channel` reads one value per field the
// channel's chan_list row declares (`Mem caps:`), in a fixed order, from the
// lines that follow `H <channel>`; rig.c then calls `rig_set_channel`
// (mem.c:684), which for almost every radio is `generic_restore_channel`
// (mem.c:525) behind a `set_mem`.
//
// Divergences, each deliberate:
// - A row with no declared fields (e.g. the IC-7600's) makes Hamlib fall back
//   to "every field" and write zeros, including 0 to every level, mute the
//   radio and reset its split. That is refused with RPRT -11 here.
// - Levels are never written (the body has none, so Hamlib would write 0),
//   and repeater offset, tuning step, CTCSS and DCS have no setter here.
// - `set_split_vfo` is only sent when the row declares SPLIT.
// - Hamlib's `tx_vfo` and `bank_num` caps do not appear in any backend's
//   chan_list, so they are not read.
// - The emulation is refused with RPRT -9 while the transmitter is keyed
//   (``RigController/lastKnownPTT``): it retunes the radio part-way through a
//   transmission. If the frequency write fails, the channel is not stored
//   (no `VFO_TO_MEM`) and that failure is answered; Hamlib ignores every
//   step's result and answers RPRT 0 (`generic_restore_channel`, mem.c:525),
//   which would store whatever the VFO held. Pre-v1.5.0 review I4, owner
//   decision 2026-12-07.
// - Backends with their own `set_channel` (`Can set Channel: Y`) go through `SupportsNativeChannelWrite`
//   (every ported backend) and answer RPRT -11 where that is not ported yet.

extension RigctldCommandHandler {

    /// One value line of `H`'s body, in the order Hamlib reads them.
    enum ChannelBodyField: CaseIterable {
        case bank, antenna, frequency, mode, width, txFrequency, txMode, txWidth, split
        case shift, offset, step, rit, xit, functions, ctcssTone, ctcssSql, dcsCode, dcsSql
        case scanGroup, flags, name

        /// The `Mem caps:` word that enables the field (dumpcaps.c:1426).
        var capWord: String {
            switch self {
            case .bank: return "BANK"
            case .antenna: return "ANT"
            case .frequency: return "FREQ"
            case .mode: return "MODE"
            case .width: return "WIDTH"
            case .txFrequency: return "TXFREQ"
            case .txMode: return "TXMODE"
            case .txWidth: return "TXWIDTH"
            case .split: return "SPLIT"
            case .shift: return "RPTRSHIFT"
            case .offset: return "RPTROFS"
            case .step: return "TS"
            case .rit: return "RIT"
            case .xit: return "XIT"
            case .functions: return "FUNC"
            case .ctcssTone: return "TONE"
            case .ctcssSql: return "CTCSS"
            case .dcsCode: return "DCSCODE"
            case .dcsSql: return "DCSSQL"
            case .scanGroup: return "SCANGRP"
            case .flags: return "FLAG"
            case .name: return "NAME"
            }
        }

        /// The prompt rigctld writes before reading the field, in extended
        /// mode only (rigctl_parse.c:1273-1502 at 814b01163).
        var prompt: String {
            switch self {
            case .bank: return "Bank Num: "
            case .antenna: return "ant: "
            case .frequency: return "Frequency: "
            case .mode: return "mode (FM,LSB,etc...): "
            case .width: return "width: "
            case .txFrequency: return "tx freq: "
            case .txMode: return "tx mode (FM,LSB,etc...): "
            case .txWidth: return "tx width: "
            case .split: return "split (0,1): "
            case .shift: return "rptr shift (+-0): "
            case .offset: return "rptr offset: "
            case .step: return "tuning step: "
            case .rit: return "rit (Hz,0=off): "
            case .xit: return "xit (Hz,0=off): "
            case .functions: return "funcs: "
            case .ctcssTone: return "ctcss tone freq in tenth of Hz (0=off): "
            case .ctcssSql: return "ctcss sql freq in tenth of Hz (0=off): "
            case .dcsCode: return "dcs code: "
            case .dcsSql: return "dcs sql: "
            case .scanGroup: return "scan group: "
            case .flags: return "flags: "
            case .name: return "channel desc: "
            }
        }

        /// How rigctld's `scanfc` reads the field (rigctl_parse.c:1236-1505 at ba5c3640c).
        enum Scan: Equatable {
            /// `%d` / `%ld`.
            case integer
            /// `%lx`.
            case hex
            /// `%<width>s`; `scan_protocol_freq` reads `%127s`.
            case string(width: Int)
        }

        /// The conversion rigctld uses for this field.
        var scan: Scan {
            switch self {
            case .frequency, .txFrequency: return .string(width: 127)
            case .mode, .txMode: return .string(width: 10)
            case .shift: return .string(width: 12)
            case .name: return .string(width: 29)
            case .functions: return .hex
            default: return .integer
            }
        }

        /// Whether `token` scans as this field's value (`CHECK_PREPARED_ARG`).
        func accepts(_ token: String) -> Bool {
            RigctldCommandHandler.parseChannelBody([self], [token]) != nil
        }
    }

    /// The body fields Hamlib would read for `target`, or nil when it would
    /// answer RPRT -2 (`RIG_ECONF`): a VFO name, or a channel outside the chan_list.
    func channelBodyFields(target: String) -> [ChannelBodyField]? {
        guard let first = target.first, first.isASCII, first.isNumber,
              let number = Int(target.prefix(while: { $0.isASCII && $0.isNumber })),
              let row = HamlibChannelManifest.entries[rigController.radio.fullName]?
                  .first(where: { number >= $0.first && number <= $0.last }) else { return nil }
        return ChannelBodyField.allCases.filter { row.caps.contains($0.capWord) }
    }

    /// `H <channel>` plus its body lines (rigctl_parse.c:4964).
    func setChannel(target: String, body: [String], command: RigctldCommand) async throws -> RigctldResponse {
        guard let fields = channelBodyFields(target: target) else { return .error(.invalidConfig, command: command) }
        let number = Int(target.prefix(while: { $0.isASCII && $0.isNumber })) ?? 0

        // rig_set_channel calls the backend's own set_channel first (mem.c:706).
        if HamlibMemoryManifest.entries[rigController.radio.fullName]?.callbacks.contains(.setChannel) ?? false {
            guard let native = await rigController.rawProtocol as? any SupportsNativeChannelWrite,
                  await native.implementsNativeChannelWrite else {
                return .error(.notSupported, command: command)
            }
            guard body.count == fields.count, let values = Self.parseChannelBody(fields, body) else {
                return .error(.invalidParam, command: command)
            }
            var channel = NativeChannel(number: number, frequency: Double(values.frequency ?? 0), mode: values.mode ?? "")
            channel.shift = values.shift == "+" || values.shift == "-" ? values.shift ?? "None" : "None"
            channel.rit = values.rit ?? 0
            channel.xit = values.xit ?? 0
            channel.ctcssTone = values.ctcssTone ?? 0
            channel.ctcssSquelch = values.ctcssSquelch ?? 0
            channel.width = values.width ?? 0
            channel.antenna = values.antenna ?? 0
            channel.split = values.split ?? false
            channel.txFrequency = Double(values.txFrequency ?? 0)
            channel.txMode = values.txMode ?? ""
            channel.offset = values.offset ?? 0
            channel.tuningStep = values.step ?? 0
            channel.dcsCode = values.dcsCode ?? 0
            channel.dcsSquelch = values.dcsSquelch ?? 0
            channel.scanGroup = values.scanGroup ?? 0
            channel.bank = values.bank ?? 0
            channel.skip = (values.flags ?? 0) & 1 != 0  // RIG_CHFLAG_SKIP
            channel.dataFlag = (values.flags ?? 0) & 2 != 0  // RIG_CHFLAG_DATA
            channel.txWidth = values.txWidth ?? 0
            channel.name = values.name ?? ""
            if let mask = values.functions {
                channel.functions = HamlibChannelNames.functions.filter { mask & (1 << UInt64($0.bit)) != 0 }.map(\.name)
            }
            do {
                try await native.writeNativeChannel(channel)
            } catch let refusal as NativeChannelError {
                return .error(refusal == .notImplemented ? .notImplemented : .invalidConfig, command: command)
            }
            return .ok(command: command)
        }
        guard !fields.isEmpty else { return .error(.notSupported, command: command) }  // see header
        let canSelect = await rigController.canSelectMemoryChannel
        guard canSelect else { return .error(.notSupported, command: command) }  // mem.c:724

        let byVFOSwitch = await rigController.rawProtocol is IcomCIVProtocol
        let byVFOOp = await rigController.capabilities.supportedVFOOperations.contains(.vfoToMemory)
        guard byVFOSwitch || byVFOOp else { return .error(.vfoNotTargetable, command: command) }

        guard body.count == fields.count, let values = Self.parseChannelBody(fields, body) else {
            return .error(.invalidParam, command: command)
        }

        guard await !rigController.lastKnownPTT else { return .error(.rejected, command: command) }

        let previousVFO = try? await rigController.currentVFO()
        var previousChannel: Int?
        let canRead = await rigController.canReadSelectedMemoryChannel
        if canRead { previousChannel = try? await rigController.selectedMemoryChannel() }

        var failure: Error?
        var frequencyFailure: RigctldResponse?
        do {
            try await rigController.selectMemoryChannel(number)
            frequencyFailure = await restoreChannel(values)
            if frequencyFailure == nil, !byVFOSwitch { try await rigController.performVFOOperation(.vfoToMemory) }
        } catch {
            failure = error
        }
        if let previousChannel { try? await rigController.selectMemoryChannel(previousChannel) }  // mem.c:775
        if byVFOSwitch, let previousVFO { try? await rigController.selectVFO(previousVFO) }
        if let failure { throw failure }
        if let frequencyFailure { return .error(frequencyFailure.returnCode, command: command) }
        return .ok(command: command)
    }

    /// The typed values of an `H` body.
    struct ChannelValues {
        var antenna: Int?
        var frequency: UInt64?
        var mode: String?
        var width: Int?
        var txFrequency: UInt64?
        var txMode: String?
        var txWidth: Int?
        var split: Bool?
        var shift: String?
        var rit: Int?
        var xit: Int?
        var functions: UInt64?
        var ctcssTone: Int?
        var ctcssSquelch: Int?
        var bank: Int?
        var offset: Int?
        var step: Int?
        var dcsCode: Int?
        var dcsSquelch: Int?
        var scanGroup: Int?
        var flags: Int?
        var name: String?
    }

    /// `CHECK_PREPARED_ARG` for every field: any value that does not scan is -RIG_EINVAL.
    static func parseChannelBody(_ fields: [ChannelBodyField], _ body: [String]) -> ChannelValues? {
        var values = ChannelValues()
        for (field, token) in zip(fields, body) {
            let integer = Int(token)
            switch field {
            case .frequency:
                guard let hz = RigctldDecimal.parseFrequency(token) else { return nil }
                values.frequency = hz
            case .txFrequency:
                guard let hz = RigctldDecimal.parseFrequency(token) else { return nil }
                values.txFrequency = hz
            case .mode: values.mode = token
            case .txMode: values.txMode = token
            case .shift: values.shift = token
            case .name: values.name = token
            case .functions:
                guard let mask = UInt64(token, radix: 16) else { return nil }
                values.functions = mask
            default:
                guard let integer else { return nil }
                switch field {
                case .antenna: values.antenna = integer
                case .width: values.width = integer
                case .txWidth: values.txWidth = integer
                case .split: values.split = integer != 0
                case .rit: values.rit = integer
                case .xit: values.xit = integer
                case .ctcssTone: values.ctcssTone = integer
                case .ctcssSql: values.ctcssSquelch = integer
                case .bank: values.bank = integer
                case .offset: values.offset = integer
                case .step: values.step = integer
                case .dcsCode: values.dcsCode = integer
                case .dcsSql: values.dcsSquelch = integer
                case .scanGroup: values.scanGroup = integer
                case .flags: values.flags = integer
                default: break
                }
            }
        }
        return values
    }

    /// `generic_restore_channel` (mem.c:525) over the fields the body carried.
    /// Every other step's failure is ignored, as Hamlib ignores them; a failed
    /// frequency write stops the restore and is returned, so the channel is
    /// not stored with the wrong frequency.
    ///
    /// - Returns: The failed frequency write's response, or `nil`.
    func restoreChannel(_ values: ChannelValues) async -> RigctldResponse? {
        if let hz = values.frequency {
            let response = await handleNested(.setFrequency(hz: hz))
            if response.returnCode != .ok { return response }
        }
        if let mode = values.mode { _ = await handleNested(.setMode(mode: mode, passband: values.width)) }
        if let split = values.split { _ = await handleNested(.setSplitVFO(enabled: split, txVFO: nil)) }
        if values.split == true {
            if let hz = values.txFrequency { _ = await handleNested(.setSplitFrequency(hz: hz)) }
            if let mode = values.txMode { _ = await handleNested(.setSplitMode(mode: mode, passband: values.txWidth)) }
        }
        if let antenna = values.antenna { _ = await handleNested(.setAntenna(antenna: antenna, option: nil)) }
        if let rit = values.rit { _ = await handleNested(.setRIT(hz: rit)) }
        if let xit = values.xit { _ = await handleNested(.setXIT(hz: xit)) }
        if let mask = values.functions {
            let settable = await hamlibFunctionMasks().set
            for (bit, name) in HamlibChannelNames.functions where settable & (1 << UInt64(bit)) != 0 {
                _ = await handleNested(.setFunc(name: name, enabled: mask & (1 << UInt64(bit)) != 0))
            }
        }
        return nil
    }
}
