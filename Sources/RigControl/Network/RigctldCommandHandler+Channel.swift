import Foundation

// MARK: - rigctld `h` (get_channel)
//
// Hamlib builds `rig_get_channel` for almost every radio out of other calls
// (mem.c:828 `rig_get_channel`, mem.c:355 `generic_save_channel`) and
// rigctl_parse.c:4970 prints the result with `dump_chan` (rigctl_parse.c:5053).
// This file ports that emulation on top of the bridge's own getters.
//
// Divergences, each because this library has no equivalent call:
// - There is no "memory VFO", so Hamlib's `rig_set_vfo(RIG_VFO_MEM)` route is
//   only taken on Icom, where `08 <ch>` already puts the radio in memory
//   mode. Other radios use the `TO_VFO` route when `.memoryToVFO` is declared,
//   and answer RPRT -12 (RIG_ENTARGET) otherwise, as Hamlib does with neither.
// - Repeater offset, tuning step, CTCSS and DCS are read through the
//   receiver-setting getters where the radio has them; elsewhere they stay 0.
// - Emulating a channel read selects the memory (and, off Icom, copies it into
//   the operating VFO), so it is refused with RPRT -9 while the transmitter
//   is keyed (``RigController/lastKnownPTT``): the radio would transmit on the
//   memory's frequency. Hamlib does not check (pre-v1.5.0 review I4, owner
//   decision 2026-12-07). Reading `currVFO` and read-only requests still work.
// - Backends that implement `get_channel` themselves (Hamlib `Can get
//   Channel: Y`, e.g. IC-7400, IC-746PRO, PiHPSDR) answer RPRT -11 until their
//   content read is ported.

extension RigctldCommandHandler {

    /// One channel's fields, as `dump_chan` prints them.
    struct ChannelSnapshot {
        var number = 0
        var name = ""
        var offset = 0
        var step = 0
        var dcsCode = 0
        var dcsSquelch = 0
        var vfo = ""
        var antenna = 0
        var split = false
        var freq: UInt64 = 0
        var mode = ""
        var width = 0
        var txFreq: UInt64 = 0
        var txMode = ""
        var txWidth = 0
        var shift = "None"
        var rit = 0
        var xit = 0
        var functions: Set<Int> = []
        var ctcssTone = 0
        var ctcssSquelch = 0
        var levels: [Int: Double] = [:]
        /// Levels `dump_chan` lists: those the radio can set or get (rigctl_parse.c:5148).
        var levelBits: Set<Int> = []
    }

    /// `h <channel|VFO> <read_only>` (rigctl_parse.c:4970).
    func getChannel(target: String, readOnly: Int, command: RigctldCommand) async throws -> RigctldResponse {
        var snapshot = ChannelSnapshot()
        let isMemory: Bool
        if let first = target.first, first.isASCII, first.isNumber {
            guard let number = Int(target.prefix(while: { $0.isASCII && $0.isNumber })) else {
                return .error(.invalidParam, command: command)
            }
            snapshot.number = number
            snapshot.vfo = "MEM"
            isMemory = true
        } else {
            guard Self.channelVFONames.contains(target) else { return .error(.invalidParam, command: command) }
            snapshot.vfo = target
            isMemory = target == "MEM"
        }

        let masks = await hamlibLevelMasks()
        snapshot.levelBits = Set((0..<64).filter { (masks.get | masks.set) & (1 << UInt64($0)) != 0 })

        let name = rigController.radio.fullName
        // rig_get_channel calls the backend's own get_channel first (mem.c:851).
        if HamlibMemoryManifest.entries[name]?.callbacks.contains(.getChannel) ?? false {
            guard let native = await rigController.rawProtocol as? any SupportsNativeChannelRead else {
                return .error(.notSupported, command: command)
            }
            // newcat_get_channel reads, then answers RIG_ENIMPL for read_only = 0
            // (newcat.c:8110); fail before the I/O instead.
            let refusesWrite = await native.refusesWritableChannelRead
            guard readOnly != 0 || !refusesWrite else { return .error(.notImplemented, command: command) }
            let channel: NativeChannel
            do {
                channel = try await native.readNativeChannel(snapshot.number, isMemory: isMemory)
            } catch let refusal as NativeChannelError {
                return .error(refusal == .notImplemented ? .notImplemented : .invalidConfig, command: command)
            }
            snapshot.number = channel.number
            snapshot.vfo = channel.vfoName ?? (channel.isMemory ? "MEM" : "currVFO")
            snapshot.name = channel.name
            snapshot.antenna = channel.antenna
            for (bit, name) in HamlibChannelNames.levels {
                if let value = channel.levels[name] { snapshot.levels[bit] = value }
            }
            snapshot.split = channel.split
            snapshot.txFreq = UInt64(max(channel.txFrequency, 0))
            snapshot.txMode = channel.txMode
            snapshot.offset = channel.offset
            snapshot.step = channel.tuningStep
            snapshot.dcsCode = channel.dcsCode
            snapshot.dcsSquelch = channel.dcsSquelch
            snapshot.functions = Set(HamlibChannelNames.functions.filter { channel.functions.contains($0.name) }.map(\.bit))
            snapshot.freq = UInt64(max(channel.frequency, 0))
            snapshot.mode = channel.mode
            snapshot.width = channel.width
            snapshot.shift = channel.shift
            snapshot.rit = channel.rit
            snapshot.xit = channel.xit
            snapshot.ctcssTone = channel.ctcssTone
            snapshot.ctcssSquelch = channel.ctcssSquelch
            return Self.dumpChannel(snapshot)
        }

        let current = target == "currVFO"
        let fields = ChannelFields(ranges: HamlibChannelManifest.entries[name] ?? [], channel: isMemory ? snapshot.number : nil)
        if current {
            try await saveChannel(&snapshot, fields: fields)
            return Self.dumpChannel(snapshot)
        }

        // mem.c:869: every emulation of a memory channel needs set_mem.
        let canSelect = await rigController.canSelectMemoryChannel
        if isMemory, !canSelect { return .error(.notSupported, command: command) }

        let isIcom = await rigController.rawProtocol is IcomCIVProtocol
        let byVFOSwitch = !isMemory || isIcom
        let byVFOOp = await rigController.capabilities.supportedVFOOperations.contains(.memoryToVFO)
        guard byVFOSwitch || byVFOOp else { return .error(.vfoNotTargetable, command: command) }

        // mem.c:892: read-only returns the channel as asked, with nothing read.
        guard readOnly == 0 else { return Self.dumpChannel(snapshot) }
        guard await !rigController.lastKnownPTT else { return .error(.rejected, command: command) }

        let previousVFO = try? await rigController.currentVFO()
        var previousChannel: Int?
        let canRead = await rigController.canReadSelectedMemoryChannel
        if isMemory, canRead {
            previousChannel = try? await rigController.selectedMemoryChannel()
        }
        if !isMemory, byVFOSwitch, let wanted = try? parseVFO(target), wanted != previousVFO {
            try await rigController.selectVFO(wanted)
        }
        var failure: Error?
        do {
            if isMemory { try await rigController.selectMemoryChannel(snapshot.number) }
            if !byVFOSwitch { try await rigController.performVFOOperation(.memoryToVFO) }
            try await saveChannel(&snapshot, fields: fields)
        } catch {
            failure = error
        }
        // mem.c:921: put the memory number and the VFO back, ignoring failures.
        if let previousChannel { try? await rigController.selectMemoryChannel(previousChannel) }
        if byVFOSwitch, let previousVFO { try? await rigController.selectVFO(previousVFO) }
        if let failure { throw failure }
        return Self.dumpChannel(snapshot)
    }

    /// Which fields to read: the chan_list row's caps, or every field when the
    /// channel is outside the list or the row declares none (mem.c:381).
    struct ChannelFields {
        let all: Bool
        let words: Set<String>

        init(ranges: [HamlibChannelManifest.Range], channel: Int?) {
            let row = channel.flatMap { number in ranges.first { number >= $0.first && number <= $0.last } }
            words = row?.caps ?? []
            all = words.isEmpty
        }

        func has(_ word: String) -> Bool { all || words.contains(word) }
    }

    /// `generic_save_channel` (mem.c:355): read the current VFO into `snapshot`.
    func saveChannel(_ snapshot: inout ChannelSnapshot, fields: ChannelFields) async throws {
        if fields.has("FREQ") {
            let response = await handleNested(.getFrequency)
            guard response.returnCode == .ok, let text = response.data.first, let freq = UInt64(text) else {
                throw RigError.unsupportedOperation("Frequency is not readable")
            }
            snapshot.freq = freq
        }
        if fields.all, let vfo = try? await rigController.currentVFO() { snapshot.vfo = vfo.rigctldName }

        if fields.has("MODE") || fields.has("WIDTH") {
            let response = await handleNested(.getMode)
            if response.returnCode == .ok, response.data.count >= 2 {
                snapshot.mode = response.data[0]
                snapshot.width = Int(response.data[1]) ?? 0
            }
        }
        if fields.has("SPLIT") {
            let response = await handleNested(.getSplitVFO)
            snapshot.split = response.returnCode == .ok && response.data.first == "1"
        }
        if snapshot.split {
            if fields.has("TXFREQ") {
                let response = await handleNested(.getSplitFrequency)
                if response.returnCode == .ok, let text = response.data.first { snapshot.txFreq = UInt64(text) ?? 0 }
            }
            if fields.has("TXMODE") || fields.has("TXWIDTH") {
                let response = await handleNested(.getSplitMode)
                if response.returnCode == .ok, response.data.count >= 2 {
                    snapshot.txMode = response.data[0]
                    snapshot.txWidth = Int(response.data[1]) ?? 0
                }
            }
        } else {
            // mem.c:429: without split the transmit side mirrors the receive side.
            snapshot.txFreq = snapshot.freq
            snapshot.txMode = snapshot.mode
            snapshot.txWidth = snapshot.width
        }
        if fields.has("RPTRSHIFT"),
           let value = try? await rigController.receiverSetting(.repeaterShift, vfo: await currentReceiverVFO()) {
            snapshot.shift = value == 0 ? "None" : value < 0 ? "-" : "+"
        }
        if fields.has("RPTROFS") { snapshot.offset = await channelSetting(.repeaterOffset) ?? 0 }
        if fields.has("ANT") {
            let response = await handleNested(.getAntenna(antenna: 0))
            if response.returnCode == .ok, let text = response.data.first { snapshot.antenna = Int(text) ?? 0 }
        }
        if fields.has("TS") { snapshot.step = await channelSetting(.tuningStep) ?? 0 }
        if fields.has("RIT") { snapshot.rit = Int(await handleNested(.getRIT).data.first ?? "") ?? 0 }
        if fields.has("XIT") { snapshot.xit = Int(await handleNested(.getXIT).data.first ?? "") ?? 0 }

        if fields.has("LEVEL") {
            let readable = await servedHamlibLevelMasks().get
            for (bit, name) in HamlibChannelNames.levels where Self.isSettableLevel(name) && readable & (1 << UInt64(bit)) != 0 {
                let response = await handleNested(.getLevel(name: name))
                if response.returnCode == .ok, let value = response.data.first.flatMap(RigctldDecimal.parseDouble) {
                    snapshot.levels[bit] = value
                }
            }
        }
        if fields.has("FUNC") {
            let readable = await hamlibFunctionMasks().get
            for (bit, name) in HamlibChannelNames.functions where readable & (1 << UInt64(bit)) != 0 {
                let response = await handleNested(.getFunc(name: name))
                if response.returnCode == .ok, response.data.first == "1" { snapshot.functions.insert(bit) }
            }
        }
        // mem.c:488-506, in Hamlib's order; a failed read leaves the field 0.
        if fields.has("TONE") { snapshot.ctcssTone = await channelSetting(.ctcssTone) ?? 0 }
        if fields.has("CTCSS") { snapshot.ctcssSquelch = await channelSetting(.ctcssSquelch) ?? 0 }
        if fields.has("DCSCODE") { snapshot.dcsCode = await channelSetting(.dcsCode) ?? 0 }
        if fields.has("DCSSQL") { snapshot.dcsSquelch = await channelSetting(.dcsSquelch) ?? 0 }
    }

    /// A receiver setting of the current VFO for `generic_save_channel`, which
    /// ignores each read's status (mem.c:434-506): `nil` when it fails.
    private func channelSetting(_ setting: ReceiverSetting) async -> Int? {
        try? await rigController.receiverSetting(setting, vfo: await currentReceiverVFO())
    }

    /// `dump_chan` (rigctl_parse.c:5053).
    static func dumpChannel(_ chan: ChannelSnapshot) -> RigctldResponse {
        let freq = { (hz: Int) in protocolFrequency(Double(hz)) }
        var lines = [
            "Channel: \(chan.number), Name: '\(chan.name)'",
            "VFO: \(chan.vfo), Antenna: \(chan.antenna), Split: \(chan.split ? "ON" : "OFF")",
            "Freq:   \(freq(Int(chan.freq)))\tMode:   \(chan.mode)\tWidth:   \(freq(chan.width))",
            "txFreq: \(freq(Int(chan.txFreq)))\ttxMode: \(chan.txMode)\ttxWidth: \(freq(chan.txWidth))",
            "Shift: \(chan.shift), Offset: \(chan.offset > 0 ? "+" : "")\(freq(chan.offset)), Step: \(freq(chan.step)), "
                + "RIT: \(chan.rit > 0 ? "+" : "")\(freq(chan.rit)), XIT: \(chan.xit > 0 ? "+" : "")\(freq(chan.xit))",
            "CTCSS: \(chan.ctcssTone / 10).\(chan.ctcssTone % 10)Hz, CTCSSsql: \(chan.ctcssSquelch / 10).\(chan.ctcssSquelch % 10)Hz, DCS: \(chan.dcsCode / 10).\(chan.dcsCode % 10), DCSsql: \(chan.dcsSquelch / 10).\(chan.dcsSquelch % 10)",
        ]
        lines.append("Functions: " + HamlibChannelNames.functions
            .filter { chan.functions.contains($0.bit) }.map { $0.name + " " }.joined())
        lines.append("Levels:" + HamlibChannelNames.levels
            .filter { isSettableLevel($0.name) && chan.levelBits.contains($0.bit) }
            .enumerated().map { index, level in
                let value = chan.levels[level.bit] ?? 0
                let text = floatLevels.contains(level.name)
                    ? String(format: "%g", 100 * value) + "%"
                    : String(Int(value))
                return (index == 0 ? "" : ",\t") + " \(level.name): \(text)"
            }.joined())
        return RigctldResponse(data: lines)
    }

    /// `format_protocol_freq` (rigctl_parse.c:725).
    static func protocolFrequency(_ hz: Double) -> String {
        let magnitude = abs(hz)
        if magnitude >= 1e9 { return String(format: "%.10f GHz", hz / 1e9) }
        if magnitude >= 1e6 { return String(format: "%.7f MHz", hz / 1e6) }
        if magnitude >= 1e3 { return String(format: "%.4f kHz", hz / 1e3) }
        return String(format: "%.1f Hz", hz)
    }

    /// `RIG_LEVEL_SET`: everything except the read-only meters (rig.h:1194).
    static func isSettableLevel(_ name: String) -> Bool {
        !["SWR", "ALC", "STRENGTH", "RAWSTR", "COMP_METER", "VD_METER", "ID_METER", "TEMP_METER",
          "RFPOWER_METER", "RFPOWER_METER_WATTS"].contains(name)
    }

    /// `RIG_LEVEL_FLOAT_LIST` (rig.h:1192), printed as a percentage.
    static let floatLevels: Set<String> = [
        "AF", "RF", "SQL", "APF", "NR", "PBT_IN", "PBT_OUT", "RFPOWER", "MICGAIN", "COMP", "BAL",
        "VOXGAIN", "ANTIVOX", "NOTCHF_RAW", "MONITOR_GAIN", "NB", "SPECTRUM_REF", "USB_AF",
        "USB_AF_INPUT", "AGC_TIME",
    ]

    /// Names `rig_parse_vfo` accepts (misc.c:614).
    static let channelVFONames: Set<String> = [
        "VFOA", "VFOB", "VFOC", "currVFO", "MEM", "VFO", "TX", "RX", "Main", "MainA", "MainB", "MainC",
        "Sub", "SubA", "SubB", "SubC", "otherVFO", "AllVFOs", "1",
    ]
}
