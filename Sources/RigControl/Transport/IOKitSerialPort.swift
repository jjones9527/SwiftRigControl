import Foundation
import IOKit
import IOKit.serial

#if os(macOS)
import Darwin

/// IOKit-based serial port implementation for macOS.
///
/// This actor provides thread-safe serial port communication using IOKit and termios.
/// It is optimized for CAT control of amateur radio transceivers.
public actor IOKitSerialPort: SerialTransport {
    private let configuration: SerialConfiguration
    private var fileDescriptor: Int32 = -1
    private var originalTermios: termios?

    /// Whether the kernel accepted the `TIOCEXCL` request made by
    /// ``open()``. Exposed for tests; `false` while the port is closed.
    private(set) var hasExclusiveAccess = false

    public nonisolated var isOpen: Bool {
        get async {
            await _isOpen
        }
    }

    private var _isOpen: Bool {
        fileDescriptor >= 0
    }

    /// Initializes a new serial port.
    ///
    /// - Parameter configuration: The serial port configuration
    public init(configuration: SerialConfiguration) {
        self.configuration = configuration
    }

    /// Closes the descriptor if the port is dropped while still open.
    ///
    /// Without this, an owner released without ``close()`` (a
    /// ``RigController`` dropped without ``RigController/disconnect()``)
    /// kept the descriptor, and with it the `TIOCEXCL` claim, for the life
    /// of the process: every later open of the same path failed with "in
    /// use by another application" (found on hardware 2026-12-09).
    ///
    /// It does what ``close()`` does and nothing more: it writes nothing
    /// to the radio. ``close()`` sets the descriptor to `-1`, so a port
    /// that was closed is not closed again here. Call ``close()`` (or
    /// ``RigController/disconnect()``) to release the port at a known
    /// moment; this is the backstop.
    deinit {
        guard fileDescriptor >= 0 else { return }
        if var original = originalTermios {
            tcsetattr(fileDescriptor, TCSANOW, &original)
        }
        Darwin.close(fileDescriptor)
    }

    /// Opens the serial port and configures it for use.
    ///
    /// This method:
    /// 1. Opens the device file
    /// 2. Claims exclusive access (`TIOCEXCL`), so other programs
    ///    cannot open the same port until this one is closed
    /// 3. Saves the original termios settings
    /// 4. Configures the port for raw mode
    /// 5. Sets baud rate, data bits, stop bits, and parity
    ///
    /// - Throws: `RigError.serialPortError` if the port cannot be
    ///   opened or configured, including when another application
    ///   already holds it
    public func open() async throws {
        guard fileDescriptor < 0 else {
            // Already open
            return
        }

        // Open the serial port
        fileDescriptor = Darwin.open(configuration.path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fileDescriptor >= 0 else {
            let openErrno = errno
            if openErrno == EBUSY {
                // Another process (or another IOKitSerialPort in this
                // one) holds the port in exclusive mode — see TIOCEXCL
                // below.
                throw RigError.serialPortError(
                    "Cannot open \(configuration.path): the port is in use by another application"
                )
            }
            throw RigError.serialPortError("Cannot open \(configuration.path): \(String(cString: strerror(openErrno)))")
        }

        // Claim exclusive access so a second program opening the same
        // CAT port gets EBUSY instead of interleaving bytes with ours.
        // Matches Hamlib serial_open (upstream 4b39d3cd, src/serial.c),
        // which also treats a failure here as non-fatal. Released when
        // the descriptor is closed.
        hasExclusiveAccess = ioctl(fileDescriptor, TIOCEXCL) == 0

        // Save original termios settings
        var termios = Darwin.termios()
        guard tcgetattr(fileDescriptor, &termios) == 0 else {
            Darwin.close(fileDescriptor)
            fileDescriptor = -1
            throw RigError.serialPortError("Cannot get terminal attributes: \(String(cString: strerror(errno)))")
        }
        originalTermios = termios

        // Configure for raw mode
        cfmakeraw(&termios)

        // Set baud rate
        let baudRate = speed_t(configuration.baudRate)
        cfsetispeed(&termios, baudRate)
        cfsetospeed(&termios, baudRate)

        // Set data bits
        termios.c_cflag &= ~tcflag_t(CSIZE)
        switch configuration.dataBits {
        case 5: termios.c_cflag |= tcflag_t(CS5)
        case 6: termios.c_cflag |= tcflag_t(CS6)
        case 7: termios.c_cflag |= tcflag_t(CS7)
        case 8: termios.c_cflag |= tcflag_t(CS8)
        default:
            Darwin.close(fileDescriptor)
            fileDescriptor = -1
            throw RigError.serialPortError("Invalid data bits: \(configuration.dataBits)")
        }

        // Set stop bits
        if configuration.stopBits == 2 {
            termios.c_cflag |= tcflag_t(CSTOPB)
        } else {
            termios.c_cflag &= ~tcflag_t(CSTOPB)
        }

        // Set parity
        switch configuration.parity {
        case .none:
            termios.c_cflag &= ~tcflag_t(PARENB)
        case .even:
            termios.c_cflag |= tcflag_t(PARENB)
            termios.c_cflag &= ~tcflag_t(PARODD)
        case .odd:
            termios.c_cflag |= tcflag_t(PARENB)
            termios.c_cflag |= tcflag_t(PARODD)
        }

        // Enable receiver, ignore modem control lines
        termios.c_cflag |= tcflag_t(CREAD | CLOCAL)

        // Disable hardware flow control
        if !configuration.hardwareFlowControl {
            termios.c_cflag &= ~tcflag_t(CRTSCTS)
        } else {
            termios.c_cflag |= tcflag_t(CRTSCTS)
        }

        // Disable software flow control
        if !configuration.softwareFlowControl {
            termios.c_iflag &= ~tcflag_t(IXON | IXOFF | IXANY)
        }

        // Non-canonical mode, no echo
        termios.c_lflag &= ~tcflag_t(ICANON | ECHO | ECHOE | ISIG)

        // No output processing
        termios.c_oflag &= ~tcflag_t(OPOST)

        // VTIME: read timeout in deciseconds (0.1 s). VMIN: minimum bytes before read returns.
        // VMIN=0 + VTIME=1 → read(2) returns after at most 0.1 s even if no bytes arrived.
        //
        // c_cc is a fixed-size C tuple, not a Swift Array, so subscript syntax is unavailable.
        // We use withUnsafeMutableBytes to write by byte offset using the POSIX-defined
        // VTIME/VMIN constants, which are safer than raw magic-number tuple indices.
        withUnsafeMutableBytes(of: &termios.c_cc) { ptr in
            ptr[Int(VTIME)] = 1
            ptr[Int(VMIN)]  = 0
        }

        // Apply settings
        guard tcsetattr(fileDescriptor, TCSANOW, &termios) == 0 else {
            if let original = originalTermios {
                var orig = original
                tcsetattr(fileDescriptor, TCSANOW, &orig)
            }
            Darwin.close(fileDescriptor)
            fileDescriptor = -1
            throw RigError.serialPortError("Cannot set terminal attributes: \(String(cString: strerror(errno)))")
        }

        // De-assert DTR (and RTS when not used for hardware flow control).
        // Yaesu radios (FT-DX10, FT-DX101, FT-991A, FT-450D, ...) drive
        // hardware PTT off one of these lines on their CAT USB port;
        // leaving them asserted at open would key the radio the moment
        // the port opens. Clearing CRTSCTS in termios only disables
        // flow-control use of the pins — it does not drive them low.
        // Best-effort: some clone USB-serial drivers ignore TIOCMBIC and
        // we don't want to fail an otherwise-good open over that.
        var linesToClear: Int32 = TIOCM_DTR
        if !configuration.hardwareFlowControl {
            linesToClear |= TIOCM_RTS
        }
        _ = ioctl(fileDescriptor, TIOCMBIC, &linesToClear)

        // Flush any existing data
        try await flush()
    }

    /// Closes the serial port and restores original settings.
    public func close() async {
        guard fileDescriptor >= 0 else {
            return
        }

        // Restore original termios settings
        if var original = originalTermios {
            tcsetattr(fileDescriptor, TCSANOW, &original)
        }

        Darwin.close(fileDescriptor)
        fileDescriptor = -1
        originalTermios = nil
        hasExclusiveAccess = false
    }

    /// Writes data to the serial port.
    ///
    /// - Parameter data: The data to write
    /// - Throws: `RigError.serialPortError` if write fails
    public func write(_ data: Data) async throws {
        guard fileDescriptor >= 0 else {
            throw RigError.notConnected
        }

        let bytesWritten = data.withUnsafeBytes { buffer in
            Darwin.write(fileDescriptor, buffer.baseAddress, data.count)
        }

        guard bytesWritten == data.count else {
            throw RigError.serialPortError("Write failed: \(String(cString: strerror(errno)))")
        }

        // Ensure data is transmitted
        tcdrain(fileDescriptor)
    }

    /// Reads data from the serial port with a timeout.
    ///
    /// - Parameter timeout: Maximum time to wait in seconds
    /// - Returns: The data read
    /// - Throws: `RigError.timeout` if no data received
    public func read(timeout: TimeInterval) async throws -> Data {
        guard fileDescriptor >= 0 else {
            throw RigError.notConnected
        }

        var buffer = [UInt8](repeating: 0, count: 4096)
        let startTime = Date()

        while true {
            // Measured before the read, so the port is read once after the
            // deadline (see `readUntil(terminator:orAnyOf:timeout:)`).
            let expired = Date().timeIntervalSince(startTime) >= timeout
            let bytesRead = Darwin.read(fileDescriptor, &buffer, buffer.count)

            if bytesRead > 0 {
                return Data(buffer[..<bytesRead])
            } else if bytesRead < 0 && errno != EAGAIN && errno != EWOULDBLOCK {
                throw RigError.serialPortError("Read failed: \(String(cString: strerror(errno)))")
            } else if expired {
                throw RigError.timeout
            }

            // Brief sleep to avoid busy-waiting
            try await CATTransactionGate.pause(nanoseconds: 10_000_000) // 10ms
        }
    }

    /// Reads data until a terminator byte is encountered.
    ///
    /// This is particularly useful for protocols like Icom CI-V that use 0xFD as a frame terminator.
    ///
    /// - Parameters:
    ///   - terminator: The byte that marks the end of a frame
    ///   - timeout: Maximum time to wait for complete frame
    /// - Returns: The complete frame including the terminator
    /// - Throws: `RigError.timeout` if frame not received within timeout
    public func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: terminator, orAnyOf: [], timeout: timeout)
    }

    /// Reads data until `terminator` or any byte in `alternates` is encountered.
    ///
    /// Icom CI-V ends a read at the collision byte `0xFC` as well as at `0xFD`.
    /// Bytes read before a timeout are dropped, as in ``readUntil(terminator:timeout:)``.
    ///
    /// - Parameters:
    ///   - terminator: The byte that normally ends a frame.
    ///   - alternates: Further bytes that end the read early.
    ///   - timeout: Maximum time to wait for an ending byte.
    /// - Returns: The bytes read, ending with `terminator` or an alternate.
    /// - Throws: `RigError.timeout` if no ending byte arrives within `timeout`.
    public func readUntil(
        terminator: UInt8, orAnyOf alternates: Set<UInt8>, timeout: TimeInterval
    ) async throws -> Data {
        guard fileDescriptor >= 0 else {
            throw RigError.notConnected
        }

        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 1)
        let startTime = Date()
        var expired = false

        while true {
            let bytesRead = Darwin.read(fileDescriptor, &buffer, 1)

            if bytesRead == 1 {
                result.append(buffer[0])
                if buffer[0] == terminator || alternates.contains(buffer[0]) {
                    return result
                }
                // After the deadline, take what has already arrived without pausing.
                if expired { continue }
            } else if bytesRead < 0 && errno != EAGAIN && errno != EWOULDBLOCK {
                throw RigError.serialPortError("Read failed: \(String(cString: strerror(errno)))")
            } else if expired {
                throw RigError.timeout
            }

            if Date().timeIntervalSince(startTime) >= timeout {
                // Look once more before timing out. On a loaded Mac the task
                // can resume from a 1 ms pause after the whole timeout, with
                // the reply already in the driver's buffer; checking the
                // clock first timed out with the reply unread, and the next
                // command took it as its own. Hamlib waits with `select(2)`
                // (`port_wait_for_data_direct`, iofunc.c:742-758 at
                // ba5c3640c), which reports data that arrived during a stall.
                expired = true
                continue
            }
            // Brief sleep to avoid busy-waiting
            try await CATTransactionGate.pause(nanoseconds: 1_000_000) // 1ms
        }
    }

    /// Reads exactly `count` bytes with a total-elapsed timeout.
    ///
    /// Overrides the default protocol implementation with a tight
    /// `Darwin.read` accumulation loop that inherits the remaining
    /// time budget on each iteration. This avoids the double-timing
    /// cost of calling ``read(timeout:)`` in a loop (each iteration
    /// of that path would re-arm a full `Task.sleep`-paced poll).
    ///
    /// At low baud rates (≤ 4800 baud) a single OS-level read often
    /// returns 1–3 bytes of a 5-byte fixed-length frame; the loop
    /// keeps pumping bytes into the buffer until the frame is
    /// complete or the deadline elapses.
    public func readExact(count: Int, timeout: TimeInterval) async throws -> Data {
        precondition(count >= 0, "readExact count must be non-negative")
        if count == 0 { return Data() }

        guard fileDescriptor >= 0 else {
            throw RigError.notConnected
        }

        var result = Data()
        result.reserveCapacity(count)
        var chunk = [UInt8](repeating: 0, count: count)
        let deadline = Date().addingTimeInterval(timeout)

        while result.count < count {
            // Measured before the read, so the port is read once after the
            // deadline (see `readUntil(terminator:orAnyOf:timeout:)`).
            let expired = Date() >= deadline

            let want = count - result.count
            let bytesRead = Darwin.read(fileDescriptor, &chunk, want)

            if bytesRead > 0 {
                result.append(contentsOf: chunk[..<bytesRead])
                if result.count >= count {
                    return result
                }
                continue
            } else if bytesRead < 0 && errno != EAGAIN && errno != EWOULDBLOCK {
                throw RigError.serialPortError("Read failed: \(String(cString: strerror(errno)))")
            } else if expired {
                throw RigError.timeout
            }

            try await CATTransactionGate.pause(nanoseconds: 1_000_000) // 1 ms
        }

        return result
    }

    /// Flushes input and output buffers.
    public func flush() async throws {
        guard fileDescriptor >= 0 else {
            throw RigError.notConnected
        }

        tcflush(fileDescriptor, TCIOFLUSH)
    }

    /// Asserts or clears the DTR modem line (used for DTR-keyed PTT).
    public func setDTR(_ enabled: Bool) async throws {
        try setModemLine(TIOCM_DTR, enabled: enabled)
    }

    /// Asserts or clears the RTS modem line (used for RTS-keyed PTT).
    public func setRTS(_ enabled: Bool) async throws {
        try setModemLine(TIOCM_RTS, enabled: enabled)
    }

    private func setModemLine(_ line: Int32, enabled: Bool) throws {
        guard fileDescriptor >= 0 else {
            throw RigError.notConnected
        }
        var flag = line
        let request = enabled ? TIOCMBIS : TIOCMBIC
        guard ioctl(fileDescriptor, request, &flag) == 0 else {
            throw RigError.serialPortError("Cannot set modem line: \(String(cString: strerror(errno)))")
        }
    }
}

#else
/// Non-macOS stub. SwiftRigControl is macOS-only by design, but the
/// declaration is preserved here so cross-platform tooling (Linting,
/// SourceKit indexers) doesn't trip on a missing symbol. Every method
/// throws `RigError.serialPortError` if reached at runtime.
public actor IOKitSerialPort: SerialTransport {
    public var isOpen: Bool { false }

    /// `IOKitSerialPort` is only available on macOS.
    ///
    /// On non-macOS platforms, calling this initializer is a programming error — all
    /// subsequent operations will throw `RigError.serialPortError`.
    /// `IOKitSerialPort` is macOS-only; this initializer is marked
    /// `@available(*, unavailable)` and will fail at compile time
    /// on any other platform.
    @available(*, unavailable, message: "IOKitSerialPort is only available on macOS")
    public init(configuration: SerialConfiguration) {
        // Unreachable: @available(*, unavailable) prevents any call-site from reaching this.
        fatalError("IOKitSerialPort is only available on macOS")
    }

    public func open() async throws {
        throw RigError.serialPortError("IOKitSerialPort is only available on macOS")
    }

    public func close() async {}

    public func write(_ data: Data) async throws {
        throw RigError.serialPortError("IOKitSerialPort is only available on macOS")
    }

    public func read(timeout: TimeInterval) async throws -> Data {
        throw RigError.serialPortError("IOKitSerialPort is only available on macOS")
    }

    public func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        throw RigError.serialPortError("IOKitSerialPort is only available on macOS")
    }

    /// Non-macOS stub — always throws `RigError.serialPortError`.
    public func readExact(count: Int, timeout: TimeInterval) async throws -> Data {
        throw RigError.serialPortError("IOKitSerialPort is only available on macOS")
    }

    public func flush() async throws {
        throw RigError.serialPortError("IOKitSerialPort is only available on macOS")
    }

    /// Non-macOS stub — always throws `RigError.serialPortError`.
    public func setDTR(_ enabled: Bool) async throws {
        throw RigError.serialPortError("IOKitSerialPort is only available on macOS")
    }

    /// Non-macOS stub — always throws `RigError.serialPortError`.
    public func setRTS(_ enabled: Bool) async throws {
        throw RigError.serialPortError("IOKitSerialPort is only available on macOS")
    }
}
#endif
