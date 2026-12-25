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

    /// Removes and returns the complete frames (each ending in `FD`) at the
    /// front of `carry`, leaving any unfinished frame.
    mutating func takeCompleteFrames() -> [[UInt8]] {
        var frames: [[UInt8]] = []
        while let end = carry.firstIndex(of: CIVFrame.terminator) {
            frames.append(Array(carry[...end]))
            carry.removeFirst(end + 1)
        }
        if carry.count > Self.carryLimit { carry.removeAll() }
        return frames
    }
}
