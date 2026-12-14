import Foundation

// FTX-1 antenna-tuner start (RIG_OP_TUNE).
//
// Hamlib `ftx1_vfo_op` (`rigs/yaesu/ftx1/ftx1_vfo.c`, upstream `bdd8272`)
// sends `AC123;` when the active antenna's tuner type is ATAS and `AC103;`
// otherwise (external-port start, which also drives INT / INT(FAST)). The
// tuner type is read from the radio on every call:
//
//   Field head without SPA-1: general tuner select `EX030104`
//     (0 = option / external, 1 = ATAS)   (`ftx1_ext.c:299-320`)
//   Otherwise: active HF antenna `EX030704` (0 = ANT1, 1 = ANT2), then the
//     per-antenna type `EX030701` / `EX030702`
//     (0 INT, 1 INT FAST, 2 EXT, 3 ATAS)  (`ftx1_ext.c:327-340`)
//
// Hamlib detects the head once at open (`PC;` head digit, then `VE4;` for
// the SPA-1). We hold no open-time state, so the same two queries run here.
// Like Hamlib, any failed read falls back to `AC103;` instead of failing
// the operation (`ftx1_vfo.c`, `default (including read failure)`).

extension YaesuCATProtocol {

    /// The `AC` command that starts a tune cycle on the FTX-1.
    func ftx1TuneCommand() async -> String {
        do {
            // Resync after an exchange that stopped early, so its late EX
            // read-back can't answer the tuner-type reads (Hamlib 72d2200d2,
            // `ftx1_get_ex_menu`, ftx1_ext.c:408-458@c615128f2). Done before
            // our PC; head read, which Hamlib does once at open.
            try await ftx1Settle()
            return try await ftx1EffectiveTunerIsATAS() ? "AC123" : "AC103"
        } catch {
            return "AC103"
        }
    }

    private func ftx1EffectiveTunerIsATAS() async throws -> Bool {
        var head: FTX1PowerHead?
        try? await sendCommand("PC")
        if let reply = try? await receiveResponse() {
            head = try? Self.parseFTX1Power(reply).head
        }

        // VE4 answers on an SPA-1 only; a field head without it uses the
        // general tuner select.
        if head == .field, try await !ftx1HasSPA1() {
            return try await ftx1ExtendedMenu(group: 3, section: 1, item: 4) == 1
        }

        let antenna = try await ftx1ExtendedMenu(group: 3, section: 7, item: 4)
        let type = try await ftx1ExtendedMenu(group: 3, section: 7, item: antenna == 1 ? 2 : 1)
        return type == 3
    }

    /// `ftx1_detect_spa1`: any `VE4…` reply means the amplifier answered.
    private func ftx1HasSPA1() async throws -> Bool {
        do {
            try await sendCommand("VE4")
            let reply = try await receiveResponse()
            return reply.count >= 4 && reply.hasPrefix("VE4")
        } catch RigError.timeout {
            return false
        }
    }

    /// Reads one `EX` menu value (`ftx1_get_ex_menu`).
    private func ftx1ExtendedMenu(group: Int, section: Int, item: Int) async throws -> Int {
        let prefix = String(format: "EX%02d%02d%02d", group, section, item)
        try await sendCommand(prefix)
        let reply = try await receiveResponse()
        guard reply.hasPrefix(prefix) else { throw RigError.invalidResponse }
        let digits = reply.dropFirst(prefix.count)
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(digits) else {
            throw RigError.invalidResponse
        }
        return value
    }
}
