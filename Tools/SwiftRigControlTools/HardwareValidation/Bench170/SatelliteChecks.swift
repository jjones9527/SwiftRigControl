import Foundation
import RigControl
import ValidationHelpers

// doppler [8.7], ptt-latency [8.3] (KEYS), sat-tx [8.8] (KEYS)
//
// Only ptt-latency and sat-tx call setPTT(true); both are gated in
// Bench170Main.gate on RIGCONTROL_PTT_CONFIRM naming the radio.

extension Bench {

    private func readMainSub(_ label: String) async -> (main: UInt64?, sub: UInt64?) {
        let main = try? await rig.frequency(vfo: .main, cached: false)
        let sub = try? await rig.frequency(vfo: .sub, cached: false)
        let selected = (try? await rig.currentVFO()).map { "\($0)" } ?? "?"
        record("\(label): Main \(main.map(mhz) ?? "?"), Sub \(sub.map(mhz) ?? "?"), selected \(selected)")
        return (main, sub)
    }

    // MARK: - 8.7 doppler

    func doppler() async throws {
        let downlink = UInt64(try options.int("--downlink", default: 145_900_000))
        let uplink = UInt64(try options.int("--uplink", default: 435_100_000))
        let seconds = max(2, try options.int("--seconds", default: 30))
        let pair = SatelliteFrequencyPair(uplink: uplink, downlink: downlink)

        let satWasOn = (try? await rig.getFunction(.satelliteMode)) ?? false
        let before = await readMainSub("before (SAT \(satWasOn ? "on" : "off"))")
        do {
            try await rig.prepareSatelliteOperation()
            record("prepareSatelliteOperation() done: check SAT shows on the display")
            _ = await readMainSub("after prepare")

            let zero = try DopplerCorrection(nominal: pair, rangeRate: 0)
            try await rig.applyDopplerCorrection(zero)
            let after = await readMainSub("after range rate 0")
            check(after.main == zero.receiveFrequency, "Main = downlink \(mhz(zero.receiveFrequency))")
            check(after.sub == zero.transmitFrequency, "Sub = uplink \(mhz(zero.transmitFrequency))")
            note("check Main is still the selected band on the display")

            var tracker = DopplerTracker(nominal: pair)
            for tick in 0..<seconds {
                let rate = 6_000 - 12_000 * Double(tick) / Double(seconds - 1)
                if let c = try tracker.update(rangeRate: rate) {
                    try await rig.applyDopplerCorrection(c)
                    record(String(format: "t+%d range rate %+.0f m/s: sent rx %@ (%+lld), tx %@ (%+lld)",
                                  tick, rate, mhz(c.receiveFrequency), c.receiveShift,
                                  mhz(c.transmitFrequency), c.transmitShift))
                } else {
                    record(String(format: "t+%d range rate %+.0f m/s: below the update policy, nothing sent", tick, rate))
                }
                try await pause(1)
            }
            _ = await readMainSub("after the pass")
            pass("simulated pass applied")
        } catch {
            fail("doppler: \(error)")
        }

        if options.has("--leave-sat-on") {
            note("SAT left on (--leave-sat-on); turn it off after sat-tx")
            return
        }
        if satWasOn {
            note("SAT was on before the run; left on")
            return
        }
        do {
            try await rig.setFunction(.satelliteMode, enabled: false)
            record("SAT mode turned off")
        } catch {
            fail("could not turn SAT off: \(error)")
        }
        // Best effort: put the dials back (SAT off rearranges the bands).
        if let main = before.main { do { try await rig.setFrequency(main, vfo: .main) } catch { note("Main not restored: \(error)") } }
        if let sub = before.sub { do { try await rig.setFrequency(sub, vfo: .sub) } catch { note("Sub not restored: \(error)") } }
        _ = await readMainSub("restored")
    }

    // MARK: - keying helpers

    /// Unkeys, retrying once, and reports whether PTT reads off.
    private func unkeyForSure() async {
        for attempt in 1...2 {
            do {
                try await rig.setPTT(false)
                return
            } catch {
                fail("unkey attempt \(attempt): \(error) — UNKEY BY HAND if the radio is still transmitting")
            }
        }
    }

    private func timed(_ label: String, _ call: () async throws -> Void) async throws -> Double {
        let start = Date()
        try await call()
        let ms = Date().timeIntervalSince(start) * 1000
        record(String(format: "%@ took %.1f ms", label, ms))
        return ms
    }

    // MARK: - 8.3 ptt-latency (KEYS)

    func pttLatency() async throws {
        var listening = false
        do {
            try await rig.startUnsolicitedUpdates()
            listening = true
            record("listening for unsolicited updates")
        } catch where isUnsupported(error) {
            record("refused: \(error) (measuring without the listener)")
        }
        var unkeyTimes: [Double] = []
        do {
            for round in 1...3 {
                _ = try await timed("round \(round) key") { try await rig.setPTT(true) }
                try await pause(2)
                unkeyTimes.append(try await timed("round \(round) unkey") { try await rig.setPTT(false) })
                try await pause(1)
            }
        } catch {
            fail("ptt-latency: \(error)")
        }
        await unkeyForSure()
        if let on = try? await rig.isPTTEnabled() { check(!on, "PTT reads off at the end") }
        if listening { await rig.stopUnsolicitedUpdates() }
        if !unkeyTimes.isEmpty {
            record(String(format: "unkey times: %@ ms (expect no more than ~20 ms of added wait)",
                          unkeyTimes.map { String(format: "%.1f", $0) }.joined(separator: ", ")))
        }
    }

    // MARK: - 8.8 sat-tx (KEYS)

    func satelliteTransmit() async throws {
        guard (try? await rig.getFunction(.satelliteMode)) == true else {
            fail("SAT is not on; run `doppler --leave-sat-on` first")
            return
        }
        let expected = try options.uplinkBand()
        let start = await readMainSub("before")
        guard let downlink = start.main, let uplink = start.sub else {
            fail("could not read Main / Sub; not keying")
            return
        }
        // In SAT the IC-9700 transmits on Sub. Key only when Sub reads in the
        // band the caller named: on 2026-12-25 a failed setup step left the
        // other band as uplink and the radio keyed into the wrong port.
        guard expected.range.contains(uplink) else {
            fail("refused: Sub (transmit) reads \(mhz(uplink)), not in --uplink-band \(expected.rawValue) "
                 + "(\(mhz(expected.range.lowerBound))-\(mhz(expected.range.upperBound))); not keying")
            return
        }
        // The IC-9700 keeps one RF power setting per band and `14 0A` reads the
        // selected band's, which in SAT is normally Main, not the transmit band.
        let selected = (try? await rig.currentVFO()).map { "\($0)" } ?? "?"
        guard let power = try? await rig.power() else {
            fail("could not read the RF power setting; not keying")
            return
        }
        record("about to key: transmit (Sub) \(mhz(uplink)) in \(expected.rawValue); RF power setting "
               + "\(power)% read from the selected band (\(selected)); check the Sub band's power on the display")
        note("keying in 3 s; Ctrl-C now to stop without keying")
        try await pause(3)  // throws on Ctrl-C, before anything is keyed
        do {
            _ = try await timed("key") { try await rig.setPTT(true) }
            record("keyed: check it transmits on Sub")
            try await pause(1)
            for step in 1...2 {
                let pair = SatelliteFrequencyPair(uplink: uplink + UInt64(500 * step), downlink: downlink)
                let c = try DopplerCorrection(nominal: pair, rangeRate: 0)
                _ = try await timed("retune uplink +\(500 * step) Hz while keyed") { try await rig.applyDopplerCorrection(c) }
                let keyed = try await rig.isPTTEnabled()
                check(keyed, "still keyed after uplink retune \(step)")
                try await pause(1.5)
            }
            try await pause(0.5)
            _ = try await timed("unkey") { try await rig.setPTT(false) }
        } catch {
            fail("sat-tx: \(error)")
        }
        await unkeyForSure()
        do {
            let on = try await rig.isPTTEnabled()
            check(!on, "PTT reads off")
        } catch {
            fail("isPTTEnabled after unkey: \(error)")
        }
        do {
            try await rig.setSatelliteFrequencies(receive: downlink, transmit: uplink)
            record("uplink restored to \(mhz(uplink))")
        } catch {
            fail("uplink not restored: \(error)")
        }
        if options.has("--leave-sat-on") {
            note("SAT left on")
        } else {
            do {
                try await rig.setFunction(.satelliteMode, enabled: false)
                record("SAT mode turned off")
            } catch {
                fail("could not turn SAT off: \(error)")
            }
        }
    }
}
