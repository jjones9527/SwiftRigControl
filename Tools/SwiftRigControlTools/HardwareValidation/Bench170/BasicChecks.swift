import Foundation
import RigControl
import ValidationHelpers

// id, ifshift [1.5], refusals [1.6 5.5 5.6 7.2], health [3.7]

extension Bench {

    func identify() async throws {
        let hz = try await rig.frequency(cached: false)
        let mode = try await rig.mode(cached: false)
        record("frequency \(mhz(hz)) (\(hz) Hz), mode \(mode.rawValue)")
        pass("\(radio.model) answers on this port")
    }

    // MARK: - 1.5 IF shift

    func ifShift() async throws {
        // No IF shift on this radio (e.g. every bench Icom: no `14 04`
        // command, bench 2026-12-25): read and set must be refused unsent.
        guard radio.capabilities.supportsIFShift else {
            let before = await wire.writeCount
            do {
                _ = try await rig.ifShift()
                fail("ifShift() answered on a radio without IF shift")
            } catch {
                check(isUnsupported(error), "ifShift() refused (\(errorKind(error)))")
            }
            do {
                try await rig.setIFShift(50)
                fail("setIFShift(50) was accepted on a radio without IF shift")
            } catch {
                check(isUnsupported(error), "setIFShift(50) refused (\(errorKind(error)))")
            }
            let sent = await wire.writeCount - before
            check(sent == 0, "\(sent) bytes sent")
            return
        }
        let original: Int
        do {
            original = try await rig.ifShift()
        } catch where isUnsupported(error) {
            record("refused: \(error)")
            return
        }
        record("IF shift was \(original)")
        do {
            let mark = await wire.writes.count
            try await rig.setIFShift(50)
            // Icom level: 14 04 then the BCD code 0128.
            if isIcom {
                check(await wire.wrote([0x14, 0x04, 0x01, 0x28], since: mark), "set 50 sent 14 04 01 28 (code 128)")
            }
            let readBack = try await rig.ifShift()
            check(readBack == 50, "read back \(readBack) (expect 50); check the knob is centred")
            for bad in [101, -1] {
                let before = await wire.writeCount
                do {
                    try await rig.setIFShift(bad)
                    fail("setIFShift(\(bad)) was accepted")
                } catch {
                    let sent = await wire.writeCount - before
                    check(sent == 0, "setIFShift(\(bad)) refused (\(errorKind(error))), \(sent) bytes sent")
                }
            }
        } catch {
            fail("IF shift: \(error)")
        }
        do {
            try await rig.setIFShift(original)
            record("restored IF shift \(original)")
        } catch {
            fail("could not restore IF shift \(original): \(error)")
        }
    }

    // MARK: - 1.6 / 5.5 / 5.6 / 7.2 refusals

    func refusals() async throws {
        switch radio.manufacturer {
        case .elecraft:
            let channel = MemoryChannel(number: 1, frequency: 14_060_000, mode: .cw)
            try await expectRefusal("setMemoryChannel(1)") { try await $0.setMemoryChannel(channel) }
            try await expectRefusal("getMemoryChannel(1)") { _ = try await $0.getMemoryChannel(1) }
            try await expectRefusal("exportMemoryChannels(1...5)") { _ = try await $0.exportMemoryChannels(1...5) }
            try await expectRefusal("importMemoryChannels(one channel)") {
                _ = try await $0.importMemoryChannels(MemoryChannelSet([channel]))
            }
            do {
                let count = try await rig.memoryChannelCount()
                check(count == 0, "memoryChannelCount() = \(count) (expect 0)")
            } catch {
                fail("memoryChannelCount(): \(error)")
            }
        case .kenwood:
            let channel = MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm)
            try await expectRefusal("importMemoryChannels(one channel)") {
                _ = try await $0.importMemoryChannels(MemoryChannelSet([channel]))
            }
        default:
            note("refusals covers the K2 (1.6, 5.5, 5.6) and TH-D72A (7.2); nothing to check on \(radio.model)")
        }
    }

    private func expectRefusal(_ label: String, _ call: (RigController) async throws -> Void) async throws {
        let before = await wire.writeCount
        do {
            try await call(rig)
            fail("\(label) was not refused")
        } catch where isUnsupported(error) {
            let sent = await wire.writeCount - before
            check(sent == 0, "\(label) refused with unsupportedOperation, \(sent) bytes sent")
        } catch {
            fail("\(label) threw \(error), not unsupportedOperation")
        }
    }

    // MARK: - 3.7 health monitor

    func health() async throws {
        let seconds = Double(try options.int("--seconds", default: 60))
        let interval = Double(try options.int("--interval", default: 5))
        note("watch the radio: it must stay on VFO B / Sub, no flicker, no relay click")
        let mark = await wire.writes.count
        let events = Task { @MainActor [rig] in
            for await event in rig.events {
                if case .connectionStateChanged(let state) = event {
                    self.record("connection state \(state)")
                }
            }
        }
        await rig.startHealthMonitor(RigController.HealthMonitorConfiguration(heartbeatInterval: interval))
        record("health monitor started, heartbeat \(interval) s, running \(Int(seconds)) s")
        do {
            try await pause(seconds)
        } catch {
            note("interrupted early")
        }
        await rig.stopHealthMonitor()
        events.cancel()
        let probes = await wire.writes(since: mark)
        record("\(probes.count) writes during the run; first: \(probes.first.map(TracingTransport.hex) ?? "none")")
        if isIcom {
            let selects = await wire.civCommands(since: mark).filter { $0.first == 0x07 }
            let reads = selects.filter { $0.count == 2 && $0[1] == 0xD2 }
            if !reads.isEmpty { record("\(reads.count) `07 D2` band reads (a read, not a select)") }
            let real = selects.filter { !($0.count == 2 && $0[1] == 0xD2) }
            check(real.isEmpty, "no 07 select frame written by the probe (\(real.count) found\(real.isEmpty ? "" : ": " + real.map { TracingTransport.hex(Data($0)) }.joined(separator: ", ")))")
        } else {
            note("07 select check applies to Icom only")
        }
        check(!probes.isEmpty, "the probe ran (\(probes.count) writes)")
    }
}
