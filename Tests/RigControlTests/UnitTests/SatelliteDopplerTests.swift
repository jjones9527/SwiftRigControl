import Foundation
import Testing
@testable import RigControl

/// Doppler arithmetic, transponder mapping and retune thresholds.
///
/// Expected values are hand-computed with c = 299 792 458 m/s:
/// v/c at 7 km/s = 2.334948e-5, so 145.900 MHz shifts by 3 406.7 Hz and
/// 435.000 MHz by 10 157.0 Hz.
@Suite struct SatelliteDopplerTests {

    // MARK: - Doppler

    @Test func recedingDownlinkIsHeardLow() throws {
        #expect(try DopplerCorrection.receiveFrequency(forDownlink: 145_900_000, rangeRate: 7_000) == 145_896_593)
        #expect(try DopplerCorrection.receiveFrequency(forDownlink: 435_000_000, rangeRate: 7_000) == 434_989_843)
    }

    @Test func approachingDownlinkIsHeardHigh() throws {
        #expect(try DopplerCorrection.receiveFrequency(forDownlink: 145_900_000, rangeRate: -7_000) == 145_903_407)
        #expect(try DopplerCorrection.receiveFrequency(forDownlink: 435_000_000, rangeRate: -7_000) == 435_010_157)
    }

    @Test func uplinkIsPreCompensatedTheOtherWay() throws {
        #expect(try DopplerCorrection.transmitFrequency(forUplink: 435_000_000, rangeRate: 7_000) == 435_010_157)
        #expect(try DopplerCorrection.transmitFrequency(forUplink: 145_900_000, rangeRate: -7_000) == 145_896_593)
    }

    @Test func zeroRangeRateLeavesNominal() throws {
        let pair = SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000)
        let c = try DopplerCorrection(nominal: pair, rangeRate: 0)
        #expect(c.receiveFrequency == 436_795_000)
        #expect(c.transmitFrequency == 145_850_000)
        #expect(c.receiveShift == 0 && c.transmitShift == 0)
    }

    @Test func correctionCombinesBothSides() throws {
        let pair = SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000)
        let c = try DopplerCorrection(nominal: pair, rangeRate: -6_200)
        #expect(c.receiveFrequency == 436_804_033)
        #expect(c.transmitFrequency == 145_846_984)
        #expect(c.receiveShift == 9_033)
        #expect(c.transmitShift == -3_016)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity, 100_001, -150_000])
    func invalidRangeRateIsRejected(rate: Double) {
        #expect(throws: RigError.self) {
            try DopplerCorrection.receiveFrequency(forDownlink: 145_900_000, rangeRate: rate)
        }
        #expect(throws: RigError.self) {
            try DopplerCorrection(nominal: SatelliteFrequencyPair(uplink: 1, downlink: 1), rangeRate: rate)
        }
    }

    @Test func rangeRateFromStateVectors() {
        let approaching = DopplerCorrection.rangeRate(
            relativePosition: SIMD3(1_000_000, 0, 0), relativeVelocity: SIMD3(-3_000, 6_000, 0))
        #expect(approaching == -3_000)
        let receding = DopplerCorrection.rangeRate(
            relativePosition: SIMD3(3_000, 4_000, 0), relativeVelocity: SIMD3(3, 4, 7))
        #expect(abs(receding - 5) < 1e-12)
        #expect(DopplerCorrection.rangeRate(relativePosition: .zero, relativeVelocity: SIMD3(1, 1, 1)) == 0)
    }

    // MARK: - Transponders

    private static let inverting = try! LinearTransponder(
        uplink: 435_030_000...435_060_000, downlink: 145_950_000...145_980_000, isInverting: true)
    private static let straight = try! LinearTransponder(
        uplink: 145_900_000...145_950_000, downlink: 435_800_000...435_850_000, isInverting: false)

    @Test func invertingTransponderMapsTheOppositeEdge() {
        let t = Self.inverting
        #expect(t.uplinkFrequency(forDownlink: 145_950_000) == 435_060_000)
        #expect(t.uplinkFrequency(forDownlink: 145_980_000) == 435_030_000)
        #expect(t.uplinkFrequency(forDownlink: 145_960_000) == 435_050_000)
        #expect(t.downlinkFrequency(forUplink: 435_050_000) == 145_960_000)
        #expect(t.frequencies(forDownlink: 145_960_000)
                == SatelliteFrequencyPair(uplink: 435_050_000, downlink: 145_960_000))
    }

    @Test func nonInvertingTransponderKeepsTheOffset() {
        let t = Self.straight
        #expect(t.uplinkFrequency(forDownlink: 435_810_000) == 145_910_000)
        #expect(t.downlinkFrequency(forUplink: 145_950_000) == 435_850_000)
    }

    @Test func outOfPassbandIsNil() throws {
        #expect(Self.inverting.uplinkFrequency(forDownlink: 145_949_999) == nil)
        #expect(Self.inverting.downlinkFrequency(forUplink: 435_060_001) == nil)
        #expect(Self.straight.frequencies(forDownlink: 435_850_001) == nil)
        // Narrower uplink than downlink: the top of the downlink has no partner.
        let uneven = try LinearTransponder(
            uplink: 435_000_000...435_010_000, downlink: 145_900_000...145_920_000, isInverting: true)
        #expect(uneven.uplinkFrequency(forDownlink: 145_910_000) == 435_000_000)
        #expect(uneven.uplinkFrequency(forDownlink: 145_915_000) == nil)
    }

    @Test func degeneratePassbandIsRejected() {
        #expect(throws: RigError.self) {
            try LinearTransponder(uplink: 1...1, downlink: 1...2, isInverting: false)
        }
    }

    @Test func invertingTransponderSwapsSidebands() {
        #expect(Self.inverting.uplinkMode(forDownlinkMode: .usb) == .lsb)
        #expect(Self.inverting.uplinkMode(forDownlinkMode: .cw) == .cwR)
        #expect(Self.inverting.uplinkMode(forDownlinkMode: .fm) == .fm)
        #expect(Self.straight.uplinkMode(forDownlinkMode: .usb) == .usb)
    }

    // MARK: - Tracker

    private static let fmPair = SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000)

    @Test func firstSampleAlwaysRetunes() throws {
        var tracker = DopplerTracker(nominal: Self.fmPair, policy: .fm)
        #expect(try tracker.update(rangeRate: 0) != nil)
        #expect(tracker.lastCorrection?.rangeRate == 0)
    }

    /// At 436.795 MHz 1 kHz is 686 m/s of range-rate change; at 145.850 MHz
    /// it is 2 055 m/s. The receive side therefore crosses `.fm` first.
    @Test func retunesOnlyWhenAThresholdIsCrossed() throws {
        var tracker = DopplerTracker(nominal: Self.fmPair, policy: .fm)
        _ = try tracker.update(rangeRate: 0)
        #expect(try tracker.update(rangeRate: 600) == nil)       // rx 874 Hz
        let moved = try #require(try tracker.update(rangeRate: 700))  // rx 1 020 Hz
        #expect(moved.receiveFrequency == 436_793_980)
        // Measured from the last returned correction, not the first.
        #expect(try tracker.update(rangeRate: 1_300) == nil)    // 874 Hz further
        #expect(try tracker.update(rangeRate: 1_400) != nil)
    }

    @Test func transmitThresholdAloneTriggers() throws {
        var tracker = DopplerTracker(
            nominal: Self.fmPair, policy: DopplerUpdatePolicy(receiveThreshold: 1_000_000, transmitThreshold: 100))
        _ = try tracker.update(rangeRate: 0)
        #expect(try tracker.update(rangeRate: 200) == nil)      // tx 97 Hz
        #expect(try tracker.update(rangeRate: 210) != nil)      // tx 102 Hz
    }

    @Test func nominalChangeForcesARetune() throws {
        var tracker = DopplerTracker(nominal: Self.fmPair, policy: .fm)
        _ = try tracker.update(rangeRate: 100)
        tracker.nominal.downlink += 5
        #expect(try tracker.update(rangeRate: 100)?.nominal.downlink == 436_795_005)
    }

    @Test func resetForcesARetune() throws {
        var tracker = DopplerTracker(nominal: Self.fmPair, policy: .linear)
        _ = try tracker.update(rangeRate: 100)
        #expect(try tracker.update(rangeRate: 100) == nil)
        tracker.reset()
        #expect(tracker.lastCorrection == nil)
        #expect(try tracker.update(rangeRate: 100) != nil)
    }

    @Test func zeroThresholdRetunesEverySample() throws {
        var tracker = DopplerTracker(
            nominal: Self.fmPair, policy: DopplerUpdatePolicy(receiveThreshold: 0, transmitThreshold: 0))
        _ = try tracker.update(rangeRate: 100)
        #expect(try tracker.update(rangeRate: 100) != nil)
    }

    @Test func invalidSampleLeavesTheTrackerAlone() throws {
        var tracker = DopplerTracker(nominal: Self.fmPair)
        let first = try tracker.update(rangeRate: 10)
        #expect(throws: RigError.self) { try tracker.update(rangeRate: .nan) }
        #expect(tracker.lastCorrection == first)
    }
}
