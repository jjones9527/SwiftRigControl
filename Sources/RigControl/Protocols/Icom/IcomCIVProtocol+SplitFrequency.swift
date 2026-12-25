import Foundation

// MARK: - Split transmit frequency (rigctld `I`)
//
// Hamlib `icom_set_split_freq` (`icom.c:6004-6200` at ba5c3640c), after
// split is on, tries in order:
//
// 1. `0x25` addressed at the TX VFO, when the radio is targetable and
//    `0x25` is known to work (`x25x26_always`, `icom.c:6048-6086`): the
//    IC-7300 / MK2, IC-705, IC-7610, IC-7760 and IC-785x here. The IC-9700
//    already reaches VFO B through `0x25` (IcomCIVProtocol+SelectedVFOFrequency)
//    and keeps that path. The VFO byte is `01` (unselected) on the
//    IC-7300 / IC-705 and absolute (`00` Main, `01` Sub) on the Main/Sub
//    radios (`icom_get_vfo_number_x25x26`, `icom.c:10541-10600`). A NAK
//    falls through to 2 or 3.
// 2. XCHG / write / XCHG when the radio has XCHG and not `no_xchg`
//    (`icom.c:6088-6107`): `07 B0`, `05 f` on whatever is selected,
//    `07 B0`. No `07` select: `icom_set_freq(rig, RIG_VFO_CURR, ...)`.
//    Measured with rigctl at 814b01163 against simic7600 / simic7100:
//    `0F 01`, `07 B0`, `03`, `05 f`, `07 B0`.
// 3. Otherwise select the TX VFO, write, select the receive VFO again
//    (`icom.c:6142-6183`).
//
// Divergences:
// - Hamlib's `03` before the `05` in 2 is `icom_set_freq` reading the
//   frequency it just dropped from its cache after XCHG (`icom.c:1515`);
//   the value is unused and no other write here sends it.
// - On the models Hamlib does not mark RIG_TARGETABLE_FREQ (IC-746PRO,
//   IC-7410, IC-718, IC-7200, IC-7000, ...), `rig_set_split_freq` wraps 2
//   in its "assisted" select of the TX VFO and back (`rig.c:5495-5560`):
//   measured on IC-746PRO, `07 01`, `07 B0`, `03`, `05 f`, `07 B0`,
//   `07 00`. With the TX VFO selected, the two exchanges carry the write
//   to the receive VFO (A ends up holding the TX frequency), so those
//   models get the same bytes as the IC-7100 / IC-7600 instead. Not
//   confirmed on a radio.
// - If the write in 2 fails, Hamlib returns without the second XCHG,
//   leaving the VFOs exchanged; this exchanges back first, as the split
//   mode path does (IcomCIVProtocol+SplitMode).
// - On a NAKed `0x25`, Hamlib's no-XCHG fallback for A/B radios turns
//   split off and on around 3 (`icom.c:6111-6127`, `6185-6196`); this
//   uses 3 as is.
// - XCHG availability comes from this library's capability set; Hamlib
//   reads its own `vfo_ops`.
//
// IC-9100 and IC-910H (Main/Sub radios with A/B per band, `no_xchg`, not
// targetable): path 3 goes to Main's VFO B, `07 01`, `05 f`, `07 00`.
// Hamlib's current VFO there is Main (`icom_set_default_vfo`,
// `icom.c:1269-1290` at ba5c3640c); the TX VFO is the other one, Sub
// (`vfo_fixup_worker` RIG_VFO_OTHER, `misc.c:2224-2244`); and `rig_set_vfo`
// maps Sub to VFO B and Main to VFO A on radios whose VFO list holds both
// A/B and Main/Sub (`rig.c:4136`, `misc.c:2252-2292`), which
// `ic9700_set_vfo` sends as `07 01` / `07 00` (`ic9700.c:578-593`; the
// IC-9100 and IC-910H borrow it, `ic9100.c:256`, `ic910.c:328`). The
// select-write-restore order is `icom.c:6142-6183`. Split on these radios
// runs on Main's A/B, not across the bands (the `icom.c:5950-5951` comment
// on the IC-9700). Through v1.6.0 this wrote Sub (`07 D1` ... `07 D0`).
// Divergence: with Sub selected Hamlib would send `07 00`, `05 f`, `07 01`
// (Main maps to A, Sub to B); here an operator on Sub keeps the Main/Sub
// path (`07 D0`, `05 f`, `07 D1`).

extension IcomCIVProtocol {

    /// Models Hamlib marks `x25x26_always` whose split TX frequency goes
    /// through `0x25` here (the IC-9700 and IC-905 are excluded: see above).
    static let splitFrequencyX25Models: Set<IcomRadioModel> = [
        .ic7300, .ic7300mk2, .ic705, .ic7610, .ic7760, .ic7850, .ic7851,
    ]

    /// Models whose `0x25` VFO byte is absolute (`00` Main, `01` Sub).
    private static let absoluteX25Models: Set<IcomRadioModel> = [.ic7610, .ic7760, .ic7850, .ic7851]

    /// Main/Sub radios whose split transmit VFO is Main's VFO B (see above).
    static let mainVFOBSplitModels: Set<IcomRadioModel> = [.ic9100, .ic910h]

    /// Whether the split TX VFO is reached with `07 01` and the receive VFO
    /// restored with `07 00` (IC-9100 / IC-910H with Main selected).
    var usesMainVFOBForSplit: Bool {
        Self.mainVFOBSplitModels.contains(radioModel) && (currentVFO == .a || currentVFO == .main)
    }

    /// Runs `body` with Main's VFO B selected (`07 01`) and VFO A selected
    /// again afterwards (`07 00`), also when `body` throws.
    func withMainVFOBSelected<T: Sendable>(_ body: () async throws -> T) async throws -> T {
        try await sendRawVFOSelect(0x01)
        let result: T
        do {
            result = try await body()
        } catch {
            try? await sendRawVFOSelect(0x00)
            throw error
        }
        try await sendRawVFOSelect(0x00)
        return result
    }

    /// `07 xx` without the command set's Main/Sub mapping.
    private func sendRawVFOSelect(_ code: UInt8) async throws {
        try await sendFrame(CIVFrame(to: civAddress, command: [CIVFrame.Command.selectVFO], data: [code]))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected VFO selection")
        }
    }

    /// The split transmit VFO while split is on: the one opposite ``currentVFO``.
    var splitTransmitVFO: VFO {
        switch currentVFO {
        case .a: return .b
        case .b: return .a
        case .main: return .sub
        case .sub: return .main
        }
    }

    /// Writes the split transmit frequency the way Hamlib's
    /// `icom_set_split_freq` does, with split already on. See the note at
    /// the top of this file.
    ///
    /// - Parameter hz: The transmit frequency in hertz.
    /// - Returns: The VFO that now holds `hz`.
    /// - Throws: A command error.
    func setSplitTransmitFrequency(_ hz: UInt64) async throws -> VFO {
        try await withCATTransaction {
            let transmit = splitTransmitVFO
            if commandSet.usesSelectedVFOFrequencyCommand {
                try await setFrequencyInTransaction(hz, vfo: transmit)
                return transmit
            }
            if Self.splitFrequencyX25Models.contains(radioModel) {
                let number: UInt8 = Self.absoluteX25Models.contains(radioModel)
                    ? (transmit == .b || transmit == .sub ? 0x01 : 0x00)
                    : 0x01
                try await sendFrame(CIVFrame(
                    to: civAddress, command: [CIVFrame.Command.targetableFrequency],
                    data: [number] + BCDEncoding.encodeFrequency(hz)))
                let response = try await receiveFrame()
                if response.isAck { return transmit }
                guard response.isNak else {
                    throw RigError.commandFailed("Radio rejected frequency \(hz) Hz")
                }
            }
            if usesExchangeForSplitMode {
                try await performVFOOperationInTransaction(.exchange)
                do {
                    try await writeFrequencyOnSelectedVFO(hz)
                } catch {
                    try? await performVFOOperationInTransaction(.exchange)
                    throw error
                }
                try await performVFOOperationInTransaction(.exchange)
                return transmit
            }
            if usesMainVFOBForSplit {
                try await withMainVFOBSelected { try await writeFrequencyOnSelectedVFO(hz) }
                return .b
            }
            try await setFrequencyInTransaction(hz, vfo: transmit)
            return transmit
        }
    }

    /// `05 f` on whatever the radio has selected, with no `07` select.
    private func writeFrequencyOnSelectedVFO(_ hz: UInt64) async throws {
        let (command, data) = commandSet.setFrequencyCommand(frequency: hz)
        try await sendFrame(CIVFrame(to: civAddress, command: command, data: data))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected frequency \(hz) Hz")
        }
    }
}
