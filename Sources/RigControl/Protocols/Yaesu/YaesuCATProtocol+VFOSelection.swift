import Foundation

// MARK: - VFO selection (rigctld `V`) and the transmit VFO (`FT`)
//
// Hamlib master ba5c3640c selects the *receive* VFO per model:
//
// - `newcat_set_vfo` (`rigs/yaesu/newcat.c:1981-2125`) sends `VS0;` / `VS1;`
//   on every newcat model whose caps use it: FT-450 / FT-450D (`ft450.c:182`),
//   FT-950 (`ft950.c:274`), FT-2000 (`ft2000.c:304`), FTDX-9000 (`ft9000.c:185`),
//   FTDX-5000 (`ft5000.c:293`), FTDX-1200 (`ft1200.c:314`), FTDX-3000
//   (`ft3000.c:393`), FTDX-101D (`ftdx101.c:349`), FTDX-101MP
//   (`ftdx101mp.c:235`), FTDX-10 (`ftdx10.c:288`) and FT-710 (`ft710.c:275`);
//   the newcat command table lists `VS` for all of them (`newcat.c:595`).
// - FTX-1: `ftx1_set_vfo` sends `VS%d;` (`ftx1/ftx1_vfo.c:34-73`).
// - FT-991 / FT-991A: `ft991_set_vfo` only records the VFO and sends nothing
//   (`ft991.c:1230-1234`).
// - FT-891: no `set_vfo` in its caps, so `rig_set_vfo` answers
//   `-RIG_ENAVAIL` (`rig.c:4161-4164`).
//
// Through wave 6 `selectVFO` sent the `FT` transmit-VFO command instead, so
// `V Sub` on an FTDX-101D moved TX and left the receiver where it was.
// `FT` remains the split command on radios without `ST` (``setSplit(_:)``,
// the FT-991 split mode), now through ``selectTXVFOInTransaction(_:)``.
//
// Not modelled from `newcat_set_vfo`: the `IF;` (`newcat_get_vfo_mode`)
// read that leaves memory mode with `VM;` first, the frontend's `VS;` read
// that skips the write when the VFO is already selected (`rig.c:4144-4155`),
// and the skip while transmitting (`newcat.c:2003`).

extension YaesuCATProtocol {

    /// How ``selectVFO(_:)`` reaches the radio, per Hamlib's `set_vfo`.
    enum VFOSelectionStyle: Equatable {
        /// `VS0;` / `VS1;`, the receive VFO.
        case receiveVS
        /// Nothing is sent (FT-991 / FT-991A).
        case stateOnly
        /// No `set_vfo` (FT-891).
        case unavailable
        /// The `FT` transmit VFO; kept for adapters without a model profile.
        case transmitFT
    }

    /// The selection style for this radio's model profile.
    var vfoSelectionStyle: VFOSelectionStyle {
        switch receiverSettingsModel {
        case .ft991, .ft991a: return .stateOnly
        case .ft891: return .unavailable
        case nil: return .transmitFT
        default: return .receiveVS
        }
    }

    func selectVFOInTransaction(_ vfo: VFO) async throws {
        switch vfoSelectionStyle {
        case .receiveVS:
            try await sendSetCommand((vfo == .b || vfo == .sub) ? "VS1" : "VS0")
        case .stateOnly:
            return
        case .unavailable:
            throw RigError.unsupportedOperation("VFO selection is not available over CAT on the FT-891")
        case .transmitFT:
            try await selectTXVFOInTransaction(vfo)
        }
    }

    /// Selects the transmit VFO with `FT`, as Hamlib's `newcat_set_tx_vfo`.
    /// Split on radios without `ST` is this command (``setSplit(_:)``).
    ///
    /// - Parameter vfo: The VFO to transmit on.
    /// - Throws: `RigError.unsupportedOperation` where the radio has no `FT`.
    func selectTXVFOInTransaction(_ vfo: VFO) async throws {
        // The Yaesu newcat `FT` command has two encodings depending
        // on the radio family. On FT-950 / FT-2000 / FT-DX3000 /
        // FT-DX5000 / FT-DX1200 / FT-991(A) / FT-DX10 /
        // FT-DX101(D/MP), `FT0;` and `FT1;` *toggle* the TX
        // function, and `FT2;` / `FT3;` select VFO A / B — sending
        // `FT0;` on those radios where the operator meant "select
        // VFO A" would silently toggle TX-VFO assignment instead,
        // which is exactly the class of error the pre-fix code
        // could produce. On radios that use the classic 0/1
        // encoding (FT-710, FT-450), the offset does not apply.
        // FT-891 has no `FT` command at all per Hamlib
        // `newcat.c:516`.
        //
        // Reference: Hamlib `newcat_set_tx_vfo` (newcat.c:8164) and
        // the model-specific offset at newcat.c:8216-8222.
        guard quirks.supportsFTVFOSelection else {
            throw RigError.unsupportedOperation(
                "TX VFO selection via CAT is not supported by this Yaesu radio (FT command unavailable)"
            )
        }

        let digit: Character
        switch vfo {
        case .a, .main:
            digit = quirks.usesFT23ForVFOSelection ? "2" : "0"
        case .b, .sub:
            digit = quirks.usesFT23ForVFOSelection ? "3" : "1"
        }

        try await sendSetCommand("FT\(digit)")
    }
}

// MARK: - The receive VFO at connect

/// Hamlib's `rig_open` reads the current VFO through `get_vfo` once the
/// backend is open (`rig.c:2179-2183`); on newcat that is `VS;`
/// (`newcat_get_vfo`, `newcat.c:2149-2215`; FTX-1 `ftx1_get_vfo`). Here the
/// read runs on the models whose ``YaesuCATProtocol/selectedVFO()`` reads
/// `VS` (``YaesuCATProtocol/Quirks/supportsReceiveVFOSelection``), so
/// untargeted requests address the receiver the radio has selected instead
/// of assuming VFO A. Not done: the `IF;` memory-mode check that
/// `newcat_get_vfo` follows it with, and the FTDX-10, FT-2000 and FT-450 /
/// FT-450D, whose `VS` reads aren't enabled in their presets.
extension YaesuCATProtocol: ReadsVFOAtConnect {
    func establishVFOAtConnect() async -> VFO? {
        guard quirks.supportsReceiveVFOSelection, vfoSelectionStyle == .receiveVS else { return nil }
        return try? await selectedVFO()
    }
}
