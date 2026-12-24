import Testing
@testable import RigControl

/// The IC-9700 hardware-test preconditions (`IC9700Preconditions`), without
/// a radio.
@Suite struct IC9700PreconditionsTests {

    /// The 2026-12-24 bench state: Sub on 145 MHz blocks a Main tune to 2 m.
    @Test(arguments: [UInt64(145_000_000), 144_174_000])
    func subOn2mBlocksAMain2mTune(_ target: UInt64) throws {
        let reason = try #require(IC9700Preconditions.subBlocksMainTune(subHz: 145_500_000, mainTarget: target))
        #expect(reason.contains("Sub is on 2 m"))
        #expect(reason.contains("Put Sub on another band"))
    }

    @Test(arguments: [UInt64(435_000_000), 1_296_000_000])
    func subOnAnotherBandDoesNotBlock(_ sub: UInt64) {
        #expect(IC9700Preconditions.subBlocksMainTune(subHz: sub, mainTarget: 145_000_000) == nil)
    }

    @Test func subOn70cmBlocksAMain70cmTune() {
        #expect(IC9700Preconditions.subBlocksMainTune(subHz: 435_000_000, mainTarget: 446_000_000) != nil)
    }

    @Test func dvBlocksModeSets() throws {
        let reason = try #require(IC9700Preconditions.modeBlocksModeSets(.dstar))
        #expect(reason.contains("Switch Main to FM or SSB"))
    }

    @Test(arguments: [Mode.fm, .usb, .lsb, .cw, .am, .dataUSB])
    func otherModesDoNotBlock(_ mode: Mode) {
        #expect(IC9700Preconditions.modeBlocksModeSets(mode) == nil)
    }
}
