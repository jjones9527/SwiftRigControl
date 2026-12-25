import Foundation

// MARK: - VFO selection for frequency and mode (FT-817/818/857/897)
//
// Why: the set-frequency (`01`), set-mode (`07`) and read (`03`) commands act
// on whichever VFO the radio has selected. Through v1.6.0 the `vfo` argument
// was ignored, so `setFrequency(_, vfo: .b)` silently wrote VFO A when A was
// selected.
//
// Hamlib (upstream `ba5c3640c`) declares these radios non-targetable
// (`targetable_vfo = 0`: ft817.c:354 FT-817, ft817.c:505 FT-818, ft857.c:305,
// ft897.c:289 FT-897, ft897.c:437 FT-897D), so `src/rig.c` selects the VFO,
// operates and selects the previous one again, also when the operation
// failed, reporting the operation's error first: `rig_set_freq`
// rig.c:2977-3017 and 3096-3100, `rig_get_freq` 3332-3381, `rig_set_mode`
// 3640-3708, `rig_get_mode` 3866-3900. A request for the current VFO
// (`RIG_VFO_CURR`, or the VFO Hamlib believes is current) goes straight to
// the backend with no selection.
//
// The backend's set_vfo has only the toggle (`00 00 00 00 81`), so it reads
// the selected VFO first and toggles only when it differs:
// - FT-817 / FT-818: EEPROM `00 55 00 00 BB`, two-byte reply, bit 0 of the
//   *first* byte (the 0x55 high-byte exception, ft817.c:729), 1 = VFO B
//   (`ft817_get_vfo` ft817.c:1451-1472). `ft817_set_vfo` waits 50 ms after
//   the toggle (ft817.c:1474-1499); a failed read fails the operation.
// - FT-857 / FT-857D / FT-897D: EEPROM `00 68 00 00 BB`, bit 0 of byte
//   `0x68 % 2 = 0` (`ft857_read_eeprom` ft857.c:495, `ft857_get_vfo`
//   ft857.c:688-715, also registered by the FT-897D at ft897.c:518-519).
//   "Some 857's cannot read": after one failed read Hamlib stops reading and
//   answers its cached VFO. We do the same with ``lastKnownVFO``, the last
//   reading adjusted for every toggle we send.
// - FT-897 (non-D): Hamlib registers neither get_vfo nor set_vfo
//   (ft897.c:370-373, "set_vfo not working on serial# 5n660296"). rig_open
//   then takes VFO A as current (rig.c:2202-2208), so VFO A requests go to
//   the selected VFO and any other VFO returns -RIG_ENAVAIL (rig.c:2992-2997;
//   rig_set_vfo, rig.c:4161-4164). Same here: `.a` / `.main` act on the
//   selected VFO, `.b` / `.sub` and `selectVFO` throw unsupportedOperation.
//
// Divergences from Hamlib:
// - Hamlib compares against its cached current VFO (read once at rig_open,
//   rig.c:2182) and sends nothing for that VFO. We have no cache, so a
//   library call reads EEPROM before every frequency or mode operation;
//   the operator may have pressed A/B on the front panel since. The restore
//   reads again and toggles if needed, byte-for-byte what Hamlib's
//   set_vfo(curr_vfo) sends.
// - Hamlib `rig_set_freq` continues after a failed set_vfo on these radios
//   (rig.c:2999-3010, only "independent" rigs return) and so writes the
//   selected VFO. We throw instead of writing the wrong VFO.
// - A rigctld request with no VFO token is RIG_VFO_CURR: nothing is read or
//   toggled. The bridge marks those with the (Icom-named) task-local
//   `IcomCIVProtocol.requestTargetsCurrentVFO`.

/// How a portable Yaesu reads and changes its selected VFO over CAT.
public enum YaesuPortableVFOSelection: Sendable {
    /// FT-817 / FT-818: EEPROM `0x55` bit 0 (first reply byte), the `81`
    /// toggle, then a 50 ms settle, as Hamlib `ft817_get_vfo` / `ft817_set_vfo`.
    case ft817
    /// FT-857 / FT-857D / FT-897D: EEPROM `0x68` bit 0 and the `81` toggle,
    /// as Hamlib `ft857_get_vfo` / `ft857_set_vfo`. A radio that does not
    /// answer the read is driven from the last known VFO from then on.
    case ft857
    /// FT-897: no CAT VFO read. VFO A means the selected VFO; VFO B and
    /// `selectVFO` throw `RigError.unsupportedOperation`.
    case currentOnly
}

extension YaesuPortableCAT {

    /// Runs `body` with `vfo` selected, then selects the previous VFO again,
    /// also when `body` throws (`body`'s error wins). Call inside a CAT
    /// transaction. See the note at the top of this file.
    ///
    /// - Parameters:
    ///   - vfo: The VFO `body` acts on; `.main` is VFO A and `.sub` VFO B.
    ///   - body: The operation on the selected VFO.
    /// - Returns: `body`'s result.
    func withVFOSelected<T: Sendable>(_ vfo: VFO, _ body: () async throws -> T) async throws -> T {
        if IcomCIVProtocol.requestTargetsCurrentVFO {
            // rigctld request with no VFO token: Hamlib RIG_VFO_CURR.
            return try await body()
        }
        let target = Self.vfoSide(vfo)
        guard vfoSelection != .currentOnly else {
            guard target == .a else { throw Self.noVFOSelection }
            return try await body()
        }
        let previous = try await readSelectedVFOInTransaction()
        guard previous != target else { return try await body() }
        try await toggleVFOInTransaction()
        let result: T
        do {
            result = try await body()
        } catch {
            try? await selectVFOInTransaction(previous)
            throw error
        }
        try await selectVFOInTransaction(previous)
        return result
    }

    /// Hamlib `ft817_set_vfo` / `ft857_set_vfo`: read, then toggle if the
    /// selected VFO differs from `vfo`.
    func selectVFOInTransaction(_ vfo: VFO) async throws {
        guard vfoSelection != .currentOnly else { throw Self.noVFOSelection }
        let target = Self.vfoSide(vfo)
        guard try await readSelectedVFOInTransaction() != target else { return }
        try await toggleVFOInTransaction()
    }

    /// Reads the selected VFO (Hamlib `ft817_get_vfo` / `ft857_get_vfo`).
    func readSelectedVFOInTransaction() async throws -> VFO {
        let byte: UInt8
        switch vfoSelection {
        case .currentOnly:
            throw Self.noVFOSelection
        case .ft817:
            byte = try await readVFOEEPROMByte(0x55)
        case .ft857:
            if vfoReadUnavailable { return lastKnownVFO }
            do {
                byte = try await readVFOEEPROMByte(0x68)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // ft857.c:697-709: stop reading, answer the cached VFO.
                vfoReadUnavailable = true
                return lastKnownVFO
            }
        }
        lastKnownVFO = byte & 0x01 == 0 ? .a : .b
        return lastKnownVFO
    }

    /// Sends the A/B toggle and reads its ACK. The FT-817/818 then wait
    /// 50 ms, as `ft817_set_vfo` does before the next EEPROM read.
    func toggleVFOInTransaction() async throws {
        try await writeCommandFrame(Data([0, 0, 0, 0, 0x81]))
        _ = try await readAckByte()
        noteVFOToggled()
        if vfoSelection == .ft817 {
            try await CATTransactionGate.pause(nanoseconds: 50_000_000)
        }
    }

    /// Records a toggle in ``lastKnownVFO``.
    func noteVFOToggled() {
        lastKnownVFO = lastKnownVFO == .a ? .b : .a
    }

    /// `.a` / `.main` → `.a`; `.b` / `.sub` → `.b`.
    static func vfoSide(_ vfo: VFO) -> VFO {
        (vfo == .b || vfo == .sub) ? .b : .a
    }

    private static var noVFOSelection: RigError {
        .unsupportedOperation("This radio cannot select a VFO over CAT; only the current VFO (A) is available")
    }

    /// Reads one EEPROM address (`[00, addr, 00, 00] BB`, two-byte reply).
    /// Both VFO addresses take the first byte: 0x55 by the FT-817 exception
    /// (ft817.c:729), 0x68 because it is even (ft857.c:495).
    private func readVFOEEPROMByte(_ address: UInt8) async throws -> UInt8 {
        try await writeCommandFrame(Data([0x00, address, 0x00, 0x00, 0xBB]))
        let bytes = try await transport.readExact(count: 2, timeout: 1.0)
        return bytes[bytes.startIndex]
    }
}

extension YaesuPortableCAT: ReadsSelectedVFO {
    /// Reads the selected VFO from EEPROM, as Hamlib's `get_vfo`.
    /// - Returns: `.a` or `.b`.
    /// - Throws: `RigError.unsupportedOperation` on the FT-897, or a
    ///   transport error.
    func selectedVFO() async throws -> VFO {
        try await withCATTransaction { try await readSelectedVFOInTransaction() }
    }
}
