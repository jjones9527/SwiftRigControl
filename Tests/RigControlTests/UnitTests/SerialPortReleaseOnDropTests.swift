import Foundation
import Testing
@testable import RigControl

#if os(macOS)
import Darwin

/// A serial port whose owner is dropped without `close()` / `disconnect()`
/// must still release its descriptor, and with it the `TIOCEXCL` claim.
///
/// Found on hardware 2026-12-09: a hardware suite that builds a new
/// `RigController` per test (and never disconnects) passed its first
/// test, then every later `connect()` failed with "the port is in use by
/// another application" because the first controller's descriptor was
/// never closed.
///
/// A pty can't show the second open failing (non-root opens of a pty
/// slave succeed despite `TIOCEXCL`, see
/// `IOKitSerialPortExclusiveAccessTests`), so these tests look for the
/// leak directly: they count this process's descriptors that refer to the
/// pty slave device.
@Suite struct SerialPortReleaseOnDropTests {

    private struct Pty {
        let masterFD: Int32
        let slavePath: String
        let slaveDevice: dev_t
    }

    /// Reads and discards whatever the port writes to the pty master.
    /// `IOKitSerialPort.write` calls `tcdrain`, which on a pty blocks until
    /// the master side has read the bytes. The drainer owns the master from
    /// here on and closes it once cancelled, so it never reads a reused
    /// descriptor number.
    ///
    /// It runs on its own thread, not in a Task: `tcdrain` blocks a
    /// cooperative-pool thread, and a drainer that also needed one
    /// deadlocked a one-thread pool and, on CI's small runner, stalled
    /// every suite running alongside for seconds (run 48562419809, 2026-12-10).
    private final class PtyDrainer: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        init(masterFD: Int32) {
            _ = fcntl(masterFD, F_SETFL, fcntl(masterFD, F_GETFL) | O_NONBLOCK)
            let thread = Thread { [self] in
                var buffer = [UInt8](repeating: 0, count: 256)
                while !isCancelled {
                    if Darwin.read(masterFD, &buffer, buffer.count) <= 0 {
                        usleep(1_000)
                    }
                }
                Darwin.close(masterFD)
            }
            thread.start()
        }

        private var isCancelled: Bool {
            lock.lock(); defer { lock.unlock() }
            return cancelled
        }

        func cancel() {
            lock.lock(); cancelled = true; lock.unlock()
        }
    }

    private static func drainMaster(_ masterFD: Int32) -> PtyDrainer {
        PtyDrainer(masterFD: masterFD)
    }

    private static func makePty() throws -> Pty {
        var master: Int32 = -1
        var slave: Int32 = -1
        var name = [CChar](repeating: 0, count: 1024)
        guard openpty(&master, &slave, &name, nil, nil) == 0 else {
            throw RigError.serialPortError("openpty failed")
        }
        var info = stat()
        fstat(slave, &info)
        Darwin.close(slave)
        let path = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return Pty(masterFD: master, slavePath: path, slaveDevice: info.st_rdev)
    }

    /// Number of open descriptors in this process that refer to `device`.
    private static func openDescriptors(to device: dev_t) -> Int {
        var count = 0
        for fd in 0..<getdtablesize() {
            var info = stat()
            if fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFCHR, info.st_rdev == device {
                count += 1
            }
        }
        return count
    }

    private static func configuration(_ path: String) -> SerialConfiguration {
        SerialConfiguration(path: path, baudRate: 9600)
    }

    @Test func droppedPortClosesItsDescriptor() async throws {
        let pty = try Self.makePty()
        defer { Darwin.close(pty.masterFD) }

        var port: IOKitSerialPort? = IOKitSerialPort(configuration: Self.configuration(pty.slavePath))
        try await port?.open()
        #expect(Self.openDescriptors(to: pty.slaveDevice) == 1)

        weak let weakPort = port
        port = nil
        #expect(weakPort == nil, "IOKitSerialPort was not deallocated")
        #expect(Self.openDescriptors(to: pty.slaveDevice) == 0, "descriptor leaked after the port was dropped")
    }

    @Test func closedThenDroppedPortDoesNotCloseAgain() async throws {
        let pty = try Self.makePty()
        defer { Darwin.close(pty.masterFD) }

        var port: IOKitSerialPort? = IOKitSerialPort(configuration: Self.configuration(pty.slavePath))
        try await port?.open()
        await port?.close()

        // Reopen the device outside the port. If the port's deinit closed
        // its stale descriptor number a second time, it could close this
        // one, which may have been given the same number.
        let other = Darwin.open(pty.slavePath, O_RDWR | O_NOCTTY | O_NONBLOCK)
        #expect(other >= 0)
        defer { if other >= 0 { Darwin.close(other) } }

        port = nil
        #expect(fcntl(other, F_GETFD) != -1, "deinit closed a descriptor it no longer owned")
        #expect(Self.openDescriptors(to: pty.slaveDevice) == 1)
    }

    @Test func droppedControllerReleasesThePort() async throws {
        let pty = try Self.makePty()
        let drain = Self.drainMaster(pty.masterFD)
        defer { drain.cancel() }

        var rig: RigController? = try RigController(
            radio: .Elecraft.k2,
            connection: .serial(path: pty.slavePath, baudRate: 4800)
        )
        try await rig?.connect()
        #expect(Self.openDescriptors(to: pty.slaveDevice) == 1)

        weak let weakRig = rig
        rig = nil
        #expect(weakRig == nil, "RigController was not deallocated")
        #expect(Self.openDescriptors(to: pty.slaveDevice) == 0, "descriptor leaked after the controller was dropped")

        // The hardware sequence: a fresh controller on the same path connects.
        let second = try RigController(
            radio: .Elecraft.k2,
            connection: .serial(path: pty.slavePath, baudRate: 4800)
        )
        try await second.connect()
        await second.disconnect()
        #expect(Self.openDescriptors(to: pty.slaveDevice) == 0)
    }

    @Test func droppedIcomControllerReleasesThePort() async throws {
        // Icom installs a transceive handler on connect; it must not keep
        // the controller alive.
        let pty = try Self.makePty()
        let drain = Self.drainMaster(pty.masterFD)
        defer { drain.cancel() }

        var rig: RigController? = try RigController(
            radio: .Icom.ic7600(),
            connection: .serial(path: pty.slavePath, baudRate: 19200)
        )
        try await rig?.connect()

        weak let weakRig = rig
        rig = nil
        #expect(weakRig == nil, "RigController was not deallocated")
        #expect(Self.openDescriptors(to: pty.slaveDevice) == 0)
    }

    @Test func droppedControllerWithPollingAndHealthMonitorIsReleased() async throws {
        let pty = try Self.makePty()
        let drain = Self.drainMaster(pty.masterFD)
        defer { drain.cancel() }

        var rig: RigController? = try RigController(
            radio: .Elecraft.k2,
            connection: .serial(path: pty.slavePath, baudRate: 4800)
        )
        try await rig?.connect()
        await rig?.startPolling(.uniform(every: 30))
        await rig?.startHealthMonitor(.init(heartbeatInterval: 30))

        weak let weakRig = rig
        rig = nil
        // The background tasks get up to 10 s to observe the drop (0.5 s was
        // short for a loaded runner); the loop ends as soon as they have.
        for _ in 0..<1000 where weakRig != nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(weakRig == nil, "polling or the health monitor kept RigController alive")
        #expect(Self.openDescriptors(to: pty.slaveDevice) == 0)
    }

    @Test func droppedControllerFinishesEventStreams() async throws {
        var rig: RigController? = try RigController(radio: .Elecraft.k2, connection: .mock)
        let events = rig!.events
        let drained = Task {
            var count = 0
            for await _ in events { count += 1 }
            return count
        }
        // Let the stream register with the controller.
        for _ in 0..<10_000 where await rig!.eventSubscribers.isEmpty {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        rig = nil
        let watchdog = Task {
            try await Task.sleep(nanoseconds: 10_000_000_000)   // a ceiling: the stream ends at once
            drained.cancel()
        }
        _ = await drained.value
        let finished = !watchdog.isCancelled && !drained.isCancelled
        watchdog.cancel()
        #expect(finished, "an events loop kept waiting after its controller was dropped")
    }
}
#endif
