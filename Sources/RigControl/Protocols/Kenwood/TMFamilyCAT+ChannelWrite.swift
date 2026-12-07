import Foundation

// MARK: - Native channel write (tmd710_set_channel, tmd710.c:2282)
//
// TM-D710(G) and TM-V71(A). Two commands, `ME` (the whole record, `tmd710_push_me`,
// tmd710.c:872) then `MN` (the name, `tmd710_set_memory_name`, tmd710.c:920):
//
//   ME %03d,%010.0f,<step>,<shift>,<rev>,<tone>,<ct>,<dcs>,<tone:2>,<ct:2>,<dcs:3>,%08d,<mode>,%010.0f,0,<lockout>
//   MN %03d,<name, 8 characters at most>
//
// Everything the record needs must be exact, each failure RPRT -1 and before any I/O:
// the tuning step must be one of the table's entries (so 0 never is), the tone and CTCSS
// numbers are indexes in the 42-entry list (looked up when the TONE / TSQL function is
// on or the value is not 0), the DCS number an index in `common_dcs_list`, and the
// mode FM, FMN or AM. TONE, TSQL and REV come from the channel's function list. The
// channel is not checked against the chan_list here (Hamlib does not either);
// the name is always written, empty or not.

extension TMFamilyCAT: SupportsNativeChannelWrite {

    /// Writes a channel through the radio's own Hamlib `set_channel` routine (see ``SupportsNativeChannelWrite``).
    public func writeNativeChannel(_ channel: NativeChannel) async throws {
        guard let step = Self.tuningSteps.firstIndex(of: channel.tuningStep) else {
            throw RigError.invalidParameter("Unsupported tuning step \(channel.tuningStep)")  // tmd710.c:1651
        }
        let shift = ["None": 0, "+": 1, "-": 2][channel.shift] ?? 0
        let tones = Array(KenwoodChannelTables.kenwood42CTCSS.prefix(42))
        let toneOn = channel.functions.contains("TONE")
        let ctOn = channel.functions.contains("TSQL")
        var toneNumber = 0
        if toneOn || channel.ctcssTone != 0 {
            guard let index = tones.firstIndex(of: channel.ctcssTone) else {
                throw RigError.invalidParameter("Unsupported tone")  // tmd710.c:1315
            }
            toneNumber = index
        }
        var ctNumber = 0
        if ctOn || channel.ctcssSquelch != 0 {
            guard let index = tones.firstIndex(of: channel.ctcssSquelch) else {
                throw RigError.invalidParameter("Unsupported tone")
            }
            ctNumber = index
        }
        var dcs = 0, dcsNumber = 0
        if channel.dcsSquelch != 0 {
            guard let index = KenwoodChannelTables.commonDCS.firstIndex(of: channel.dcsSquelch) else {
                throw RigError.invalidParameter("Unsupported DCS code")  // tmd710.c:1480
            }
            (dcs, dcsNumber) = (1, index)
        }
        guard let mode = ["FM", "FMN", "AM"].firstIndex(of: channel.mode) else {
            throw RigError.invalidParameter("Unsupported mode '\(channel.mode)'")  // tmd710.c:1597
        }

        let record = String(format: "ME %03d,%010.0f,%d,%d,%d,%d,%d,%d,%02d,%02d,%03d,%08d,%d,%010.0f,%d,%d",
                            channel.number, channel.frequency, step, shift, channel.functions.contains("REV") ? 1 : 0,
                            toneOn ? 1 : 0, ctOn ? 1 : 0, dcs, toneNumber, ctNumber, dcsNumber, channel.offset, mode,
                            channel.txFrequency, 0, channel.skip ? 1 : 0)
        try await withCATTransaction {
            try await sendChannelCommand(record)
            try await sendChannelCommand(String(format: "MN %03d,", channel.number) + String(channel.name.prefix(8)))
        }
    }

    /// One `kenwood_transaction` with a reply buffer: `?`, `N` or `E` is a refusal.
    private func sendChannelCommand(_ command: String) async throws {
        try await sendCommand(command)
        let reply = try await receiveResponse()
        guard !["?", "N", "E"].contains(reply) else { throw RigError.commandFailed("Radio rejected \(command)") }
    }
}
