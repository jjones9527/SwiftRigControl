import Foundation

// MARK: - Split commands and Icom satellite mode
//
// On the Icoms whose Hamlib caps have `RIG_FUNC_SATMODE` in `has_get_func`
// (IC-9700, IC-9100, IC-910H), `icom_set_split_vfo` reads satellite mode first
// and switches it from the requested TX VFO (`icom.c:6934-6969` at
// `ba5c3640c`):
//
// - TX Main or Sub with satellite mode off: turn it on (`16 5A 01`, `1A 07 01`
//   on the IC-910H) and stop, whatever the split argument ("Split cannot be
//   turned on in satmode"). `S 0 Sub` turns it on too.
// - TX Main or Sub with it on and split on: OK with nothing more sent.
// - TX VFO A or B with it on: turn it off (`16 5A 00`; the result is
//   ignored), then the split write as usual.
//
// Measured with rigctl against a stateful CI-V fake (2026-12-26):
//
//   IC-9700 sat off `S 1 Sub`, `S 1 Main`, `S 0 Sub`  16 5A, 16 5A 01
//   IC-9700 sat on  `S 1 Sub`, `S 1 Main`             16 5A
//   IC-9700 sat on  `S 1 VFOB`                        16 5A, 16 5A 00, 0F 01
//   IC-9700 sat on  `S 0 Sub`, `S 0 Main`             16 5A, 0F 00
//   IC-9700 sat off `S 1 VFOB`, `S 0 VFOA`            16 5A, 0F 01 / 0F 00
//   IC-9100: the same frames
//   IC-910H `S 1 Main`, `S 0 Sub`                     1A 07, 1A 07 01
//   IC-910H `S 1 VFOB` (1A 07 reads 01)               1A 07, 0F 01
//
// The IC-910H's satellite mode is read and written with `icom_get_raw` /
// `icom_set_raw` (`ic910.c:146-163`), which never cache it, so Hamlib always
// treats it as off there: `S 1 Main` always sends `1A 07 01`, `S 1 VFOB`
// never turns it off. On the IC-9700 / IC-9100 Hamlib also reads `0F` and
// `16 5A` twice after switching it (`icom_get_split_vfo`, called from
// `icom_set_func`, `icom.c:7583-7596`); we do not.
//
// Until 2026-12-26 `S 1 Main` / `S 1 Sub` were refused (`RPRT -11`) or sent
// `0F 01`, and `S 1 VFOB` in satellite mode sent `0F 01` with it still on.
//
// `I`, `X`, `s` and `v` in satellite mode: RigctldCommandHandler+SatelliteSplitWrites.

extension RigctldCommandHandler {

    /// `S` on a satellite-mode Icom: switches satellite mode as Hamlib does.
    ///
    /// - Returns: `true` when the command is complete (satellite mode
    ///   turned on, or already on with split on); `false` to go on with the
    ///   split write.
    func applySatelliteModeForSplit(_ icom: IcomCIVProtocol, enabled: Bool, transmit: VFO?) async throws -> Bool {
        let cachesState = icom.radioModel != .ic910h
        var active = false
        do {
            let read = try await icom.getFunction(.satelliteMode)
            active = cachesState && read
        } catch {
            // Hamlib ignores the read's result and keeps its cache.
            active = await icom.isSatelliteModeRouting
        }
        switch transmit {
        case .main?, .sub?:
            if !active {
                try await icom.setFunction(.satelliteMode, enabled: true)
                return true
            }
            return enabled
        case .a?, .b?:
            if active { try? await icom.setFunction(.satelliteMode, enabled: false) }
            return false
        case nil:
            return false
        }
    }
}
