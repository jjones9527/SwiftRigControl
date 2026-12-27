import Foundation

// MARK: - Connection Management

extension RigController {

    /// Connects to the radio.
    ///
    /// This opens the serial port connection and performs any necessary initialization.
    /// Emits `.connectionStateChanged(.connecting)` immediately and
    /// `.connectionStateChanged(.connected)` on success. On failure
    /// the state reverts to `.disconnected` and the error is rethrown.
    ///
    /// - Throws: `RigError` if connection fails
    public func connect() async throws {
        guard !connected else { return }
        transition(to: .connecting)
        do {
            try await proto.connect()
            if let icom = proto as? IcomCIVProtocol {
                // `07 D2` read at connect (IC-7600 family): untargeted
                // rigctld requests act on that receiver, as Hamlib's do.
                if let selected = await icom.selectionReadAtConnect {
                    await stateCache.store(selected, forKey: "selected_vfo")
                }
                await icom.setAsyncFrameHandler { [weak self, weak icom] frame in
                    guard let self, let icom,
                          let state = try? await icom.asyncState(for: frame) else { return }
                    await self.applyIcomAsyncState(state)
                }
            }
            if let opener = proto as? any ReadsVFOAtConnect, let band = await opener.establishVFOAtConnect() {
                // The control band at connect, as Hamlib's open establishes it
                // (TH-D72: `BC 0`; TH-D74/D75: `BC`; TM-D710/V71: `BC`, `VM n`;
                // TH-F6A/F7E: `BC`, `VMC n`). Untargeted requests address it.
                await stateCache.store(band, forKey: "selected_vfo")
            }
        } catch {
            transition(to: .disconnected)
            throw error
        }
        connected = true
        transition(to: .connected)
    }

    /// Disconnects from the radio.
    /// Stops the periodic poller and the connection-health monitor
    /// (if either is running) since they're meaningless on a closed
    /// transport, then emits
    /// `.connectionStateChanged(.disconnected)` after the underlying
    /// transport closes and the cache is cleared.
    ///
    /// Call this when you are done with the radio, including before you
    /// replace the controller with a new one. It waits for any command in
    /// flight, runs the protocol's own shutdown, and reports the change on
    /// ``events``. A controller dropped without it still releases its
    /// serial port when it is deallocated, but without any of that.
    public func disconnect() async {
        guard connected else { return }
        stopPollingInternal()
        stopHealthMonitorInternal()
        if let icom = proto as? IcomCIVProtocol {
            // Scope output off and the idle reader stopped while the port is open.
            await icom.endAsyncReception()
            await icom.setAsyncFrameHandler(nil)
        }
        await proto.disconnect()
        connected = false
        await stateCache.invalidate()
        transition(to: .disconnected)
    }

    /// Checks if the controller is connected.
    public var isConnected: Bool {
        connected
    }
}
