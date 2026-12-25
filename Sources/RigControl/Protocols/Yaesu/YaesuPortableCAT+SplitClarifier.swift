import Foundation

// MARK: - Split and clarifier (ft817.c / ft857.c / ft897.c)
//
// Hamlib 8fbfedd, FT-817, FT-818, FT-857, FT-857D, FT-897 and FT-897D:
//
// - set_split_vfo sends `00 00 00 00 02` (on) or `.. 82` (off) and reads the
//   one-byte ACK; a rejection counts as success (ft817.c:1997,
//   ft857.c:1335, ft897.c:1227). The TX VFO argument is ignored.
// - get_split_vfo reads TX status (`F7`). While transmitting, bit 5 is split.
//   In receive the status is not valid, so it reads EEPROM: address 0x7A
//   bit 7 on the FT-817/818 (ft817.c:1001), 0x8D bit 7 on the FT-857/897
//   (ft857.c:873, ft897.c:1260). The FT-857/897 read the even word
//   (`addr & 0xFE`) and take byte `addr % 2` (ft857.c:495, ft897.c:623).
// - set_rit writes the offset only, `[sign, 00, BCD(|Hz| / 10)] F5`, sign
//   0xFF when negative (ft817.c:1916, ft857.c:1617); it no longer switches
//   the clarifier. RIG_FUNC_RIT is the switch, `05` on and `85` off
//   (ft817.c:1767, ft857.c:1449). The FT-897D does not declare
//   RIG_FUNC_RIT (ft897.c:420). Nothing reads the clarifier back.

/// Radios whose rigctld `U RIT` / `U XIT` switch the clarifier without
/// touching its offset, as Hamlib `RIG_FUNC_RIT` / `RIG_FUNC_XIT` do.
protocol ClarifierSwitching: Actor {
    /// Switches RIT (`xit == false`) or XIT on or off, keeping the offset.
    func setClarifierSwitch(xit: Bool, enabled: Bool) async throws
    /// Reads the RIT or XIT switch.
    func clarifierSwitch(xit: Bool) async throws -> Bool
}

extension KenwoodProtocol: ClarifierSwitching {}

extension YaesuPortableCAT: SupportsSplit, SupportsRIT, ClarifierSwitching {

    /// Turns split on (`02`) or off (`82`).
    ///
    /// The radio transmits on the other VFO while split is on; which VFO
    /// that is depends on the front panel, as in Hamlib.
    ///
    /// - Parameter enabled: Whether split is on.
    /// - Throws: A transport error or `RigError.timeout` if no ACK arrives.
    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await writeCommandFrame(Data([0, 0, 0, 0, enabled ? 0x02 : 0x82]))
            _ = try await readAckByte()
        }
    }

    /// Reads split: TX status while transmitting, otherwise the EEPROM split
    /// bit, as Hamlib `get_split_vfo` does.
    ///
    /// - Returns: `true` if split is on.
    /// - Throws: A transport error or `RigError.timeout`.
    public func getSplit() async throws -> Bool {
        try await withCATTransaction {
            let status = try await sendStatusCommand(opcode: 0xF7, expectedLength: 1)
            let tx = status[status.startIndex]
            if tx & 0x80 == 0 { return tx & 0x20 != 0 }
            return try await readEEPROMByte(antennaModel != nil ? 0x7A : 0x8D) & 0x80 != 0
        }
    }

    /// Switches the clarifier and, when switching on, writes its offset.
    ///
    /// On the FT-897D, which has no clarifier switch over CAT, only the
    /// offset is written (0 when `state` is disabled).
    ///
    /// - Parameter state: Switch and offset in Hz (±9990, 10 Hz steps).
    /// - Throws: `RigError.invalidParameter` for an offset out of range, or a
    ///   transport error.
    ///
    /// - Example:
    /// ```swift
    /// try await radio.setRIT(RITXITState(enabled: true, offset: -120))
    /// ```
    public func setRIT(_ state: RITXITState) async throws {
        try await withCATTransaction {
            if hasClarifierSwitch {
                try await writeClarifierSwitch(state.enabled)
                if state.enabled { try await writeClarifierOffset(state.offset) }
            } else {
                try await writeClarifierOffset(state.enabled ? state.offset : 0)
            }
        }
    }

    /// The clarifier cannot be read over CAT (Hamlib has no `get_rit`).
    ///
    /// - Returns: Never returns.
    /// - Throws: `RigError.unsupportedOperation` without I/O.
    public func getRIT() async throws -> RITXITState {
        throw RigError.unsupportedOperation("Portable Yaesu CAT cannot read the clarifier")
    }

    /// Writes the clarifier offset alone (`F5`), as Hamlib `set_rit` does.
    ///
    /// - Parameter hz: Offset in Hz, ±9990 (Hamlib `max_rit`); truncated to
    ///   10 Hz steps.
    /// - Throws: `RigError.invalidParameter` for an offset out of range, or a
    ///   transport error.
    public func setClarifierOffset(_ hz: Int) async throws {
        try await withCATTransaction { try await writeClarifierOffset(hz) }
    }

    /// Switches the clarifier on (`05`) or off (`85`), keeping its offset,
    /// as Hamlib `RIG_FUNC_RIT` does.
    ///
    /// - Parameters:
    ///   - xit: Must be `false`; these radios have no XIT.
    ///   - enabled: The switch state.
    /// - Throws: `RigError.unsupportedOperation` for XIT or on the FT-897D,
    ///   or a transport error.
    public func setClarifierSwitch(xit: Bool, enabled: Bool) async throws {
        guard !xit, hasClarifierSwitch else {
            throw RigError.unsupportedOperation("\(xit ? "XIT" : "The RIT switch") is not available over portable Yaesu CAT")
        }
        try await withCATTransaction { try await writeClarifierSwitch(enabled) }
    }

    /// The clarifier switch is write-only (Hamlib `has_get_func` is NONE).
    ///
    /// - Parameter xit: Ignored.
    /// - Returns: Never returns.
    /// - Throws: `RigError.unsupportedOperation` without I/O.
    public func clarifierSwitch(xit: Bool) async throws -> Bool {
        throw RigError.unsupportedOperation("Portable Yaesu CAT cannot read the clarifier")
    }

    /// Hamlib `rig_set_split_freq` for these radios (rig.c:4877): split on,
    /// toggle to the other VFO, set its frequency, toggle back. The split
    /// write is always sent, as Hamlib does from its starting routing state;
    /// the radio accepts it while split is already on.
    ///
    /// - Parameter hz: Transmit frequency in Hz.
    /// - Throws: A transport error or `RigError.timeout`.
    func setSplitFrequencyByToggling(_ hz: UInt64) async throws {
        try await setSplit(true)
        try await performVFOOperation(.toggle)
        do {
            // The selected VFO, as Hamlib's rig_set_freq(RIG_VFO_CURR) after
            // the toggle; setFrequency(_:vfo:) would select VFO B again.
            try await withCATTransaction { try await setFrequencyInTransaction(hz, vfo: .b) }
        } catch {
            try? await performVFOOperation(.toggle)
            throw error
        }
        try await performVFOOperation(.toggle)
    }

    // MARK: - Wire helpers

    private func writeClarifierSwitch(_ enabled: Bool) async throws {
        try await writeCommandFrame(Data([0, 0, 0, 0, enabled ? 0x05 : 0x85]))
        _ = try await readAckByte()
    }

    private func writeClarifierOffset(_ hz: Int) async throws {
        guard abs(hz) <= 9990 else {
            throw RigError.invalidParameter("Clarifier offset \(hz) Hz is outside ±9990 Hz")
        }
        let bcd = YaesuBinaryFrame.encodeBCDBigEndian8(UInt64(abs(hz) / 10))
        try await writeCommandFrame(Data([hz < 0 ? 0xFF : 0x00, 0x00, bcd[2], bcd[3], 0xF5]))
        _ = try await readAckByte()
    }

    /// Reads one EEPROM byte (`[addr hi, addr lo, 00, 00] BB`, two-byte reply).
    private func readEEPROMByte(_ address: UInt16) async throws -> UInt8 {
        let low = UInt8(address & 0xFF) & (antennaModel != nil ? 0xFF : 0xFE)
        try await writeCommandFrame(Data([UInt8(address >> 8), low, 0, 0, 0xBB]))
        let bytes = try await transport.readExact(count: 2, timeout: 1.0)
        return bytes[bytes.startIndex + Int(address % 2)]
    }
}
