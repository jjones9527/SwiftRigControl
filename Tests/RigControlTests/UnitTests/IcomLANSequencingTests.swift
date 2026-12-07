import Testing
@testable import RigControl

/// Scripted sequences replayed through Hamlib's `rigs/icom/network_seqbuf.c`
/// (upstream `bdd8272`) and through the Swift port. Each expectation is the
/// result that C code printed for the same calls, including the order in which
/// missing sequences are asked for. Nothing here has been run against a radio.
@Suite struct IcomLANSequencingTests {
    private typealias Result = IcomLANReceiveResult

    private func observe(_ tracker: inout IcomLANReceiveGapTracker, _ sequences: [(Int, Int64)]) -> [Result] {
        sequences.map { tracker.observe(sequence: UInt16($0.0), now: $0.1) }
    }

    @Test func inOrderPacketsAreAllNew() {
        var tracker = IcomLANReceiveGapTracker()
        #expect(observe(&tracker, [(10, 0), (11, 0), (12, 0)]) == [.new, .new, .new])
        #expect(tracker.missingCount == 0)
    }

    @Test func aGapIsRequestedThenRecoveredThenDuplicatesAreDropped() {
        var tracker = IcomLANReceiveGapTracker()
        #expect(observe(&tracker, [(10, 0), (13, 0)]) == [.new, .new])
        #expect(tracker.missingCount == 2)
        #expect(tracker.due(now: 0, period: 100) == [11, 12])
        #expect(observe(&tracker, [(11, 5), (12, 5), (12, 6), (13, 7), (11, 8)])
            == [.recovered, .recovered, .duplicate, .duplicate, .duplicate])
        #expect(tracker.missingCount == 0)
    }

    @Test func aGapAcrossTheSixteenBitWrapIsTracked() {
        var tracker = IcomLANReceiveGapTracker()
        #expect(observe(&tracker, [(0xfffe, 0), (1, 0)]) == [.new, .new])
        #expect(tracker.due(now: 0, period: 100) == [0xffff, 0])
    }

    @Test func sequenceZeroAfterTheWrapIsNotADuplicate() {
        var tracker = IcomLANReceiveGapTracker()
        #expect(observe(&tracker, [(0xffff, 0), (0, 0), (1, 0)]) == [.new, .new, .new])
    }

    @Test func aJumpPastTheFlushThresholdResynchronises() {
        var tracker = IcomLANReceiveGapTracker()
        #expect(observe(&tracker, [(100, 0), (200, 0), (201, 0)]) == [.new, .resync, .new])
        #expect(tracker.missingCount == 0)

        var edge = IcomLANReceiveGapTracker()
        #expect(observe(&edge, [(0, 0), (51, 0)]) == [.new, .resync])
        var inside = IcomLANReceiveGapTracker()
        #expect(observe(&inside, [(0, 0), (50, 0)]) == [.new, .new])
        #expect(inside.missingCount == 49)
    }

    @Test func aSenderThatStartsCountingAgainIsRecognised() {
        var far = IcomLANReceiveGapTracker()
        #expect(observe(&far, [(1000, 0), (1001, 0), (5, 0), (6, 0), (7, 0)])
            == [.new, .new, .resync, .new, .new])

        // Close behind but never seen: delivered, and the fourth in a row resynchronises.
        var near = IcomLANReceiveGapTracker()
        #expect(observe(&near, [(100, 0), (90, 0), (91, 0), (92, 0), (93, 0), (94, 0)])
            == [.new, .new, .new, .new, .resync, .new])
    }

    @Test func requestsAreRetriedFourTimesThenGivenUp() {
        var tracker = IcomLANReceiveGapTracker()
        _ = observe(&tracker, [(10, 0), (12, 0)])
        #expect(tracker.due(now: 0, period: 100) == [11])
        #expect(tracker.due(now: 50, period: 100).isEmpty)
        #expect(tracker.due(now: 100, period: 100) == [11])
        #expect(tracker.due(now: 200, period: 100) == [11])
        #expect(tracker.due(now: 300, period: 100) == [11])
        #expect(tracker.due(now: 400, period: 100).isEmpty)
        #expect(tracker.missingCount == 0)
        #expect(tracker.due(now: 500, period: 100).isEmpty)
    }

    @Test func aPacketGivenUpOnIsDeliveredOnceThenDropped() {
        var tracker = IcomLANReceiveGapTracker()
        _ = observe(&tracker, [(10, 0), (12, 0)])
        for time in [0, 100, 200, 300, 400] as [Int64] { _ = tracker.due(now: time, period: 100) }
        #expect(observe(&tracker, [(11, 500), (11, 501)]) == [.new, .duplicate])
    }

    @Test func expectingTheFirstSequenceNoticesALostFirstPacket() {
        var tracker = IcomLANReceiveGapTracker()
        tracker.expect(first: 0)
        #expect(observe(&tracker, [(1, 0)]) == [.new])
        #expect(tracker.due(now: 0, period: 100) == [0])
        #expect(observe(&tracker, [(0, 1)]) == [.recovered])
    }

    @Test func markingASequenceReceivedRemovesItFromTheMissingSet() {
        var tracker = IcomLANReceiveGapTracker()
        _ = observe(&tracker, [(10, 0), (13, 0)])
        tracker.markRecovered(11)
        #expect(tracker.due(now: 0, period: 100) == [12])
    }

    // MARK: Transmit replay buffer

    @Test func replayBufferReturnsTheRequestedRangeOldestFirst() {
        var buffer = IcomLANTransmitReplayBuffer()
        for sequence in 1...5 { buffer.add(sequence: UInt16(sequence), packet: [UInt8(sequence), UInt8(sequence * 2)], now: Int64(sequence * 10)) }
        #expect(buffer.packets(from: 2, through: 4) == [[2, 4], [3, 6], [4, 8]])
    }

    @Test func replayRangesMayWrapTheSequenceSpace() {
        var buffer = IcomLANTransmitReplayBuffer()
        for (index, sequence) in [0xfffe, 0xffff, 0, 1, 2].enumerated() {
            buffer.add(sequence: UInt16(sequence), packet: [UInt8(index)], now: 0)
        }
        #expect(buffer.packets(from: 0xfffe, through: 1) == [[0], [1], [2], [3]])
    }

    @Test func replayBufferOverwritesTheOldestAfterTwoHundredFiftySix() {
        var buffer = IcomLANTransmitReplayBuffer()
        for sequence in 0..<300 { buffer.add(sequence: UInt16(sequence), packet: [UInt8(sequence & 0xff)], now: 0) }
        let kept = buffer.packets(from: 0, through: 299)
        #expect(kept.count == 256)
        #expect(kept.first == [44])
        #expect(kept.last == [UInt8(299 & 0xff)])
    }

    @Test func replayBufferPurgesByAge() {
        var buffer = IcomLANTransmitReplayBuffer()
        buffer.add(sequence: 7, packet: [9], now: 100)
        buffer.add(sequence: 8, packet: [9], now: 5000)
        buffer.purge(now: 10_100, age: 10_000)
        #expect(buffer.packets(from: 0, through: 100) == [[9]])
        #expect(buffer.packets(from: 7, through: 7).isEmpty)
    }

    @Test func replayBufferRefusesOversizedPackets() {
        var buffer = IcomLANTransmitReplayBuffer()
        let oversized = buffer.add(sequence: 1, packet: [UInt8](repeating: 0, count: 1501), now: 0)
        let exact = buffer.add(sequence: 1, packet: [UInt8](repeating: 0, count: 1500), now: 0)
        #expect(!oversized)
        #expect(exact)
    }
}
