import Foundation
import Testing
@testable import RigControl

/// `IcomSpectrumScopeAssembler`: Icom `27 00` waveform data, laid out as
/// `icom_parse_spectrum_frame` reads it (`rigs/icom/icom.c:9467-9687`,
/// Hamlib `ba5c3640c`). The bodies here are the bytes after `27 00`:
/// scope, division, divisions (BCD), then data.
@Suite struct IcomSpectrumScopeAssemblerTests {

    static let ic7300 = IcomSpectrumScopeCaps.forModel(.ic7300)!
    static let ic9700 = IcomSpectrumScopeCaps.forModel(.ic9700)!
    static let ic7610 = IcomSpectrumScopeCaps.forModel(.ic7610)!

    /// Hamlib's own fixture (`tests/testicomscope.c:85-150`): a Scroll-F
    /// sweep from -10 kHz (`00 00 01 00 F0`, the F marking a negative edge)
    /// to 40 kHz, in range.
    static let scrollFHeader: [UInt8] = [
        0x03,
        0x00, 0x00, 0x01, 0x00, 0xF0,
        0x00, 0x00, 0x04, 0x00, 0x00,
        0x00,
    ]

    static func bcd(_ value: Int) -> UInt8 { UInt8((value / 10) << 4 | value % 10) }

    /// USB: a header-only division 1, then the points in divisions of
    /// `divisionLength` (`testicomscope.c:126-141`).
    static func usbSweep(scope: UInt8 = 0, header: [UInt8], points: [UInt8],
                         divisionLength: Int = 50) -> [[UInt8]] {
        let divisions = 1 + (points.count + divisionLength - 1) / divisionLength
        var bodies = [[scope, 0x01, bcd(divisions)] + header]
        var sent = 0
        for division in 2...divisions {
            let chunk = Array(points[sent..<min(sent + divisionLength, points.count)])
            bodies.append([scope, bcd(division), bcd(divisions)] + chunk)
            sent += chunk.count
        }
        return bodies
    }

    /// LAN: the whole sweep in one division (`testicomscope.c:117-124`).
    static func lanSweep(scope: UInt8 = 0, header: [UInt8], points: [UInt8]) -> [UInt8] {
        [scope, 0x01, 0x01] + header + points
    }

    static func ramp(_ count: Int, max: Int) -> [UInt8] { (0..<count).map { UInt8($0 % (max + 1)) } }

    @Test func usbScrollFixedSweepWithNegativeLowerEdge() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let points = Self.ramp(475, max: 160)
        let bodies = Self.usbSweep(header: Self.scrollFHeader, points: points)
        #expect(bodies.count == 11)
        var sweeps: [ScopeFrame] = []
        for body in bodies {
            if let sweep = assembler.ingest(body) { sweeps.append(sweep) }
        }
        let sweep = try #require(sweeps.count == 1 ? sweeps.first : nil)
        #expect(sweep.mode == .scrollFixed)
        #expect(sweep.lowEdgeHz == -10_000)
        #expect(sweep.highEdgeHz == 40_000)
        #expect(sweep.spanHz == 50_000)
        #expect(sweep.centerHz == 15_000)
        #expect(sweep.amplitudes == points)
        #expect(sweep.maxAmplitude == 160)
        #expect(!sweep.isOutOfRange)
        #expect(sweep.receiver == .main)
    }

    @Test func lanSweepArrivesInOneDivision() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let points = Self.ramp(475, max: 160)
        let sweepResult = assembler.ingest(Self.lanSweep(header: Self.scrollFHeader, points: points))
        let sweep = try #require(sweepResult)
        #expect(sweep.lowEdgeHz == -10_000)
        #expect(sweep.highEdgeHz == 40_000)
        #expect(sweep.amplitudes == points)
    }

    /// Centre mode sends the centre and the half span; Hamlib doubles it
    /// (`icom.c:9576-9578`).
    @Test func centerModeSweep() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let header: [UInt8] = [0x00,
                               0x00, 0x00, 0x10, 0x14, 0x00,   // 14.100 MHz
                               0x00, 0x00, 0x05, 0x00, 0x00,   // +/- 50 kHz
                               0x00]
        let sweepResult = assembler.ingest(Self.lanSweep(header: header, points: Self.ramp(475, max: 160)))
        let sweep = try #require(sweepResult)
        #expect(sweep.mode == .center)
        #expect(sweep.centerHz == 14_100_000)
        #expect(sweep.spanHz == 100_000)
        #expect(sweep.lowEdgeHz == 14_050_000)
        #expect(sweep.highEdgeHz == 14_150_000)
    }

    @Test func fixedModeSweep() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let header: [UInt8] = [0x01,
                               0x00, 0x00, 0x00, 0x14, 0x00,   // 14.000 MHz
                               0x00, 0x00, 0x35, 0x14, 0x00,   // 14.350 MHz
                               0x00]
        let sweepResult = assembler.ingest(Self.lanSweep(header: header, points: Self.ramp(475, max: 160)))
        let sweep = try #require(sweepResult)
        #expect(sweep.mode == .fixed)
        #expect(sweep.lowEdgeHz == 14_000_000)
        #expect(sweep.highEdgeHz == 14_350_000)
        #expect(sweep.centerHz == 14_175_000)
    }

    /// An out-of-range single-division line omits the points (`icom.c:9535-9538`).
    @Test func outOfRangeSweepHasNoPoints() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        var header = Self.scrollFHeader
        header[0] = 0x01
        header[11] = 0x01
        let sweepResult = assembler.ingest(Self.lanSweep(header: header, points: []))
        let sweep = try #require(sweepResult)
        #expect(sweep.isOutOfRange)
        #expect(sweep.amplitudes.isEmpty)
    }

    /// The IC-905's 10 GHz band uses 6-byte frequencies: a 16-byte centre
    /// header, a 17-byte fixed one (`icom.c:9444-9465`).
    @Test func sixByteFrequencies() throws {
        let caps = try #require(IcomSpectrumScopeCaps.forModel(.ic905))
        var assembler = IcomSpectrumScopeAssembler(caps: caps)
        let center: [UInt8] = [0x00,
                               0x00, 0x00, 0x00, 0x10, 0x00, 0x01,   // 10.010 GHz
                               0x00, 0x00, 0x05, 0x00, 0x00,         // +/- 50 kHz
                               0x00]
        let aResult = assembler.ingest([0x00, 0x01, 0x01] + center)
        let a = try #require(aResult)
        #expect(a.centerHz == 10_010_000_000)
        #expect(a.spanHz == 100_000)

        let fixed: [UInt8] = [0x01,
                              0x00, 0x00, 0x00, 0x10, 0x00, 0x01,
                              0x00, 0x00, 0x50, 0x10, 0x00, 0x01,
                              0x01]
        let bResult = assembler.ingest([0x00, 0x01, 0x01] + fixed)
        let b = try #require(bResult)
        #expect(b.lowEdgeHz == 10_010_000_000)
        #expect(b.highEdgeHz == 10_010_500_000)
        #expect(b.isOutOfRange)
    }

    /// The IC-9700 and IC-7610 send the sub receiver's scope as `01`.
    @Test func dualScopeSweepsAreKeptApart() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic9700)
        let main = Self.usbSweep(scope: 0, header: Self.scrollFHeader, points: Self.ramp(475, max: 160))
        let sub = Self.usbSweep(scope: 1, header: Self.scrollFHeader, points: Array(repeating: 7, count: 475))
        var sweeps: [ScopeFrame] = []
        for (m, s) in zip(main, sub) {   // interleaved, as a dual scope sends them
            if let sweep = assembler.ingest(m) { sweeps.append(sweep) }
            if let sweep = assembler.ingest(s) { sweeps.append(sweep) }
        }
        #expect(sweeps.map(\.receiver) == [.main, .sub])
        #expect(sweeps.last?.amplitudes == Array(repeating: 7, count: 475))
    }

    @Test func subScopeIsDroppedOnSingleScopeRadios() {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        #expect(assembler.ingest(Self.lanSweep(scope: 1, header: Self.scrollFHeader,
                                               points: Self.ramp(475, max: 160))) == nil)
    }

    /// 689 points in 14 divisions of 50, after the header (IC-7610, `ic7610.c:174-181`).
    @Test func ic7610LineIsFifteenDivisions() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7610)
        let points = Self.ramp(689, max: 200)
        let bodies = Self.usbSweep(header: Self.scrollFHeader, points: points)
        #expect(bodies.count == 15)
        let sweeps = bodies.compactMap { assembler.ingest($0) }
        #expect(sweeps.count == 1)
        #expect(sweeps.first?.amplitudes == points)
        #expect(sweeps.first?.maxAmplitude == 200)
    }

    /// As Hamlib (`icom.c:9622-9684`): a lost middle division leaves zeros at
    /// its offset and the sweep is still delivered, marked as filled.
    @Test func missingDivisionIsZeroFilledAndMarked() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let points = Array(repeating: UInt8(7), count: 475)
        var bodies = Self.usbSweep(header: Self.scrollFHeader, points: points)
        bodies.remove(at: 5)   // division 6: points 200..<250
        let sweeps = bodies.compactMap { assembler.ingest($0) }
        let sweep = try #require(sweeps.count == 1 ? sweeps.first : nil)
        var expected = points
        expected.replaceSubrange(200..<250, with: repeatElement(0, count: 50))
        #expect(sweep.amplitudes == expected)
        #expect(sweep.filledRanges == [200..<250])
        #expect(sweep.isGapFilled)
    }

    /// Adjacent lost divisions are one range; separate ones stay separate.
    @Test func filledRangesMergeAdjacentDivisions() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let bodies = Self.usbSweep(header: Self.scrollFHeader, points: Self.ramp(475, max: 160))
        // Drop divisions 2, 3 and 7 (bodies 1, 2, 6).
        let kept = bodies.enumerated().filter { ![1, 2, 6].contains($0.offset) }.map(\.element)
        let sweeps = kept.compactMap { assembler.ingest($0) }
        let sweep = try #require(sweeps.first)
        #expect(sweep.filledRanges == [0..<100, 250..<300])
        #expect(sweep.amplitudes.count == 475)
    }

    /// Divisions out of order land at their own offsets (`icom.c:9641-9661`).
    @Test func outOfOrderDivisionsAreReassembled() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let points = Self.ramp(475, max: 160)
        var bodies = Self.usbSweep(header: Self.scrollFHeader, points: points)
        bodies.swapAt(3, 4)
        let sweeps = bodies.compactMap { assembler.ingest($0) }
        let sweep = try #require(sweeps.first)
        #expect(sweep.amplitudes == points)
        #expect(!sweep.isGapFilled)
    }

    /// Hamlib fires only at the last division (`icom.c:9663`): a sweep whose
    /// last division is lost is not delivered, and the next one is.
    @Test func lostLastDivisionDropsTheSweep() {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let bodies = Self.usbSweep(header: Self.scrollFHeader, points: Self.ramp(475, max: 160))
        #expect(bodies.dropLast().compactMap { assembler.ingest($0) }.isEmpty)
        let next = bodies.compactMap { assembler.ingest($0) }
        #expect(next.count == 1)
        #expect(next.first?.isGapFilled == false)
    }

    /// A division that would overrun the line is refused and the sweep kept
    /// (`icom.c:9648-9656`).
    @Test func overrunningDivisionIsIgnored() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let points = Self.ramp(475, max: 160)
        var bodies = Self.usbSweep(header: Self.scrollFHeader, points: points)
        bodies.insert([0x00, 0x11, 0x11] + Array(repeating: 1, count: 30), at: 5)  // 450 + 30 > 475
        let sweeps = bodies.compactMap { assembler.ingest($0) }
        let sweep = try #require(sweeps.first)
        #expect(sweep.amplitudes == points)
    }

    /// A whole sweep is not marked.
    @Test func wholeSweepHasNoFilledRanges() throws {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        let sweep = assembler.ingest(Self.lanSweep(header: Self.scrollFHeader, points: Self.ramp(475, max: 160)))
        let lan = try #require(sweep)
        #expect(lan.filledRanges.isEmpty)
    }

    @Test func malformedDataIsIgnored() {
        var assembler = IcomSpectrumScopeAssembler(caps: Self.ic7300)
        #expect(assembler.ingest([0x00, 0x01]) == nil)                    // too short
        #expect(assembler.ingest([0x00, 0x02, 0x01, 0x00]) == nil)        // division > divisions
        #expect(assembler.ingest([0x00, 0x1A, 0x11]) == nil)              // not BCD
        #expect(assembler.ingest([0x00, 0x01, 0x01, 0x07] + Array(repeating: 0, count: 11)) == nil)   // mode 7
        #expect(assembler.ingest([0x00, 0x02, 0x11, 1, 2, 3]) == nil)     // no header first
    }

    @Test func onlyHamlibScopeModelsHaveCaps() {
        let withScope: Set<IcomRadioModel> = [.ic7300, .ic7300mk2, .ic705, .ic7610, .ic7760,
                                              .ic7850, .ic7851, .ic905, .ic9700, .icr8600]
        for model in IcomRadioModel.allCases {
            #expect((IcomSpectrumScopeCaps.forModel(model) != nil) == withScope.contains(model), "\(model)")
        }
    }
}
