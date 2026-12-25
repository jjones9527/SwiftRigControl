import Foundation

// MARK: - Native channel read (th_get_channel, th.c:1899)
//
// TH-F6A and TH-F7E. The request depends on the chan_list row the channel falls in
// (`rig_lookup_mem_caps`, first match), and on the row after it for two of them:
//
//   MEM   `MR 0,%03d`, or `MR 0,I-%d` when the next row is PRIO (the information channels)
//   EDGE  `MR 0,L%d` when the next row is EDGE too, else `MR 0,U%d`
//   PRIO  `MR 0,PR` for a single channel, else `MR 0,PR%d` (numbered from 1)
//   CALL  `CR 0,%d`
//   BAND  `VR %X`
//
// (`mr_extra` is empty on these two models; other TH/TM backends insert `0, `.)
// The reply repeats the request, then comma-separated: frequency, step (hex index
// into the tuning-step table), shift, reverse, tone, CTCSS, DCS, tone number,
// CTCSS number, DCS number, offset, mode, and an optional lockout. Hamlib
// indexes `thf6_ctcss_list` / `common_dcs_list` with the numbers directly (its own
// comment says "01..42", the code does not subtract). A simplex memory or call
// channel then gets a second read with the band digit set to 1 for the transmit
// frequency; a successful reply is a split even if its fields do not scan. The
// name is `MNA <channel>`. A VFO target is RIG_ENIMPL, a channel outside the list
// RIG_ECONF, and `read_only = 0` RIG_ENIMPL after the read (refused before it here).
// The radio's `N` to the read (an empty channel) is RIG_ENAVAIL in kenwood_transaction
// (th.c:2012, kenwood.c:578-586); through v1.6.0 it was reported as a garbled reply.
// The lockout field is the skip flag (th.c:2059).

extension THFamilyCAT: SupportsNativeChannelRead {

    /// Reads a channel through the radio's own Hamlib `get_channel` routine (see ``SupportsNativeChannelRead``).
    public func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel {
        guard isMemory else { throw NativeChannelError.notImplemented }
        guard let channel = try await readChannelContents(number) else {
            throw RigError.unsupportedOperation("Channel \(number) is empty")  // RIG_ENAVAIL
        }
        return channel
    }

    /// `th_get_channel` for channel `number`, nil for an empty channel (the radio's `N`).
    func readChannelContents(_ number: Int) async throws -> NativeChannel? {
        let rows = HamlibChannelManifest.entries["Kenwood TH-F6A"] ?? []
        guard let index = rows.firstIndex(where: { number >= $0.first && number <= $0.last }) else {
            throw NativeChannelError.invalidConfiguration
        }
        let row = rows[index]
        let nextType = index + 1 < rows.count ? rows[index + 1].type : ""
        let channel = number - row.first
        var description = ""
        let request: String
        switch row.type {
        case "MEM":
            request = nextType == "PRIO" ? "MR 0,I-\(channel)" : String(format: "MR 0,%03d", channel)
        case "EDGE":
            let prefix = nextType == "EDGE" ? "L" : "U"
            request = "MR 0,\(prefix)\(channel)"
            description = "\(prefix)\(channel)"
        case "PRIO":
            if row.first == row.last {
                request = "MR 0,PR"
                description = "Pr"
            } else {
                request = "MR 0,PR\(channel + 1)"
                description = "Pr\(channel + 1)"
            }
        case "CALL":
            request = "CR 0,\(channel)"
            description = number == row.first ? "Call V" : number == row.last ? "Call U" : "Call"
        case "BAND":
            request = "VR " + String(channel, radix: 16, uppercase: true)
            description = "BAND " + String(channel, radix: 16, uppercase: true)
        default:
            throw RigError.invalidParameter("Unsupported channel type \(row.type)")
        }

        return try await withCATTransaction { () -> NativeChannel? in
            try await sendCommand(request)
            let reply = try await receiveResponse()
            if reply == "N" { return nil }
            let fields = try Self.channelFields(reply, request: request)
            guard fields.count >= 12, row.caps.contains("DCSSQL") else { throw RigError.invalidResponse }  // th.c:2024
            guard let frequency = Double(fields[0]), let step = Int(fields[1], radix: 16),
                  let shift = Int(fields[2]), let reverse = Int(fields[3]), let tone = Int(fields[4]),
                  let ctcss = Int(fields[5]), let dcs = Int(fields[6]), let toneIndex = Int(fields[7]),
                  let ctcssIndex = Int(fields[8]), let dcsIndex = Int(fields[9]), var offset = Double(fields[10]),
                  let modeIndex = Int(fields[11]), Self.channelModes.indices.contains(modeIndex) else {
                throw RigError.invalidResponse
            }
            var result = NativeChannel(number: number, frequency: frequency)
            result.name = description
            if reverse != 0 { result.functions.append("REV") }
            result.tuningStep = Self.tuningSteps.indices.contains(step) ? Self.tuningSteps[step] : 0
            result.skip = fields.count > 12 && (Int(fields[12]) ?? 0) != 0
            result.mode = Self.channelModes[modeIndex]
            result.width = Self.normalPassband[result.mode] ?? 0
            switch shift {
            case 1: result.shift = "+"
            case 2: result.shift = "-"; offset = -offset
            default: break
            }
            result.offset = Int(offset)
            let tones = KenwoodChannelTables.kenwood42CTCSS
            if tone != 0, tones.indices.contains(toneIndex) { result.ctcssTone = tones[toneIndex] }
            if ctcss != 0, tones.indices.contains(ctcssIndex) { result.ctcssSquelch = tones[ctcssIndex] }
            if dcs != 0, KenwoodChannelTables.commonDCS.indices.contains(dcsIndex) {
                result.dcsCode = KenwoodChannelTables.commonDCS[dcsIndex]
                result.dcsSquelch = result.dcsCode
            }

            if shift == 0, (row.type == "MEM" && row.first == 0) || row.type == "CALL" {
                var transmit = Array(request)
                transmit[3] = "1"
                try? await sendCommand(String(transmit))
                if let reply = try? await receiveResponse(),
                   !["?", "N", "E"].contains(reply) {
                    let txFields = try? Self.channelFields(reply, request: String(transmit))
                    result.split = true
                    result.txFrequency = txFields?.first.flatMap(Double.init) ?? frequency
                }
            }

            if result.name.isEmpty {
                let nameRequest = nextType == "PRIO" ? "MNA I-\(channel)" : String(format: "MNA %03d", channel)
                try await sendCommand(nameRequest)
                let reply = try await receiveResponse()
                guard !["?", "N", "E"].contains(reply) else { throw RigError.commandFailed("Radio rejected \(nameRequest)") }
                result.name = String(reply.dropFirst(nameRequest.count + 1).prefix(8))
            }
            return result
        }
    }

    /// The comma-separated values after the request the radio repeats.
    static func channelFields(_ reply: String, request: String) throws -> [String] {
        guard reply.hasPrefix(request + ",") else { throw RigError.invalidResponse }
        return reply.dropFirst(request.count + 1).split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    }

    /// `thf6_mode_table` / `thf7_mode_table`.
    static let channelModes = ["FM", "WFM", "AM", "LSB", "USB", "CW"]

    /// `rig_passband_normal` from the filter list: FM 12 kHz, WFM 150 kHz, AM 9 kHz, SSB and CW 3 kHz.
    static let normalPassband = ["FM": 12000, "WFM": 150_000, "AM": 9000, "LSB": 3000, "USB": 3000, "CW": 3000]

    /// The tuning-step table, `0` to `b` (thf6a.c:210).
    static let tuningSteps = [5000, 6250, 8330, 9000, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100_000]
}
