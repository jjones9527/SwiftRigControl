import Foundation
import Testing
@testable import RigControl

/// `RigController` satellite helpers against the IC-9700 mock (exact CI-V
/// frames) and the dummy radio.
@Suite struct SatelliteDopplerControllerTests {

    private static func frame(_ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xA2, 0xE0] + body + [0xFD])
    }

    private static func ic9700() async throws -> (RigController, MockTransport) {
        let mock = MockTransport()
        let rig = try RigController(radio: .Icom.ic9700(), transport: mock)
        try await rig.connect()
        await mock.reset()
        return (rig, mock)
    }

    /// SO-50 at −6.2 km/s: receive 436.804033 MHz, transmit 145.846984 MHz.
    private static let correction = try! DopplerCorrection(
        nominal: SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000), rangeRate: -6_200)

    @Test func ic9700WritesMainThenSubAndSelectsMainAgain() async throws {
        let (rig, mock) = try await Self.ic9700()
        #expect(try await rig.defaultSatelliteRouting() == .mainReceiveSubTransmit)

        try await rig.applyDopplerCorrection(Self.correction)

        #expect(await mock.recordedWrites == [
            Self.frame([0x07, 0xD0]),
            Self.frame([0x05, 0x33, 0x40, 0x80, 0x36, 0x04]),   // 436.804033 MHz
            Self.frame([0x07, 0xD1]),
            Self.frame([0x05, 0x84, 0x69, 0x84, 0x45, 0x01]),   // 145.846984 MHz
            Self.frame([0x07, 0xD0]),
        ])
    }

    @Test func ic9700UpdatesNeverKeyTheRadio() async throws {
        let (rig, mock) = try await Self.ic9700()
        var tracker = DopplerTracker(nominal: Self.correction.nominal, policy: .linear)
        for rate in stride(from: -7_000.0, through: 7_000, by: 1_000) {
            if let c = try tracker.update(rangeRate: rate) {
                try await rig.applyDopplerCorrection(c)
            }
        }
        let writes = await mock.recordedWrites
        #expect(writes.count == 15 * 5)
        #expect(!writes.contains { $0.count > 4 && $0[4] == 0x1C }, "A PTT frame was sent")
        #expect(writes.last == Self.frame([0x07, 0xD0]))
    }

    @Test func ic9700PrepareEntersSatelliteMode() async throws {
        let (rig, mock) = try await Self.ic9700()
        try await rig.prepareSatelliteOperation()
        #expect(await mock.recordedWrites == [Self.frame([0x16, 0x5A, 0x01])])
    }

    @Test func ic9700PrepareForSplitABUsesSplit() async throws {
        let (rig, mock) = try await Self.ic9700()
        try await rig.prepareSatelliteOperation(routing: .splitAB)
        #expect(await mock.recordedWrites == [Self.frame([0x0F, 0x01])])
    }

    @Test func cancelledTaskSendsNothing() async throws {
        let (rig, mock) = try await Self.ic9700()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await rig.applyDopplerCorrection(Self.correction)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await mock.recordedWrites.isEmpty)
    }

    // MARK: - IC-9100 / IC-910H

    /// Their VFO cases are A / B on the selected band, so a Main / Sub routing
    /// writes each band with a band select: the IC-9700's frames, in or out
    /// of satellite mode. Until this change: `07 00`, `05 rx`, `07 01`,
    /// `05 tx`, `07 00`, both frequencies on one band.
    private static func mainSubAB(_ radio: RadioDefinition) async throws
        -> (RigController, MockTransport, ([UInt8]) -> Data) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let address = await (try #require(await rig.rawProtocol as? IcomCIVProtocol)).civAddress
        try await rig.connect()
        await mock.reset()
        return (rig, mock, { Data([0xFE, 0xFE, address, 0xE0] + $0 + [0xFD]) })
    }

    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()], [false, true])
    func mainSubABRadiosWriteEachBand(radio: RadioDefinition, prepared: Bool) async throws {
        let (rig, mock, frame) = try await Self.mainSubAB(radio)
        #expect(try await rig.defaultSatelliteRouting() == .mainReceiveSubTransmit)
        if prepared {
            try await rig.prepareSatelliteOperation()
            await mock.reset()
        }

        try await rig.applyDopplerCorrection(Self.correction)

        #expect(await mock.recordedWrites == [
            frame([0x07, 0xD0]),
            frame([0x05, 0x33, 0x40, 0x80, 0x36, 0x04]),
            frame([0x07, 0xD1]),
            frame([0x05, 0x84, 0x69, 0x84, 0x45, 0x01]),
            frame([0x07, 0xD0]),
        ])
    }

    /// Sub receive, Main transmit: Sub is selected again at the end.
    @Test func ic9100SubReceiveSelectsSubAgain() async throws {
        let (rig, mock, frame) = try await Self.mainSubAB(.Icom.ic9100())
        try await rig.setSatelliteFrequencies(
            receive: 436_804_033, transmit: 145_846_984, routing: SatelliteVFORouting(receive: .sub, transmit: .main))
        #expect(await mock.recordedWrites == [
            frame([0x07, 0xD1]), frame([0x05, 0x33, 0x40, 0x80, 0x36, 0x04]),
            frame([0x07, 0xD0]), frame([0x05, 0x84, 0x69, 0x84, 0x45, 0x01]), frame([0x07, 0xD1]),
        ])
    }

    /// Satellite mode on: IC-9100 `16 5A 01`, IC-910H `1A 07 01`.
    @Test(arguments: [(RadioDefinition.Icom.ic9100(), [UInt8(0x16), 0x5A, 0x01]),
                      (.Icom.ic910H(), [0x1A, 0x07, 0x01])])
    func mainSubABPrepareEntersSatelliteMode(radio: RadioDefinition, body: [UInt8]) async throws {
        let (rig, mock, frame) = try await Self.mainSubAB(radio)
        try await rig.prepareSatelliteOperation()
        #expect(await mock.recordedWrites == [frame(body)])
    }

    /// `.splitAB` keeps VFO A / B on the selected band.
    @Test func ic9100SplitABRoutingWritesAB() async throws {
        let (rig, mock, frame) = try await Self.mainSubAB(.Icom.ic9100())
        try await rig.applyDopplerCorrection(Self.correction, routing: .splitAB)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x00]), frame([0x05, 0x33, 0x40, 0x80, 0x36, 0x04]),
            frame([0x07, 0x01]), frame([0x05, 0x84, 0x69, 0x84, 0x45, 0x01]), frame([0x07, 0x00]),
        ])
    }

    // MARK: - Dummy

    @Test func dummySplitRadioTunesAAndB() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        #expect(try await rig.defaultSatelliteRouting() == .splitAB)

        try await rig.prepareSatelliteOperation()
        try await rig.applyDopplerCorrection(Self.correction)

        #expect(try await rig.isSplitEnabled())
        #expect(try await rig.frequency(vfo: .a, cached: false) == 436_804_033)
        #expect(try await rig.frequency(vfo: .b, cached: false) == 145_846_984)
        #expect(try await rig.isPTTEnabled() == false)
    }

    @Test func radioWithoutASecondVFOIsUnsupported() async throws {
        let caps = RigCapabilities(hasVFOB: false, hasSplit: false)
        let rig = try RigController(radio: .dummy(capabilities: caps), connection: .mock)
        try await rig.connect()
        await #expect(throws: RigError.self) { try await rig.applyDopplerCorrection(Self.correction) }
        await #expect(throws: RigError.self) { try await rig.prepareSatelliteOperation() }
        await #expect(throws: RigError.self) {
            try await rig.setSatelliteFrequencies(receive: 1, transmit: 2, routing: .mainReceiveSubTransmit)
        }
    }

    @Test func sameVFOOnBothSidesIsRejected() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let error = await #expect(throws: RigError.self) {
            try await rig.setSatelliteFrequencies(
                receive: 1, transmit: 2, routing: SatelliteVFORouting(receive: .a, transmit: .a))
        }
        guard case .invalidParameter? = error else {
            Issue.record("Expected invalidParameter, got \(String(describing: error))")
            return
        }
    }

    @Test func disconnectedRigThrows() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        await #expect(throws: RigError.self) { try await rig.applyDopplerCorrection(Self.correction) }
    }
}
