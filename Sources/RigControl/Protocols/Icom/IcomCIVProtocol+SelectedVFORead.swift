import Foundation

// `07 D2`: which receiver (Main / Sub) the radio has selected.
//
// Hamlib registers `icom_get_vfo` only on the IC-7600, IC-7610, IC-7760,
// IC-7800 and IC-785x (`ic7600.c:335`, `ic7610.c:471`, `ic7760.c:459`,
// `ic7800.c:313`, `ic785x.c:459`; every other Icom has the line commented
// out, e.g. `ic9700.c:493`, `ic7100.c:392`; Hamlib `ba5c3640c`). It cannot
// report A/B, so the other models keep the last selection.
//
// At open Hamlib reads it (`rig.c:2180-2184`, "Trigger the initial current
// VFO retrieval") and makes the reading the current VFO, which is what
// later operations select again (`set_vfo_curr`). An operator who had Sub
// selected therefore stays on Sub. A failed read does not fail the open:
// Hamlib falls back to `RIG_VFO_CURR` (`rig.c:2186-2194`); this protocol
// falls back to its previous assumption, Main / VFO A.
//
// A NAK is retried once after a `03` read, as `icom_get_vfo` does for a
// radio waking from standby (IC-7760) or firmware without `07 D2`
// (IC-7800 before 3.10) (`icom.c:3027-3045`). Divergence: Hamlib then
// remembers the refusal for the handle (`no_get_vfo_set`, `rig.c:4313-4321`)
// and answers VFO A without I/O; here each read asks again and the
// controller falls back to its last selection.

extension IcomCIVProtocol: ReadsSelectedVFO {

    /// `07 D2`, Hamlib `S_BAND_SEL`.
    static let readSelectionSubcommand: UInt8 = 0xD2

    /// Whether this model reads its receiver selection with `07 D2`.
    var readsReceiverSelection: Bool {
        [.ic7600, .ic7610, .ic7760, .ic7800, .ic7850, .ic7851].contains(radioModel)
    }

    func selectedVFO() async throws -> VFO {
        guard readsReceiverSelection else {
            throw RigError.unsupportedOperation("CI-V receiver selection readback is unavailable")
        }
        return try await withCATTransaction {
            try await readSelectedVFOInTransaction()
        }
    }

    /// Reads `07 D2` and makes the reading ``currentVFO``, the VFO later
    /// selects restore to, as `rig_get_vfo` stores it
    /// (`rig_observe_current_vfo`, `rig.c:4306-4311`).
    func readSelectedVFOInTransaction() async throws -> VFO {
        var response = try await sendSelectionRead()
        if response.isNak {
            try await sendFrame(CIVFrame(to: civAddress, command: commandSet.readFrequencyCommand()))
            let frequency = try await receiveFrame()
            guard frequency.command == commandSet.readFrequencyCommand() else {
                throw RigError.commandFailed("Radio rejected the receiver selection read")
            }
            response = try await sendSelectionRead()
            if response.isNak {
                throw RigError.unsupportedOperation("CI-V receiver selection readback is unavailable")
            }
        }
        guard response.command == [CIVFrame.Command.selectVFO], response.data.count == 2,
              response.data[0] == Self.readSelectionSubcommand, response.data[1] <= 1 else {
            throw RigError.invalidResponse
        }
        currentVFO = response.data[1] == 0 ? .main : .sub
        return currentVFO
    }

    /// The `connect` step: reads the selection on the models above. Any
    /// failure (timeout, NAK, malformed reply) leaves ``currentVFO`` at
    /// `.a` and the connect succeeds.
    func readSelectedVFOAtConnect() async {
        guard readsReceiverSelection else { return }
        selectionReadAtConnect = try? await readSelectedVFOInTransaction()
        if selectionReadAtConnect == nil { currentVFO = .a }
    }

    private func sendSelectionRead() async throws -> CIVFrame {
        try await sendFrame(CIVFrame(
            to: civAddress, command: [CIVFrame.Command.selectVFO, Self.readSelectionSubcommand]))
        return try await receiveFrame()
    }
}
