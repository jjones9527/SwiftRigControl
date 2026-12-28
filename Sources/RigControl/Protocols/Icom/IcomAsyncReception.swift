import Foundation

/// State for CI-V frames the radio sends on its own: the idle reader
/// (`IcomCIVProtocol+IdleReader.swift`) and the spectrum-scope stream
/// (`IcomCIVProtocol+SpectrumScope.swift`). Kept in one stored property so
/// `IcomCIVProtocol.swift` stays under the file-size cap.
internal struct IcomAsyncReception: Sendable {

    /// Who needs the idle reader. It runs while the set is not empty.
    enum Client: Sendable, Hashable {
        /// `RigController.startUnsolicitedUpdates()`.
        case unsolicitedUpdates
        /// `RigController.startSpectrumScope()`.
        case spectrumScope
    }

    /// Longest the idle reader holds the CAT gate per read, and its pause
    /// when the gate is busy. A command queued behind the reader waits at
    /// most this long (plus the serial port's 10 ms poll); see
    /// `IcomCIVProtocol+IdleReader.swift`.
    static let defaultSlice: Duration = .milliseconds(20)

    /// Pause after a transport error before reading again, as Hamlib's
    /// async reader sleeps 500 ms (`src/rig.c:9734`, `ba5c3640c`).
    static let errorBackoff: Duration = .milliseconds(500)

    /// Bytes the idle reader read past the last complete frame: the head of
    /// a frame whose `FD` had not arrived. `receiveFrame` and the next idle
    /// read continue from them, so a frame split across a read boundary is
    /// not lost or misread.
    var carry: [UInt8] = []

    var clients: Set<Client> = []
    var task: Task<Void, Never>?
    var generation = 0
    var slice: Duration = defaultSlice

    /// The scope stream's continuation and reassembly state.
    var scopeContinuation: AsyncStream<ScopeFrame>.Continuation?
    var scopeStreamID: UUID?
    var scopeAssembler: IcomSpectrumScopeAssembler?

    /// The carry is capped so a port that never sends `FD` cannot grow it.
    static let carryLimit = 4096

    /// Reads with no wait a command takes after its deadline, for bytes that
    /// arrived while it was stalled. Over LAN each read is one frame, and the
    /// session queues at most 32 (`IcomLANSession.frameQueueLimit`).
    static let lateLooks = 32

    /// The collision byte. It ends a frame as `FD` does, as in Hamlib's
    /// `read_icom_frame` (`icom_block_end`, `rigs/icom/frame.c:699` at
    /// `ba5c3640c`), so a jam with no frame after it is seen at once.
    static let collision: UInt8 = 0xFC

    /// The index of the first byte that ends a frame: `FD`, or `FC`.
    static func frameEnd(in bytes: [UInt8]) -> Int? {
        bytes.firstIndex { $0 == CIVFrame.terminator || $0 == collision }
    }

    /// Removes and returns the next complete frame (ending in `FD` or `FC`)
    /// at the front of `carry`, if there is one.
    mutating func takeFrame() -> [UInt8]? {
        guard let end = Self.frameEnd(in: carry) else { return nil }
        let frame = Array(carry[...end])
        carry.removeFirst(end + 1)
        return frame
    }

    /// Removes and returns the complete frames (each ending in `FD` or `FC`)
    /// at the front of `carry`, leaving any unfinished frame.
    mutating func takeCompleteFrames() -> [[UInt8]] {
        var frames: [[UInt8]] = []
        while let frame = takeFrame() { frames.append(frame) }
        if carry.count > Self.carryLimit { carry.removeAll() }
        return frames
    }
}
