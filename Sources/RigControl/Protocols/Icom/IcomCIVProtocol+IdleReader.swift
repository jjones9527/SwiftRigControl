import Foundation

// MARK: - Idle reader (unsolicited CI-V frames between commands)
//
// Without it, frames the radio sends on its own (transceive broadcasts to
// `00`, scope data) are decoded only while a command is reading its reply
// (`receiveFrame`); between commands they wait in the port buffer.
//
// Hamlib's equivalent is the `async` option (`src/conf.c:254`): a thread,
// `async_data_handler` (`src/rig.c:9690-9785`, Hamlib `ba5c3640c`), owns
// every read. It passes async frames to `icom_process_async_frame`
// (`rigs/icom/icom.c:9704`) and pipes the rest to the transaction waiting
// for them; on a timeout it sleeps 20 ms, on an error 500 ms.
//
// Divergence: here commands still read their own replies, and the idle
// reader takes turns with them on the CAT transaction gate. Piping replies
// through a reader thread would change every receive path, and the
// `SerialTransport` protocol has no read that leaves bytes for another
// reader. Instead the reader:
//
// - takes the gate only when it is free (`tryAcquire`), so it is never in
//   the queue ahead of a command, and holds it for one read of at most
//   `IcomAsyncReception.defaultSlice` (20 ms) before releasing it. A command
//   that arrives during that read waits for the rest of it, at most one
//   slice; nothing waits behind the reader beyond that. An unkey cancels the
//   read (`CATTransactionGate.onUnkeyQueued`) and so does not wait for it on
//   transports whose reads stop on cancellation (`IOKitSerialPort`, whose
//   read sleeps with `Task.sleep` between polls), `TCPSerialTransport` and
//   `IcomLANTransport` (whose parked reads end on cancellation outside a
//   transaction, since 2026-12-26). A third-party transport whose read
//   ignores cancellation still makes an unkey wait up to one slice.
//   Cancelling a read loses no bytes: those transports return bytes as soon
//   as they arrive, and are only cancelled while waiting.
// - reads with `read(timeout:)`, which returns whatever bytes have arrived,
//   and keeps an unfinished frame in `IcomAsyncReception.carry` for the
//   next read or `receiveFrame` to finish. `readUntil` would drop the head
//   of a frame when its timeout fell mid-frame (`IOKitSerialPort`). Frames
//   end at `FD` or at the collision byte `FC`, as `readUntil` is asked to.
// - passes broadcasts to the same `asyncFrameHandler` `receiveFrame` uses
//   and scope data to the scope stream, and drops anything else (a late
//   reply, an echo, a collision): no command is waiting for it. It never
//   touches `linkEchoes` or the collision state, which describe replies.
//
// Models that flush the port before every command
// (`requiresPreTransactionFlush`: IC-7100, IC-705) stop flushing while the
// reader runs (`flushesBeforeEachCommand`), because the flush would throw
// away whatever arrived since the last read. Hamlib does the same with
// `async` on: `rig_flush` returns at once while the port uses async I/O
// (`src/misc.c:2494-2503` at `ba5c3640c`), so the IC-7100 flush in
// `icom_one_transaction` (`frame.c:281-287`) and every other one is skipped.
// The flush existed because stale transceive bytes were read as the reply;
// since 2026-12-25 they cannot be: `receiveOneReply` skips broadcasts and
// stray replies, frames end at `FD` or `FC`, a jam is retried
// (`IcomCIVProtocol+Exchange.swift`), and a part frame waits in the carry.
// The exchange-retry and collision resends still flush on these models, as
// they do on every other one.
//
// Divergence: Hamlib cannot turn `async` on for the IC-7100 at all (its caps
// have no `async_data_supported`, so `rig.c:1776` clears it), and its
// comment says the IC-7100 "will not support async packets anymore". Here
// the IC-7100 reads them like every other model; mock-tested only. The
// IC-705 declares `async_data_supported = 1` (`ic705.c:513`) and Hamlib never
// flushes it.

extension IcomCIVProtocol {

    /// Whether `sendFrame` flushes the port before writing: on models that
    /// ask for it (``CIVCommandSet/requiresPreTransactionFlush``), and only
    /// while the idle reader is off, whose reads the flush would discard.
    var flushesBeforeEachCommand: Bool {
        commandSet.requiresPreTransactionFlush && asyncReception.clients.isEmpty
    }

    /// What one idle read did, which decides the reader's next pause.
    enum IdleReadOutcome: Sendable, Equatable {
        /// Read bytes, or the read used its whole slice: read again at once.
        case read
        /// The read ended early without data; pause for the rest of the slice.
        case quiet(remaining: Duration)
        /// A command holds the gate; pause one slice.
        case busy
        /// The transport failed (closed, or reconnecting); back off.
        case failed
    }

    /// Whether the idle reader is running for `client`.
    func isIdleReading(for client: IcomAsyncReception.Client) -> Bool {
        asyncReception.clients.contains(client)
    }

    /// Starts the idle reader for `client`, or adds `client` to the running
    /// one. It stops when every client has stopped, when `keepRunning`
    /// returns `false` (the controller disconnected or was released), or
    /// when this protocol is released.
    func startIdleReader(
        for client: IcomAsyncReception.Client,
        keepRunning: @escaping @Sendable () async -> Bool
    ) {
        asyncReception.clients.insert(client)
        guard asyncReception.task == nil else { return }
        asyncReception.generation += 1
        asyncReception.task = Self.makeIdleReaderTask(
            for: self, generation: asyncReception.generation, keepRunning: keepRunning)
    }

    /// Removes `client`; the reader stops when no client is left.
    func stopIdleReader(for client: IcomAsyncReception.Client) {
        asyncReception.clients.remove(client)
        if asyncReception.clients.isEmpty {
            asyncReception.task?.cancel()
            asyncReception.task = nil
        }
    }

    /// Ends every use of unsolicited frames before the transport closes:
    /// turns scope output off if it is streaming, and stops the idle reader.
    func endAsyncReception() async {
        await endSpectrumScopeForDisconnect()
        asyncReception.clients.removeAll()
        asyncReception.task?.cancel()
        asyncReception.task = nil
    }

    /// Test hook: the idle read slice.
    func setIdleReadSlice(_ slice: Duration) { asyncReception.slice = slice }

    private func idleReaderEnded(generation: Int) {
        guard asyncReception.generation == generation else { return }
        asyncReception.task = nil
        asyncReception.clients.removeAll()
    }

    /// The reader holds the protocol only weakly, and never across a pause.
    private nonisolated static func makeIdleReaderTask(
        for proto: IcomCIVProtocol,
        generation: Int,
        keepRunning: @escaping @Sendable () async -> Bool
    ) -> Task<Void, Never> {
        Task { [weak proto] in
            while !Task.isCancelled {
                guard await keepRunning(), let reader = proto else { break }
                let pause: Duration?
                switch await reader.idleRead() {
                case .read: pause = nil
                case .quiet(let remaining): pause = remaining
                case .busy: pause = await reader.asyncReception.slice
                case .failed: pause = IcomAsyncReception.errorBackoff
                }
                if let pause { try? await Task.sleep(for: pause) }
            }
            await proto?.idleReaderEnded(generation: generation)
        }
    }

    /// One idle read: takes the gate if it is free, reads for at most one
    /// slice, dispatches the complete frames, and releases the gate.
    func idleRead() async -> IdleReadOutcome {
        guard await transactionGate.tryAcquire() else { return .busy }
        let slice = asyncReception.slice
        let clock = ContinuousClock()
        let start = clock.now
        let outcome: IdleReadOutcome
        // The read runs in its own task so an unkey can cancel it without
        // stopping the reader. Outside a transaction, so `pause` honours it.
        let readTask = Task { [transport] in
            try await CATTransactionGate.$inTransaction.withValue(false) {
                try await transport.read(timeout: Self.seconds(slice))
            }
        }
        await transactionGate.onUnkeyQueued { readTask.cancel() }
        do {
            let chunk = try await withTaskCancellationHandler {
                try await readTask.value
            } onCancel: {
                readTask.cancel()
            }
            asyncReception.carry.append(contentsOf: chunk)
            for bytes in asyncReception.takeCompleteFrames() {
                await dispatchIdleFrame(bytes)
            }
            outcome = chunk.isEmpty ? Self.quiet(since: start, slice: slice, clock: clock) : .read
        } catch is CancellationError {
            // An unkey cut the read short, or the reader is stopping (the loop
            // sees that cancellation). Read again at once: the gate is taken.
            outcome = .read
        } catch RigError.timeout {
            outcome = Self.quiet(since: start, slice: slice, clock: clock)
        } catch {
            asyncReception.carry.removeAll()
            outcome = .failed
        }
        await transactionGate.release()
        return outcome
    }

    /// Routes one frame read while no command was waiting.
    private func dispatchIdleFrame(_ bytes: [UInt8]) async {
        guard !bytes.contains(0xFC),
              let frame = try? CIVFrame.parse(Self.restoringSinglePreamble(
                Data(bytes), echoOf: nil, controller: commandSet.controllerAddress)) else {
            return
        }
        if frame.isSpectrumScopeData {
            ingestScopeData(frame)
        } else if frame.isUnsolicitedAsync {
            await asyncFrameHandler?(frame)
        }
    }

    /// The next frame for `receiveFrame`: from the carry when it holds a
    /// whole one, else the carry's unfinished frame completed by the port.
    func nextIncomingFrame() async throws -> Data {
        if let frame = takeCarriedFrame() { return frame }
        guard !asyncReception.clients.isEmpty else {
            let head = asyncReception.carry
            asyncReception.carry.removeAll()
            let rest = try await transport.readUntil(
                terminator: CIVFrame.terminator, orAnyOf: [IcomAsyncReception.collision],
                timeout: responseTimeout)
            return head.isEmpty ? rest : Data(head) + rest
        }
        // While the reader runs, a command reads in chunks as the reader
        // does. `IOKitSerialPort.readUntil` takes one byte per 1 ms poll,
        // about 1 kB/s, slower than scope data arrives over USB, so a reply
        // queued behind sweeps would not be reached before its timeout.
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(responseTimeout))
        var lateLooks = 0
        while true {
            let remaining = deadline - clock.now
            if remaining <= .zero {
                // Take what has already arrived before timing out: a task
                // stalled past the deadline between chunks must not leave
                // the rest of its reply for the next command (as
                // `IOKitSerialPort` and the default `readExact`; Hamlib
                // waits with select(2), `iofunc.c:742-758` at `ba5c3640c`).
                // Bounded: a few looks with no wait, which a scope stream
                // cannot keep alive for long.
                guard lateLooks < IcomAsyncReception.lateLooks,
                      let chunk = try? await transport.read(timeout: 0), !chunk.isEmpty else {
                    throw RigError.timeout
                }
                lateLooks += 1
                asyncReception.carry.append(contentsOf: chunk)
                if let frame = takeCarriedFrame() { return frame }
                if asyncReception.carry.count > IcomAsyncReception.carryLimit {
                    asyncReception.carry.removeAll()
                }
                continue
            }
            let chunk = try await transport.read(timeout: Self.seconds(remaining))
            asyncReception.carry.append(contentsOf: chunk)
            if let frame = takeCarriedFrame() { return frame }
            if asyncReception.carry.count > IcomAsyncReception.carryLimit {
                asyncReception.carry.removeAll()
            }
        }
    }

    private func takeCarriedFrame() -> Data? {
        asyncReception.takeFrame().map { Data($0) }
    }

    private static func quiet(since start: ContinuousClock.Instant, slice: Duration,
                              clock: ContinuousClock) -> IdleReadOutcome {
        let elapsed = clock.now - start
        return elapsed < slice ? .quiet(remaining: slice - elapsed) : .read
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
