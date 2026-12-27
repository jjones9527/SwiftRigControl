import Foundation
import RigControl
import ValidationHelpers

// mem-export [5.1 5.3 5.4 6.1 7.1], mem-import [5.2 5.4], mem-read [6.1 8.9]

extension Bench {

    func describe(_ c: MemoryChannel) -> String {
        var parts = ["ch \(c.number)", mhz(c.frequency), c.mode.rawValue]
        if let v = c.name { parts.append("name \"\(v)\"") }
        if let v = c.dataMode { parts.append("data \(v)") }
        if let v = c.filterSelection { parts.append("filter \(v)") }
        if let v = c.toneFrequency { parts.append("tone \(v)") }
        if let v = c.toneSqelchFrequency { parts.append("tsql \(v)") }
        if let v = c.dcsCode { parts.append("dcs \(v)") }
        if let v = c.crossToneMode { parts.append("cross \(v.rawValue)") }
        if let v = c.duplexOffset { parts.append("offset \(v)") }
        if let v = c.splitEnabled { parts.append("split \(v)") }
        if let v = c.txFrequency { parts.append("tx \(mhz(v))") }
        if let v = c.skipScan { parts.append("skip \(v)") }
        if let v = c.lockout { parts.append("lockout \(v)") }
        if let v = c.powerLevel { parts.append("power \(v)") }
        return parts.joined(separator: ", ")
    }

    // MARK: - Export

    func memoryExport() async throws {
        let numbers = try options.range("--channels")
        let report: MemoryExportReport
        do {
            report = try await rig.exportMemoryChannels(numbers)
        } catch where isUnsupported(error) {
            record("refused: \(error)")
            return
        }
        for channel in report.channelSet.channels { record(describe(channel)) }
        for skipped in report.skipped { record("skipped ch \(skipped.number): \(skipped.error)") }
        if !report.notVisited.isEmpty { fail("not visited: \(report.notVisited)") }
        pass("exported \(report.channelSet.count) channels, \(report.skipped.count) skipped (blank)")

        if let out = options.string("--out") {
            try report.channelSet.jsonData().write(to: URL(fileURLWithPath: out))
            record("saved the set to \(out)")
        }
        if let old = options.string("--diff") {
            let saved = try MemoryChannelSet(jsonData: Data(contentsOf: URL(fileURLWithPath: old)))
            var ignoring: Set<MemoryChannelField> = []
            for name in (options.string("--ignore") ?? "").split(separator: ",") {
                guard let field = MemoryChannelField(rawValue: String(name)) else {
                    throw BenchError.usage("unknown field \(name); one of \(MemoryChannelField.allCases.map(\.rawValue).joined(separator: ","))")
                }
                ignoring.insert(field)
            }
            let diff = saved.diff(to: report.channelSet, ignoring: ignoring)
            for c in diff.added { record("diff added: \(describe(c))") }
            for c in diff.removed { record("diff removed: \(describe(c))") }
            for c in diff.changed {
                record("diff ch \(c.number) changed \(c.fields.map(\.rawValue)): was [\(describe(c.old))] now [\(describe(c.new))]")
            }
            check(diff.isEmpty, "diff against \(old) ignoring \(ignoring.map(\.rawValue).sorted()) is empty")
        }
    }

    // MARK: - Import (writes)

    func memoryImport() async throws {
        guard let path = options.string("--in") else { throw BenchError.usage("--in is required") }
        let set = try MemoryChannelSet(jsonData: Data(contentsOf: URL(fileURLWithPath: path)))
        for channel in set.channels { record("will write \(describe(channel))") }
        // Never clears: clearingUnlistedChannels stays nil.
        let report: MemoryImportReport
        do {
            report = try await rig.importMemoryChannels(set, options: MemoryImportOptions(onFailure: .continueAndReport))
        } catch where isUnsupported(error) {
            record("refused: \(error)")
            return
        }
        for n in report.written { record("written ch \(n)") }
        for f in report.failed { record("failed ch \(f.number): \(f.error)") }
        if !report.skipped.isEmpty { record("not attempted: \(report.skipped)") }
        record("written \(report.written.count), failed \(report.failed.count)")
        note("check the channel on the radio, and (IC-7100) that the radio is left in VFO mode")
        if let current = try? await rig.frequency(cached: false) { record("VFO frequency now \(mhz(current))") }
    }

    // MARK: - Read one channel

    func memoryRead() async throws {
        guard let n = options.string("--channel").flatMap(Int.init) else { throw BenchError.usage("bad --channel") }
        do {
            let channel: MemoryChannel
            if let bankName = options.string("--bank") {
                guard let bank = IcomMemoryBank.allCases.first(where: { "\($0)" == bankName.lowercased() }) else {
                    throw BenchError.usage("--bank one of \(IcomMemoryBank.allCases.map { "\($0)" })")
                }
                guard let icom = await icom() else { throw BenchError.usage("--bank needs an Icom radio") }
                channel = try await icom.getMemoryChannel(n, bank: bank)
            } else if let bandName = options.string("--band") {
                guard let band = IcomMemoryBand.allCases.first(where: { "\($0)" == bandName }) else {
                    throw BenchError.usage("--band one of \(IcomMemoryBand.allCases.map { "\($0)" })")
                }
                guard let icom = await icom() else { throw BenchError.usage("--band needs an Icom radio") }
                channel = try await icom.getMemoryChannel(n, band: band)
            } else {
                channel = try await rig.getMemoryChannel(n)
            }
            record(describe(channel))
            pass("read channel \(n); compare with the radio, raw 1A 00 reply is in the trace")
        } catch RigError.commandFailed(let message) {
            record("channel \(n) commandFailed (\(message)): blank channel")
        } catch where isUnsupported(error) {
            record("refused: \(error)")
        }
    }
}
