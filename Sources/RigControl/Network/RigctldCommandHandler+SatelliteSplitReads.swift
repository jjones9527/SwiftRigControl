import Foundation

// MARK: - `i` / `x` on the IC-9700 in satellite mode
//
// With Hamlib's cached split on (after `S 1 Sub` or `S 1 Main` turned
// satellite mode on, or found it on), `rig_get_split_freq` /
// `rig_get_split_mode` call the backend (`rig.c:5648-5660`, `6093-6105` at
// `ba5c3640c`), which reads the Sub band and selects Main again
// (IcomCIVProtocol+SatelliteSplitRead). With the cached split off they
// answer 0 / an empty mode without I/O, as everywhere
// (RigctldCommandHandler+SplitCache).
//
// What Hamlib prints and caches:
//
// - `i`: the Sub band's frequency (the uplink).
// - `x`: the Sub band's mode. The width is `icom_get_mode`'s for a VFO that
//   is not the current one (`icom.c:2803-2836`): FM / PKTFM by filter
//   (FIL1-3: 15000, 10000, 7000), else Hamlib's cached width for the Sub
//   band, which `rig_set_cache_mode` set at the previous `x` to its width
//   or, for 0, `rig_passband_normal` (`cache.c:451-471`, the IC-9700 filter
//   list at `ic9700.c:397-412`). So the first `x` prints 0 and the next 2400
//   for SSB (measured: `S 1 Sub x x` prints `LSB 0`, `LSB 2400`).
// - Hamlib's current VFO is Main afterwards, so `S 0 VFOA` then publishes
//   `Main` and `s` prints `0 Main` (measured on master and on the bench
//   with 4.7.2; we printed `0 currVFO`).
//
// Until 2026-12-27 `i` sent `0F`, then `03` on the selected band (Main's
// frequency), and `x` sent `26 01`, which the radio NAKs in satellite mode
// (`RPRT -8`).
//
// Not modelled: the IC-9100 and IC-910H. Their Hamlib paths differ
// (measured 2026-12-27): the IC-9100's `rig_get_split_mode` wraps the
// backend in `07 D1` ... `07 D0` and its `i` reads `03` four times on Sub;
// the IC-910H reads `1C 00` and `1A 07` first and prints `VFOA` for `s`
// after `S 0 VFOA`. Also not modelled: Sub band widths cached by `M` or `m`
// in the same session.

extension RigctldCommandHandler {

    /// `i` / `x` on the IC-9700 in satellite mode with the cached split on,
    /// or `nil` to go on with the usual read.
    ///
    /// - Parameter command: `.getSplitFrequency` or `.getSplitMode`.
    /// - Returns: The response, or `nil`.
    /// - Throws: A command error from the radio.
    func satelliteModeSplitRead(for command: RigctldCommand) async throws -> RigctldResponse? {
        let includingMode: Bool
        switch command {
        case .getSplitFrequency: includingMode = false
        case .getSplitMode: includingMode = true
        default: return nil
        }
        guard cachedSplit == true,
              let icom = await rigController.rawProtocol as? IcomCIVProtocol,
              icom.radioModel == .ic9700, await icom.isSatelliteModeRouting,
              let reading = try await icom.readSatelliteTransmitBand(includingMode: includingMode)
        else { return nil }
        hamlibCurrentVFO = .named(VFO.main.rigctldName)
        guard let mode = reading.mode else { return .frequency(reading.hz, command: command) }
        let width = Self.satelliteFMWidth(mode, filter: reading.filter) ?? satelliteSubCachedWidth
        // `rig_set_cache_mode(tx_vfo)`: the published TX VFO's entry, which
        // the next `x` reads only when that is Sub.
        if splitRouting?.transmit == VFO.sub.rigctldName {
            satelliteSubCachedWidth = width != 0 ? width : Self.ic9700NormalPassband(mode)
        }
        return .mode(formatMode(mode), passband: width, command: command)
    }

    /// `icom_get_mode`'s FM / PKTFM width on the IC-9700 (`icom.c:2826-2836`),
    /// or `nil` for other modes.
    static func satelliteFMWidth(_ mode: Mode, filter: UInt8?) -> Int? {
        guard [.fm, .fmN, .dataFM, .dataFMN].contains(mode) else { return nil }
        switch filter {
        case 0x01?: return 15000
        case 0x02?: return 10000
        case 0x03?: return 7000
        default: return 12000
        }
    }

    /// `rig_passband_normal` on the IC-9700: the first filter-list entry for
    /// the mode (`ic9700.c:397-412`), 0 when none matches (PKTUSB, DV, ...).
    static func ic9700NormalPassband(_ mode: Mode) -> Int {
        switch mode {
        case .usb, .lsb: return 2400
        case .cw, .cwR, .rtty, .rttyR: return 500
        case .am, .amN, .dataAM: return 6000
        case .fm, .fmN, .dataFM, .dataFMN: return 15000
        default: return 0
        }
    }
}
