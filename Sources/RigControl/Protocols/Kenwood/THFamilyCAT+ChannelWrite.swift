import Foundation

// MARK: - Native channel write (th_set_channel, th.c:2221)
//
// TH-F6A and TH-F7E. The request word follows the chan_list row exactly as
// `th_get_channel` does (see `THFamilyCAT+ChannelRead.swift`), with `MW`/`CW`/`VW`
// in place of `MR`/`CR`/`VR`:
//
//   MW 0,%03d | MW 0,I-%d | MW 0,L%d | MW 0,U%d | MW 0,PR[%d] | CW 0,%d | VW %X
//
// followed, for a row that declares both FLAG and DCSSQL (the memory rows), by
//   ,<freq:11>,<step hex>,<shift>,<rev>,<tone>,<ctcss>,<dcs>,<tone:2>,<ctcss:2>,<dcs:3>,<offset:9>,<mode><lockout>
// with the request right-aligned in 8 columns and the lockout (`,0` or `,1`) in 10,
// exactly as `%8s` and `%10s` print them (so the radio sees runs of spaces). Any other
// row writes the short form `,<freq>,<step>,<shift>,<rev>,<tone>,<ctcss>,,<tone:2>,,<ctcss:2>,<offset>`.
// Checks, in Hamlib's order, each answering RPRT -1: the step is the first table entry
// not below the channel's (past the end if none), the tone and DCS must be in their
// lists, and the mode in the radio's mode table. The CTCSS squelch lookup tests the
// *tone* index for failure (th.c:2284), so an unknown squelch tone is written as 00,
// and the DCS number is looked up from the squelch code. A simplex memory 0 row or a
// call channel with a transmit frequency then gets `MW 1,...,<freq>,<step>` (`CW 1,`),
// and a memory row gets `MNA <ch>,<name>` (`MNA I-<n>,` for the information channels),
// written even when the name is empty. Every reply must not be `?`, `N` or `E`.

extension THFamilyCAT: SupportsNativeChannelWrite {

    /// Writes a channel through the radio's own Hamlib `set_channel` routine (see ``SupportsNativeChannelWrite``).
    public func writeNativeChannel(_ channel: NativeChannel) async throws {
        let rows = HamlibChannelManifest.entries["Kenwood TH-F6A"] ?? []
        let step = Self.tuningSteps.firstIndex(where: { channel.tuningStep <= $0 }) ?? Self.tuningSteps.count
        let shift = ["None": 0, "+": 1, "-": 2][channel.shift] ?? 0
        let reverse = channel.functions.contains("REV") ? 1 : 0

        let tones = KenwoodChannelTables.kenwood42CTCSS
        var tone = 0, toneNumber = 8
        if channel.ctcssTone != 0 {
            guard let index = tones.firstIndex(of: channel.ctcssTone) else {
                throw RigError.invalidParameter("Unsupported CTCSS tone")  // th.c:2274
            }
            (tone, toneNumber) = (1, index + 1)
        }
        var ctcss = 0, ctcssNumber = 8
        if channel.ctcssSquelch != 0 {
            (ctcss, ctcssNumber) = (1, (tones.firstIndex(of: channel.ctcssSquelch) ?? -1) + 1)  // th.c:2284 bug kept
        }
        var dcs = 0, dcsNumber = 0
        if channel.dcsCode != 0 || channel.dcsSquelch != 0 {
            guard let index = KenwoodChannelTables.commonDCS.firstIndex(of: channel.dcsSquelch) else {
                throw RigError.invalidParameter("Unsupported DCS code")  // th.c:2299
            }
            (dcs, dcsNumber) = (1, index)
        }

        guard let index = rows.firstIndex(where: { channel.number >= $0.first && channel.number <= $0.last }) else {
            throw NativeChannelError.invalidConfiguration
        }
        let row = rows[index]
        let nextType = index + 1 < rows.count ? rows[index + 1].type : ""
        let number = channel.number - row.first
        let request: String
        var name: String?
        switch row.type {
        case "MEM":
            request = nextType == "PRIO" ? "MW 0,I-\(number)" : String(format: "MW 0,%03d", number)
            name = channel.name
        case "EDGE": request = "MW 0," + (nextType == "EDGE" ? "L" : "U") + "\(number)"
        case "PRIO": request = row.first == row.last ? "MW 0,PR" : "MW 0,PR\(number + 1)"
        case "CALL": request = "CW 0,\(number)"
        case "BAND": request = "VW " + String(number, radix: 16, uppercase: true)
        default: throw RigError.invalidParameter("Unsupported channel type \(row.type)")
        }

        let hasFlags = row.caps.contains("FLAG")
        let lockout = hasFlags ? ",\(channel.skip ? 1 : 0)" : ""
        let frequency = String(format: "%011lld", Int64(channel.frequency))
        let offset = String(format: "%09lld", Int64(abs(channel.offset)))
        let frame: String
        if hasFlags && row.caps.contains("DCSSQL") {
            guard let mode = Self.channelModes.firstIndex(of: channel.mode) else {
                throw RigError.invalidParameter("Unsupported mode '\(channel.mode)'")  // th.c:2423
            }
            frame = Self.padLeft(request, 8) + ",\(frequency),\(String(step, radix: 16, uppercase: true)),\(shift),\(reverse),\(tone),\(ctcss),\(dcs),"
                + String(format: "%02d,%02d,%03d", toneNumber, ctcssNumber, dcsNumber) + ",\(offset),\(mode)" + Self.padLeft(lockout, 10)
        } else {
            frame = "\(request),\(frequency),\(String(step, radix: 16, uppercase: true)),\(shift),\(reverse),\(tone),\(ctcss),,"
                + String(format: "%02d,,%02d", toneNumber, ctcssNumber) + ",\(offset)" + lockout
        }

        try await withCATTransaction {
            try await sendChannelCommand(frame)
            if channel.txFrequency != 0, (row.type == "MEM" && row.first == 0) || row.type == "CALL" {
                var transmit = Array(request)
                transmit[3] = "1"  // th.c:2473 (`mr_extra` is empty on these models)
                let txFrame = String(transmit) + String(format: ",%011lld,", Int64(channel.txFrequency))
                    + String(step, radix: 16, uppercase: true)
                try await sendChannelCommand(txFrame)
            }
            if let name {
                let prefix = nextType == "PRIO" ? "MNA I-\(number)" : String(format: "MNA %03d", number)
                try await sendChannelCommand(prefix + "," + name)
            }
        }
    }

    private static func padLeft(_ text: String, _ width: Int) -> String {
        String(repeating: " ", count: max(0, width - text.count)) + text
    }

    /// One `kenwood_transaction` with a reply buffer: the radio echoes the command, and `?`, `N` or `E` is a refusal.
    private func sendChannelCommand(_ command: String) async throws {
        try await sendCommand(command)
        let reply = try await receiveResponse()
        guard !["?", "N", "E"].contains(reply) else { throw RigError.commandFailed("Radio rejected \(command)") }
    }
}
