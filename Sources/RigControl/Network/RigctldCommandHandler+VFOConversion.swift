import Foundation

// VFO names, including `MainA` ... `SubB`, moved out of
// RigctldCommandHandler.swift to keep it under the 500-line cap.
// No behaviour change.

extension RigctldCommandHandler {

    // MARK: - VFO Conversion

    /// Hamlib's `MainA` ... `SubB` VFO names (`misc.c` `vfo_str`), as a band
    /// and that band's VFO A / B.
    static let bandVFOTokens: [String: (Band, VFO)] = [
        "MainA": (.main, .a), "MainB": (.main, .b), "SubA": (.sub, .a), "SubB": (.sub, .b),
    ]

    /// `V MainA` / `MainB` / `SubA` / `SubB`: the band select then the A / B
    /// select on the IC-9100 / IC-910H, measured with rigctl at `ba5c3640c`
    /// against `simic9100` / `simic910`: `V SubA` sends `07 D1`, `07 00`;
    /// `V MainB` `07 D0`, `07 01`; `V SubB` `07 D1`, `07 01`
    /// (`ic9700_set_vfo`, `ic9700.c:594-645`). The IC-9700 the same outside
    /// satellite mode (measured 2026-12-26 against a CI-V fake; until then
    /// `RPRT -1`). In satellite mode `ic9700_set_vfo` refuses them
    /// (`ic9700.c:558-576`): `RPRT -1` with nothing sent on the IC-9100 and
    /// IC-9700 (`selectBandVFO(band:vfo:)`). Other radios keep `RPRT -1`:
    /// what Hamlib answers there depends on the backend (the Icom backend
    /// sends the same two selects to any model, `icom.c:3267-3310`, which a
    /// radio without Main / Sub refuses; the dummy accepts the names).
    func selectBandVFO(band: Band, vfo: VFO, token: String) async throws {
        guard let icom = await rigController.rawProtocol as? IcomCIVProtocol,
              IcomCIVProtocol.bandSeparateFromVFOModels.contains(icom.radioModel)
                || icom.radioModel == .ic9700 else {
            throw RigError.invalidParameter("Unknown VFO: \(token)")
        }
        try await rigController.selectIcomBandVFO(icom, band: band, vfo: vfo)
    }

    func parseVFO(_ vfoStr: String) throws -> VFO {
        let normalized = vfoStr.uppercased()

        switch normalized {
        case "VFOA", "A": return .a
        case "VFOB", "B": return .b
        case "MAIN": return .main
        case "SUB": return .sub
        default:
            throw RigError.invalidParameter("Unknown VFO: \(vfoStr)")
        }
    }
}
