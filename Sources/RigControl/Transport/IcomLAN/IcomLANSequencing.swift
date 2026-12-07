import Foundation

// Icom LAN protocol, layer 1: per-socket sequence bookkeeping.
//
// A transmit replay buffer (to answer the radio's retransmit requests) and a
// receive gap tracker (to issue ours). Pure logic: no sockets and no clock;
// callers pass `now` in milliseconds so tests run in virtual time.
//
// Follows Hamlib `rigs/icom/network_seqbuf.[ch]` at upstream `bdd8272`
// (copyright (c) 2026 Mikael Nousiainen OH3BHX, LGPL-2.1-or-later). The
// expectations in `IcomLANSequencingTests` come from compiling that file and
// running the same scripted sequences.

extension IcomLAN {
    /// Packets remembered per socket, in each direction.
    static let sequenceWindow = 256
    /// Largest packet the replay buffer keeps.
    static let replayPacketMax = 1500
    /// Retransmit requests per missing sequence before it is given up.
    static let retransmitAttempts = 4
    /// More outstanding gaps, or a forward jump larger than this, cannot be
    /// recovered packet by packet and resynchronises instead.
    static let missingFlushThreshold = 50
    /// A packet this far behind the newest that never arrived marks a sender
    /// that started counting again (the radio does this when a stream reopens).
    static let restartDistance = sequenceWindow
    /// This many never-seen packets in a row from behind also marks a restart.
    static let restartRun = 4
}

/// Remembers recently sent packets so the radio's retransmit requests can be
/// answered. A fixed ring: the oldest packet is overwritten when it is full.
struct IcomLANTransmitReplayBuffer: Sendable {
    private struct Entry: Sendable {
        var sequence: UInt16
        var timestamp: Int64
        var packet: [UInt8]
    }

    private var entries = [Entry?](repeating: nil, count: IcomLAN.sequenceWindow)
    private var head = 0

    /// Stores a sent packet. Returns false, storing nothing, when it is larger
    /// than ``IcomLAN/replayPacketMax``.
    @discardableResult
    mutating func add(sequence: UInt16, packet: [UInt8], now: Int64) -> Bool {
        guard packet.count <= IcomLAN.replayPacketMax else { return false }
        entries[head] = Entry(sequence: sequence, timestamp: now, packet: packet)
        head = (head + 1) % IcomLAN.sequenceWindow
        return true
    }

    /// Stored packets with a sequence in `first...last` (modulo 2^16, so a
    /// range may wrap), oldest first.
    func packets(from first: UInt16, through last: UInt16) -> [[UInt8]] {
        let span = last &- first
        var found: [[UInt8]] = []
        for step in 0..<IcomLAN.sequenceWindow {
            guard let entry = entries[(head + step) % IcomLAN.sequenceWindow] else { continue }
            if entry.sequence &- first <= span { found.append(entry.packet) }
        }
        return found
    }

    /// Forgets packets older than `age` milliseconds.
    mutating func purge(now: Int64, age: Int64) {
        for index in entries.indices {
            if let entry = entries[index], now - entry.timestamp >= age { entries[index] = nil }
        }
    }
}

/// What a received sequence number turned out to be.
enum IcomLANReceiveResult: Sendable, Equatable {
    /// The next sequence, or one past a gap.
    case new
    /// One that was missing, arriving late.
    case recovered
    /// Already received, or given up on: discard.
    case duplicate
    /// New, but the gaps can no longer be recovered: the tracker was reset.
    case resync
}

/// Notices gaps in the radio's numbering and says what to ask for again.
struct IcomLANReceiveGapTracker: Sendable {
    private struct Missing: Sendable {
        var sequence: UInt16
        var retries: Int
        var lastRequest: Int64
    }

    /// Whether a first packet (or `expect`) has set the high-water mark.
    private(set) var started = false
    /// The newest sequence seen: the high-water mark.
    private(set) var lastSequence: UInt16 = 0
    private var missing: [Missing] = []
    /// The most recent sequence received for each low byte, so a packet is
    /// called a duplicate only when that very number did arrive before.
    private var received = [UInt16](repeating: 0, count: 256)
    private var receivedValid = [Bool](repeating: false, count: 256)
    /// Consecutive never-seen packets from behind the newest.
    private var behindRun = 0

    /// Number of sequences currently waiting to be recovered.
    var missingCount: Int { missing.count }

    /// 16-bit modular "a is strictly after b".
    private static func isAfter(_ a: UInt16, _ b: UInt16) -> Bool {
        Int16(bitPattern: a &- b) > 0
    }

    private mutating func markReceived(_ sequence: UInt16) {
        received[Int(sequence & 0xff)] = sequence
        receivedValid[Int(sequence & 0xff)] = true
    }

    private func wasReceived(_ sequence: UInt16) -> Bool {
        receivedValid[Int(sequence & 0xff)] && received[Int(sequence & 0xff)] == sequence
    }

    /// Forget everything and start from the next packet seen.
    mutating func reset() {
        started = false
        missing.removeAll()
        behindRun = 0
        receivedValid = [Bool](repeating: false, count: 256)
    }

    /// Start tracking a stream whose first packet will carry `first`, so that
    /// losing that very packet is noticed from the gap the next one leaves.
    /// Without it tracking starts at whatever arrives first.
    mutating func expect(first: UInt16) {
        reset()
        started = true
        lastSequence = first &- 1
    }

    /// Removes a sequence from the missing set (it arrived by other means).
    mutating func markRecovered(_ sequence: UInt16) {
        if let index = missing.firstIndex(where: { $0.sequence == sequence }) { removeMissing(at: index) }
    }

    /// Hamlib removes by swapping the last entry into the hole, which fixes the
    /// order requests are made in; kept so the sequence of requests matches.
    private mutating func removeMissing(at index: Int) {
        missing[index] = missing[missing.count - 1]
        missing.removeLast()
    }

    /// Observes the sequence number of a received data packet.
    ///
    /// Newly detected gaps join the missing set; an arriving retransmit clears
    /// its entry. `.duplicate` means this exact sequence arrived before and the
    /// packet must be discarded. A packet from behind that never arrived (one
    /// given up on, or a restarted sender's) is not a duplicate: it is `.new`.
    /// `.resync` (too many gaps, a jump past the flush threshold, or a restart)
    /// has already reset the tracker; that packet itself is new.
    mutating func observe(sequence: UInt16, now: Int64) -> IcomLANReceiveResult {
        guard started else {
            started = true
            lastSequence = sequence
            behindRun = 0
            markReceived(sequence)
            return .new
        }

        // At or behind the high-water mark: a retransmit we asked for, a copy
        // of something already here, or a sender that started counting again.
        if !Self.isAfter(sequence, lastSequence) {
            if let index = missing.firstIndex(where: { $0.sequence == sequence }) {
                removeMissing(at: index)
                markReceived(sequence)
                behindRun = 0
                return .recovered
            }
            if wasReceived(sequence) { return .duplicate }

            // Never received: deliver it. A lone one is a packet given up on
            // that turned up after all; far behind, or several in a row, it is
            // a restart and gap tracking starts again from here.
            behindRun += 1
            if Int(lastSequence &- sequence) > IcomLAN.restartDistance || behindRun >= IcomLAN.restartRun {
                reset()
                started = true
                lastSequence = sequence
                markReceived(sequence)
                return .resync
            }
            markReceived(sequence)
            return .new
        }

        behindRun = 0
        markReceived(sequence)

        // Forward jump: everything between is missing, unless it is too far to recover.
        if Int(sequence &- lastSequence) > IcomLAN.missingFlushThreshold {
            missing.removeAll()
            lastSequence = sequence
            return .resync
        }

        var next = lastSequence &+ 1
        while next != sequence {
            if !missing.contains(where: { $0.sequence == next }), missing.count < IcomLAN.sequenceWindow {
                // Due on the next `due` poll: backdated so any period qualifies.
                missing.append(Missing(sequence: next, retries: 0, lastRequest: now - 1_000_000))
            }
            next = next &+ 1
        }
        lastSequence = sequence
        return missing.count > IcomLAN.missingFlushThreshold ? .resync : .new
    }

    /// Sequences due for a (re)request: those not asked for in the last
    /// `period` milliseconds. Each one's retry count and timestamp advance, and
    /// entries past ``IcomLAN/retransmitAttempts`` are dropped.
    mutating func due(now: Int64, period: Int64, limit: Int = IcomLAN.sequenceWindow) -> [UInt16] {
        var out: [UInt16] = []
        var index = 0
        while index < missing.count, out.count < limit {
            if now - missing[index].lastRequest < period {
                index += 1
                continue
            }
            if missing[index].retries >= IcomLAN.retransmitAttempts {
                removeMissing(at: index)
                continue  // a different entry now sits at `index`
            }
            out.append(missing[index].sequence)
            missing[index].retries += 1
            missing[index].lastRequest = now
            index += 1
        }
        return out
    }
}
