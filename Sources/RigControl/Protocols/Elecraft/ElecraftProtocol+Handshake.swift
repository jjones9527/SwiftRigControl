import Foundation

// MARK: - Connect / disconnect handshake
//
// `elecraft_open` saves the `K2` extension level and selects K22, saves the
// `AI` mode and turns it off; `elecraft_close` puts both back
// (`rigs/kenwood/elecraft.c:170-190`, `380-393`, `407-434` at Hamlib
// ba5c3640c). We send `AI` first and `K2` second; Hamlib sends them the
// other way round with the model probes in between.
//
// Two deliberate differences from Hamlib:
//
// - The saved values outlive a reconnect. Hamlib re-reads both on every
//   open (`elecraft.c:170`, `174`, `380`, `389`), so an open after a close
//   whose restore failed saves its own `K22` / `AI0` as the operator's
//   settings. `RigController`'s health monitor reconnects by disconnect
//   then connect (`RigController+Health.swift`), which hits exactly that
//   case when the link drops. Here a value is captured only while nothing
//   is saved and cleared only by a restore that worked.
// - The K2 reads `K2;` and selects `K20;` (see `saveK2ExtensionLevel`) but
//   never gets the `K22;` filter probe (Hamlib `k2.c:563-712`), keeps an
//   unverified `AI0;` and restores with plain writes: the K2's `AI` bytes
//   are hardware-verified (ROADMAP 5.8.1); the `K2;` / `K20;` pair (wave 7,
//   2026-12-28) is mock-tested only.

extension ElecraftProtocol {

    /// Saves the `AI` digit read at connect unless one is already saved.
    func captureAutoInfoMode(_ mode: Character?) {
        if savedAutoInfoMode == nil { savedAutoInfoMode = mode }
    }

    /// Turns auto-info off with `AI0;`.
    ///
    /// Hamlib sends it through `kenwood_set_trn`, which is
    /// `kenwood_transaction(rig, "AI0", NULL, 0)` (`kenwood.c:5938`): the set
    /// is followed by `ID;` and the reply is read (`kenwood.c:451-474`), which
    /// also drains any auto-info frame still in flight. `elecraft_open`
    /// ignores the result (`elecraft.c:392`), so only a failed write is an
    /// error here. The K2 keeps the plain write it was verified with.
    ///
    /// - Throws: The transport's error if `AI0;` can't be written.
    func sendAutoInfoOff() async throws {
        try await sendCommand("AI0")
        guard !isK2 else { return }
        try? await confirmSetCommand("AI0")
    }

    /// Reads the `K2` extension level and selects K22, as `elecraft_open`
    /// does (`elecraft.c:170-190` at ba5c3640c), so `PC` carries the range
    /// digit (`PCnnnr`). Hamlib does this for every Elecraft but the XG3;
    /// here only for ``usesK3PowerForm`` radios, the ones whose RFPOWER
    /// needs it.
    ///
    /// The connect fails, as Hamlib's open does (`elecraft.c:176-181`), when
    /// `K2;` isn't answered with `K20` to `K23`. Running on in basic mode
    /// instead isn't safe: the `PC` reads accept both forms, but every power
    /// write (`setPower`, `setK3PowerFraction`) sends the K22-only `PCnnnr`.
    /// Hamlib keeps going for a three-character `K2x` it doesn't recognise
    /// and sends `K22;` with nothing to restore (`elecraft.c:506-527`);
    /// that's the stuck-in-K22 case this avoids, so any unknown reply fails.
    /// A `K22;` failure is ignored, as Hamlib ignores it (`elecraft.c:184-190`).
    ///
    /// - Throws: `RigError.timeout` if the radio doesn't answer `K2;`,
    ///   `RigError.commandFailed` for any other reply.
    func selectExtendedMode() async throws {
        guard usesK3PowerForm else { return }
        try await sendCommand("K2")
        let reply: String
        do {
            reply = try await receiveResponse()
        } catch RigError.timeout {
            throw RigError.timeout
        } catch {
            throw RigError.commandFailed(
                "No valid K2 extension-level reply; not selecting K22 extended mode")
        }
        guard reply.utf8.count == 3, reply.hasPrefix("K2"),
              let digit = reply.last, ("0"..."3").contains(digit) else {
            throw RigError.commandFailed(
                "Unexpected K2 extension-level reply \"\(reply);\"; not selecting K22 extended mode")
        }
        if savedExtensionLevel == nil { savedExtensionLevel = digit }
        try? await sendSetCommand("K22")
    }

    /// K2 only: saves the `K2` extension level and selects `K20`, the basic
    /// mode every K2 parser here expects.
    ///
    /// Hamlib's K2 open saves the level (`elecraft.c:170-181` at
    /// ba5c3640c), passes through `K22` for its filter probe and ends at
    /// `K20` (`k2_mdfw_rest`, `k2.c:681-712`); `elecraft_close` restores the
    /// saved level (`elecraft.c:411-421`). The probe in between (cycling
    /// modes and filters) isn't done here, so the bytes are `K2;` then
    /// `K20;`, a plain write with the K2's 100 ms gap.
    ///
    /// Unlike Hamlib, a missing or malformed `K2;` reply doesn't fail the
    /// connect: the K2's connect is hardware-verified without this read, and
    /// with nothing saved there is nothing to restore. `K20;` then isn't
    /// sent either, leaving the radio as it was.
    func saveK2ExtensionLevel() async throws {
        guard isK2 else { return }
        try await sendCommand("K2")
        guard let reply = try? await receiveResponse(),
              reply.utf8.count == 3, reply.hasPrefix("K2"),
              let digit = reply.last, ("0"..."3").contains(digit) else { return }
        if savedExtensionLevel == nil { savedExtensionLevel = digit }
        try await sendSetCommand("K20")
    }

    /// Puts back the `K2` level and then the `AI` mode, in
    /// `elecraft_close`'s order (`elecraft.c:411-431`), clearing each only
    /// when its restore worked. Errors are otherwise ignored, as Hamlib
    /// ignores them.
    ///
    /// Hamlib verifies both restores with `ID;` (`kenwood_transaction` with
    /// no reply buffer; `K22` is exempt, `kenwood.c:433`), so on the K3
    /// family "worked" means the radio answered. That matters when the
    /// radio is off but the USB serial adapter isn't: the writes succeed
    /// and nothing hears them. The K2 restores with a plain write, as it
    /// always has, so there "worked" means the write went out.
    func restoreOperatorSettings() async {
        guard await transport.isOpen else { return }
        if let level = savedExtensionLevel, await sendRestore("K2\(level)") {
            savedExtensionLevel = nil
        }
        if let mode = savedAutoInfoMode, await sendRestore("AI\(mode)") {
            savedAutoInfoMode = nil
        }
    }

    /// Sends one restore command; true when it went through.
    private func sendRestore(_ command: String) async -> Bool {
        do {
            if isK2 {
                try await sendCommand(command)
            } else {
                try await sendSetCommand(command)
            }
            return true
        } catch {
            return false
        }
    }
}
