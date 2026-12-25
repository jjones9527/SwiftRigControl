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
// - On the models Hamlib does not mark RIG_TARGETABLE_FREQ,
//   `rig_set_split_freq` wraps 2 in its "assisted" select of the TX VFO
//   and back (`rig.c:5495-5562` at ba5c3640c). Measured with rigctl
//   against a CI-V fake (2026-12-25), after `V VFOA`, split off:
//   `0F 01`, `07 01`, `07 B0`, `03`, `05 f`, `07 B0`, `07 00` on the
//   IC-746PRO (and the IC-7410, IC-718, IC-7200, IC-7000, IC-746; `07 D1`
//   ... `07 D0` on the IC-756PROIII). Since wave 4 (2026-12-25) the
//   IC-746PRO and IC-7400 (which Hamlib drives as the IC-746PRO) send the
//   wrap too, as Hamlib does: `07 01` (the TX VFO), `07 B0`, `05 f`,
//   `07 B0`, `07 00` (the receive VFO). Since wave 5, re-measured the same
//   way on every XCHG model in the catalog, also the IC-706 / MkII / MkIIG,
//   IC-703, IC-718, IC-746, IC-7000, IC-7200 and IC-7410 (`07 01` ...
//   `07 00`) and the IC-756 / PRO / PROII / PROIII (`07 D1` ... `07 D0`).
//   The IC-7700 gets no wrap from Hamlib (`0F 01`, `07 B0`, `03`, `05 f`,
//   `07 B0`) and keeps the IC-7100 / IC-7600 bytes, as do those two
//   (hardware-verified; Hamlib uses `0x25` there when the radio answers
//   it). Unconfirmed on a radio: if `07 B0` swaps the
//   contents of A and B, the two exchanges with B selected leave the TX
//   frequency in VFO A, the receive VFO.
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
// targetable): path 3 on the selected band's A / B. Hamlib maps Main to VFO A
// and Sub to VFO B on these radios (`rig.c:4136`, `misc.c:2252-2292`,
// `ic9700_set_vfo`, `ic9700.c:578-593`), and so do their command sets here
// (IcomCIVProtocol+DualVFO), so the TX VFO opposite the current one is
// reached with a plain select. The select-write-restore order is
// `icom.c:6142-6183`. Measured at ba5c3640c against a CI-V fake
// (Documentation/PARITY_STATUS_2026-12-24_wave3.md), split on:
// - Main selected, `I 14100000`: Hamlib `07 01`, `16 5A`, `07 01`,
//   `05 00 00 10 14 00`, `07 00`, `07 00`; here `07 01`, `05 ...`, `07 00`.
// - Sub selected: Hamlib `07 00`, `16 5A`, `07 00`, `05 ...`, `07 01`,
//   `07 01`; here `07 00`, `05 ...`, `07 01`.
// Hamlib's repeated selects and its `16 5A` satellite-mode read change
// nothing on the radio. Through v1.6.0 Main wrote Sub (`07 D1` ... `07 D0`);
// until wave 4 (2026-12-25) Sub wrote Main (`07 D0` ... `07 D1`).

extension IcomCIVProtocol {

    /// Models Hamlib marks `x25x26_always` whose split TX frequency goes
    /// through `0x25` here (the IC-9700 and IC-905 are excluded: see above).
    static let splitFrequencyX25Models: Set<IcomRadioModel> = [
        .ic7300, .ic7300mk2, .ic705, .ic7610, .ic7760, .ic7850, .ic7851,
    ]

    /// Models whose `0x25` VFO byte is absolute (`00` Main, `01` Sub).
    private static let absoluteX25Models: Set<IcomRadioModel> = [.ic7610, .ic7760, .ic7850, .ic7851]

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
            if usesExchangeForSplitMode, Self.assistedSplitFrequencyModels.contains(radioModel) {
                try await selectVFOInTransaction(transmit)
                do {
                    try await exchangeWriteExchange(hz)
                } catch {
                    try? await selectVFOInTransaction(currentVFO)
                    throw error
                }
                try await selectVFOInTransaction(currentVFO)
                return transmit
            }
            if usesExchangeForSplitMode {
                try await exchangeWriteExchange(hz)
                return transmit
            }
            try await setFrequencyInTransaction(hz, vfo: transmit)
            return transmit
        }
    }

    /// Models whose XCHG path is wrapped in Hamlib's assisted TX-VFO select
    /// (see the note at the top of this file).
    static let assistedSplitFrequencyModels: Set<IcomRadioModel> = [
        .ic746pro, .ic7400, .ic706, .ic706mkii, .ic706mkiig, .ic703, .ic718, .ic746, .ic7000, .ic7200,
        .ic7410, .ic756, .ic756pro, .ic756proII, .ic756proIII,
    ]

    /// `07 B0`, `05 f`, `07 B0`; a failed write exchanges back first.
    private func exchangeWriteExchange(_ hz: UInt64) async throws {
        try await performVFOOperationInTransaction(.exchange)
        do {
            try await writeFrequencyOnSelectedVFO(hz)
        } catch {
            try? await performVFOOperationInTransaction(.exchange)
            throw error
        }
        try await performVFOOperationInTransaction(.exchange)
    }

    /// `05 f` on whatever the radio has selected, with no `07` select.
    func writeFrequencyOnSelectedVFO(_ hz: UInt64) async throws {
        let (command, data) = commandSet.setFrequencyCommand(frequency: hz)
        try await sendFrame(CIVFrame(to: civAddress, command: command, data: data))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected frequency \(hz) Hz")
        }
    }
}
