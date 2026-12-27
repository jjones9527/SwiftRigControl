import Foundation

// MARK: - Memory channels: write, read, clear
//
// Through v1.4.1 every Icom wrote and read `1A 00` with a layout this library
// made up (channel, frequency, mode, filter, data, a 3-byte duplex, a 2-byte
// tone, a 10-byte name). It never matched a real radio: on the bench
// (2026-12-10) the IC-7600 refused the write, the IC-9700 NAKed the read and the
// IC-7100 did not answer it. `1A 00` layouts are model specific.
//
// Hamlib has no `get_channel` / `set_channel` for the IC-7100, IC-7600 or
// IC-9700 (8e7062d); `rig_get_channel` / `rig_set_channel` emulate them
// (`src/mem.c:690-930`) by selecting the channel with `set_mem` (`08 <ch>`,
// `icom.c:8608`) and reading or writing the frequency and mode, then putting
// the VFO and channel back. The building blocks are Hamlib's VFO operations
// (`icom_vfo_op`, `icom.c:8913-8925`): `09` VFO to memory (FROM_VFO), `0A`
// memory to VFO (TO_VFO), `0B` memory clear (MCL).
//
// Which radio takes which path:
//
// - IC-7600 and IC-7300MK2: write and read with `1A 00` in the layout of the
//   radio's CI-V manual (IC-7600 p. 159, IC-7300MK2 p. 17); see
//   `IcomMemoryContentLayout.swift` and `IcomCIVProtocol+MemoryContent.swift`.
//   The read does not disturb the radio and carries the name and tones (and
//   split on the IC-7300MK2).
// - Every other Icom with Hamlib FROM_VFO (``RigCapabilities/supportedVFOOperations``
//   contains `.vfoToMemory`) writes through the VFO:
//     08 <ch>   select the channel (the cursor VFO-to-memory writes to)
//     07        VFO mode
//     read the displayed VFO's frequency and mode
//     set the channel's frequency and mode on it (only what differs)
//     09        VFO to memory
//     put the frequency and mode back (only what changed)
//   Only frequency and mode are stored; a channel asking for more (name,
//   tones, offset, split, filter, ...) is refused before anything is sent.
// - Reads (every other Icom with memory channels):
//     08 <ch>, 08 (memory mode), read frequency and mode, 07 (VFO mode).
//   A blank channel answers the frequency read with `FF` (`icom.c:1809-1813`).
// - Clear (every Icom with Hamlib MCL): 08 <ch>, 08, 0B, 07. The IC-7600
//   manual clears in memory mode only ("Memory clearing", p. 103); Hamlib's
//   IC-746PRO clear is `08 <ch>` then `0B` (`ic746.c:1241`, `1256`).
//
// The channel goes out as two bytes of big-endian BCD, the form of the
// IC-7600 command table (`08 0001-0099`, p. 152) and of Hamlib's IC-746PRO
// (`to_bcd_be(chanbuf, ch, 4)`, `ic746.c:1108`).
//
// No Icom reports whether it is in VFO or memory mode, or which channel is
// selected, so neither can be put back: every write, read and clear ends in
// VFO mode with the channel cursor on the channel used. The displayed VFO's
// frequency and mode are restored after a write; when the mode had to change,
// it is restored the way `setMode` sets it (FIL1, or the selected band's filter
// on the IC-9700).

extension IcomCIVProtocol {

    /// Stores a configuration to a memory channel.
    ///
    /// The IC-7600 and IC-7300MK2 take the whole record (`1A 00`, in the
    /// layout of the radio's CI-V manual): frequency, mode, DATA, filter, tone
    /// or tone squelch, name, and on the IC-7300MK2 split with a transmit
    /// frequency. Other Icom radios store the frequency and mode through the
    /// VFO (`08`, `07`, `09`) and refuse channels that set any other field. The
    /// displayed VFO's frequency and mode are restored afterwards; the radio is
    /// left in VFO mode with the channel selected.
    ///
    /// ```swift
    /// let repeater = MemoryChannel(number: 12, frequency: 29_620_000, mode: .fm,
    ///                              name: "10m RPT", toneFrequency: 103.5)
    /// try await icom.setMemoryChannel(repeater)
    /// ```
    ///
    /// - Parameter channel: Memory channel configuration to store
    /// - Throws: `RigError.unsupportedOperation` if the radio cannot store the
    ///   channel or one of its fields, `RigError.invalidParameter` for a
    ///   channel number or field the radio cannot carry, `RigError.commandFailed`
    ///   if the radio rejects a step.
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        try await withCATTransaction {
            try await setMemoryChannelInTransaction(channel)
        }
    }

    func setMemoryChannelInTransaction(_ channel: MemoryChannel) async throws {
        try Self.requireEncodableChannel(channel.number)
        try channel.validate(for: capabilities)
        if let layout = IcomMemoryContentLayout.layout(for: radioModel) {
            try await writeMemoryContent(channel, layout: layout)
        } else {
            try await writeMemoryThroughVFO(channel)
        }
    }

    /// Reads a memory channel configuration from the radio.
    ///
    /// The IC-7600 and IC-7300MK2 read the record with `1A 00` and leave the
    /// radio as it was. Other Icom radios select the channel in memory mode,
    /// read its frequency and mode, and return to VFO mode with the channel
    /// selected.
    ///
    /// ```swift
    /// let channel = try await icom.getMemoryChannel(12)
    /// print(channel.frequency, channel.mode, channel.name ?? "")
    /// ```
    ///
    /// - Parameter number: Memory channel number to read (IC-7600 0...101,
    ///   IC-7300MK2 1...101; 100 and 101 are the scan edges P1 and P2)
    /// - Returns: Memory channel configuration
    /// - Throws: `RigError.commandFailed` if the channel is empty or the radio
    ///   rejects it, `RigError.unsupportedOperation` if the radio has no memory
    ///   channels reachable over CI-V, `RigError.invalidParameter` for a number
    ///   the channel field cannot carry, `RigError.invalidResponse` for a reply
    ///   that is not the requested channel's record.
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        try await withCATTransaction {
            try await getMemoryChannelInTransaction(number)
        }
    }

    func getMemoryChannelInTransaction(_ number: Int) async throws -> MemoryChannel {
        try Self.requireEncodableChannel(number)
        if let layout = IcomMemoryContentLayout.layout(for: radioModel) {
            return try await readMemoryContent(number, layout: layout)
        }
        return try await readMemoryInMemoryMode(number)
    }

    /// Clears (erases) a memory channel.
    ///
    /// Selects the channel, enters memory mode, sends `0B` (memory clear) and
    /// returns to VFO mode, which it also does when the clear is refused.
    ///
    /// - Parameter number: Memory channel number to clear
    /// - Throws: `RigError.unsupportedOperation` if the radio has no CI-V memory
    ///   clear, `RigError.invalidParameter` for a number the channel field cannot
    ///   carry, `RigError.commandFailed` if the radio rejects a step.
    public func clearMemoryChannel(_ number: Int) async throws {
        try await withCATTransaction {
            try await clearMemoryChannelInTransaction(number)
        }
    }

    func clearMemoryChannelInTransaction(_ number: Int) async throws {
        try Self.requireEncodableChannel(number)
        guard capabilities.supportedVFOOperations.contains(.memoryClear) else {
            throw RigError.unsupportedOperation("\(radioModel.rawValue) has no CI-V memory clear")
        }
        try await memoryStep([CIVFrame.Command.selectMemory], encodeChannelNumber(number),
                             "memory channel \(number)")
        try await memoryStep([CIVFrame.Command.selectMemory], [], "memory mode")
        do {
            try await memoryStep([CIVFrame.Command.memoryClear], [], "memory channel \(number) clear")
        } catch {
            try? await memoryStep([CIVFrame.Command.selectVFO], [], "VFO mode")
            throw error
        }
        try await memoryStep([CIVFrame.Command.selectVFO], [], "VFO mode")
    }

    // MARK: - Write through the VFO (09)

    private func writeMemoryThroughVFO(_ channel: MemoryChannel) async throws {
        guard capabilities.supportedVFOOperations.contains(.vfoToMemory) else {
            throw RigError.unsupportedOperation("\(radioModel.rawValue) has no CI-V memory write")
        }
        let extras = Self.fieldsBeyondFrequencyAndMode(channel)
        guard extras.isEmpty else {
            throw RigError.unsupportedOperation(
                "\(radioModel.rawValue) memory writes store only frequency and mode; "
                + "cannot store \(extras.joined(separator: ", "))")
        }
        let mode = try Self.memoryMode(channel)
        _ = try modeToIcomCode(mode)  // refuse an unrepresentable mode before any I/O

        try await memoryStep([CIVFrame.Command.selectMemory], encodeChannelNumber(channel.number),
                             "memory channel \(channel.number)")
        try await memoryStep([CIVFrame.Command.selectVFO], [], "VFO mode")
        let saved = try await readDisplayedVFO()
        let target = DisplayedVFO(hz: channel.frequency, mode: mode, selectedVFOCommands: saved.selectedVFOCommands)
        do {
            try await tuneDisplayedVFO(to: target, from: saved)
            try await memoryStep([CIVFrame.Command.memoryWrite], [], "memory channel \(channel.number) write")
        } catch {
            try? await tuneDisplayedVFO(to: saved, from: nil)
            throw error
        }
        try await tuneDisplayedVFO(to: saved, from: target)
    }

    /// The fields set on `channel` that the VFO-to-memory path cannot store.
    static func fieldsBeyondFrequencyAndMode(_ channel: MemoryChannel) -> [String] {
        var fields: [String] = []
        if let name = channel.name, !name.isEmpty { fields.append("name") }
        if channel.splitEnabled == true || channel.txFrequency != nil { fields.append("split") }
        if channel.toneFrequency != nil { fields.append("tone") }
        if channel.toneSqelchFrequency != nil { fields.append("tone squelch") }
        if channel.dcsCode != nil { fields.append("DCS code") }
        if channel.crossToneMode != nil { fields.append("cross tone") }
        if let offset = channel.duplexOffset, offset != 0 { fields.append("duplex offset") }
        if channel.skipScan == true { fields.append("scan skip") }
        if channel.lockout == true { fields.append("lockout") }
        if channel.filterSelection != nil { fields.append("filter") }
        if channel.powerLevel != nil { fields.append("power level") }
        return fields
    }

    /// The channel's mode with its `dataMode` flag folded in.
    static func memoryMode(_ channel: MemoryChannel) throws -> Mode {
        switch (channel.dataMode, channel.mode) {
        case (nil, let mode): return mode
        case (true?, .usb): return .dataUSB
        case (true?, .lsb): return .dataLSB
        case (true?, .fm): return .dataFM
        case (true?, .am): return .dataAM
        case (true?, .dataUSB), (true?, .dataLSB), (true?, .dataFM), (true?, .dataAM): return channel.mode
        case (false?, .dataUSB), (false?, .dataLSB), (false?, .dataFM), (false?, .dataAM):
            throw RigError.invalidParameter("dataMode false contradicts mode \(channel.mode)")
        case (false?, let mode): return mode
        case (true?, let mode):
            throw RigError.invalidParameter("Mode \(mode) has no DATA variant")
        }
    }

    // MARK: - Read in memory mode

    private func readMemoryInMemoryMode(_ number: Int) async throws -> MemoryChannel {
        guard try await getMemoryChannelCountInTransaction() > 0 else {
            throw RigError.unsupportedOperation("\(radioModel.rawValue) has no memory channels reachable over CI-V")
        }
        try await memoryStep([CIVFrame.Command.selectMemory], encodeChannelNumber(number), "memory channel \(number)")
        try await memoryStep([CIVFrame.Command.selectMemory], [], "memory mode")
        let channel: MemoryChannel
        do {
            let reading = try await readDisplayedFrequency()
            guard let hz = reading.hz else {
                throw RigError.commandFailed("Memory channel \(number) is empty")
            }
            let mode = try await readDisplayedMode(selectedVFOCommands: reading.selectedVFOCommands)
            channel = MemoryChannel(number: number, frequency: hz, mode: mode)
        } catch {
            try? await memoryStep([CIVFrame.Command.selectVFO], [], "VFO mode")
            throw error
        }
        try await memoryStep([CIVFrame.Command.selectVFO], [], "VFO mode")
        return channel
    }

    // MARK: - The displayed VFO

    /// Frequency and mode of whatever the radio is displaying, read and set
    /// without selecting a VFO first: `09` writes from it.
    struct DisplayedVFO: Equatable {
        var hz: UInt64
        var mode: Mode
        /// The IC-9700 answered `25 00`: use `25 00` / `26 00` (the selected
        /// band's selected VFO) rather than `03`-`06`, which act on the CI-V
        /// operating band (bench 2026-12-09).
        var selectedVFOCommands: Bool
    }

    private func readDisplayedVFO() async throws -> DisplayedVFO {
        let reading = try await readDisplayedFrequency()
        guard let hz = reading.hz else {
            throw RigError.commandFailed("Radio did not report the VFO frequency")
        }
        let mode = try await readDisplayedMode(selectedVFOCommands: reading.selectedVFOCommands)
        return DisplayedVFO(hz: hz, mode: mode, selectedVFOCommands: reading.selectedVFOCommands)
    }

    /// Sets `target` on the displayed VFO, skipping the parts equal to `current`.
    private func tuneDisplayedVFO(to target: DisplayedVFO, from current: DisplayedVFO?) async throws {
        if current?.mode != target.mode {
            if target.selectedVFOCommands {
                try await setSelectedBandMode(target.mode, number: 0x00)
            } else {
                try await setModeInTransaction(target.mode, vfo: .main, selectingVFO: false)
            }
        }
        if current?.hz != target.hz {
            if target.selectedVFOCommands {
                try await writeSelectedVFOFrequency(target.hz, number: 0x00)
            } else {
                let (command, data) = commandSet.setFrequencyCommand(frequency: target.hz)
                try await memoryStep(command, data, "frequency \(target.hz) Hz")
            }
        }
    }

    /// Reads the displayed frequency, or `nil` for a blank memory channel.
    private func readDisplayedFrequency() async throws -> (hz: UInt64?, selectedVFOCommands: Bool) {
        if commandSet.usesSelectedVFOFrequencyCommand {
            try await sendFrame(CIVFrame(to: civAddress, command: [CIVFrame.Command.targetableFrequency], data: [0x00]))
            let response = try await receiveFrame()
            if !response.isNak {
                guard response.command == [CIVFrame.Command.targetableFrequency], response.data.first == 0x00 else {
                    throw RigError.invalidResponse
                }
                if response.data == [0x00, 0xFF] { return (nil, true) }
                guard response.data.count == 6 else { throw RigError.invalidResponse }
                return (try BCDEncoding.decodeFrequency(Array(response.data.dropFirst())), true)
            }
        }
        let command = commandSet.readFrequencyCommand()
        try await sendFrame(CIVFrame(to: civAddress, command: command))
        let response = try await receiveFrame()
        // icom_get_freq (icom.c:1809-1813): `03 FF` is a blank memory channel.
        if response.isNak || (response.command == command && response.data == [0xFF]) {
            return (nil, false)
        }
        return (try commandSet.parseFrequencyResponse(response), false)
    }

    private func readDisplayedMode(selectedVFOCommands: Bool) async throws -> Mode {
        if selectedVFOCommands, let mode = try await getSelectedBandMode(number: 0x00) {
            return mode
        }
        return try await getModeInTransaction(vfo: .main, selectingVFO: false)
    }

    /// Sends one command and requires an ACK.
    private func memoryStep(_ command: [UInt8], _ data: [UInt8], _ what: String) async throws {
        try await sendFrame(CIVFrame(to: civAddress, command: command, data: data))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected \(what)")
        }
    }

    // MARK: - Channel count

    /// Gets the total number of memory channels supported by the radio.
    ///
    /// Returns model-specific channel counts. Actual channel numbering may start at 0 or 1
    /// depending on the radio model.
    ///
    /// - Returns: Number of memory channels
    /// - Throws: `RigError.unsupportedOperation` if memory not supported
    public func getMemoryChannelCount() async throws -> Int {
        try await withCATTransaction {
            try await getMemoryChannelCountInTransaction()
        }
    }

    func getMemoryChannelCountInTransaction() async throws -> Int {
        // Return model-specific channel count
        // Common values: 99 (most radios), 100 (IC-7600), 109 (IC-7100/9700)
        switch radioModel {
        case .ic7300, .ic705, .ic703:
            return 99
        case .xieguG90, .xieguX6100, .xieguX6200:
            return 99  // Xiegu radios use 1-99 memory channels
        case .ic7600:
            return 100
        case .ic7100, .ic9700:
            return 109  // Includes program scan edges and call channels
        case .ic905:
            return 109  // Similar to IC-9700
        case .ic9100, .ic7000:
            return 99
        case .ic7760, .ic7300mk2:
            return 99  // Same as IC-7610/IC-7300
        case .ic7610, .ic7700, .ic7410, .ic7400, .ic7200, .ic751, .ic735, .ic718:
            return 99
        case .ic7851, .ic7850, .ic7800:
            return 99
        case .ic756proIII, .ic756proII, .ic756pro, .ic756:
            return 99
        case .ic746pro, .ic746:
            return 99
        case .ic706mkiig, .ic706mkii, .ic706:
            return 99
        case .ic970, .ic910h, .ic820h:
            return 99
        case .ic275, .ic375, .ic475:
            return 99
        case .ic2730:
            return 99
        case .id5100, .id4100:
            return 99
        case .id31:
            return 500   // Hamlib id31.c — 500 memory channels.
        case .id51, .id52, .id52Plus:
            return 500   // Hamlib id51.c / id52plus.c.
        case .ic92d:
            return 1304  // Hamlib ic92d.c:143-151 — 1200 regular + 100 scan-edge + 4 call.
        case .icr8600, .icr75, .icr30, .icr9500:
            return 99

        // v1.2.0 Group D — receivers + specialty
        case .icr20:
            return 1250  // Hamlib icr20.c: 1200 MEM + 100 auto-write + 50 edge
        case .icr7100:
            return 99    // Hamlib icr7000.c
        case .icf8101:
            return 500   // Hamlib icf8101.c
        case .id1:
            return 104   // Hamlib id1.c: 99 MEM + 2 edge + 3 call
        case .icr6, .icrx7:
            // Both are documented in Hamlib as having no CAT-accessible
            // memory list (RIG_CHAN_END). Zero signals "no memory
            // channels reachable via CAT."
            return 0
        }
    }

    // MARK: - Channel number

    /// Refuses a channel number the 4-digit BCD field cannot carry.
    ///
    /// The field holds 0...9999. Through v1.4.1 the number was reduced
    /// modulo 10 000, so a write or clear of channel 10050 reached
    /// channel 50, and a negative number trapped in the BCD encoder. The
    /// native channel paths (`+ChannelRead`, `+ChannelWrite`, `+R75Channel`)
    /// already refuse the same range.
    static func requireEncodableChannel(_ number: Int) throws {
        guard (0...9999).contains(number) else {
            throw RigError.invalidParameter("Channel must be 0...9999")
        }
    }

    /// Encodes a channel number to 2-byte big-endian BCD (`[high, low]`).
    ///
    /// The IC-7600 manual gives `08` and `1A 00` channels as four digits
    /// (`0001`-`0099`, pp. 152 and 159); Hamlib sends the content commands with
    /// `to_bcd_be(buf, ch, 4)` (`ic746pro_get_channel` ic746.c:938,
    /// `ic746pro_set_channel` ic746.c:1108). Earlier versions of this library
    /// sent it little-endian, so channel 123 went out as `23 01`.
    ///
    /// - Parameter number: Channel number (0-9999)
    /// - Returns: 2-byte BCD representation [high, low]
    internal func encodeChannelNumber(_ number: Int) -> [UInt8] {
        Self.encodeBCD(number, digits: 4)
    }
}
