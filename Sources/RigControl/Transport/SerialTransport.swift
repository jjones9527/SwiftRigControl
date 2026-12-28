import Foundation

/// Protocol for serial port communication with radio transceivers.
///
/// This protocol abstracts the underlying serial port implementation,
/// allowing for different backends (IOKit, mock for testing, etc.)
public protocol SerialTransport: Actor {
    /// Opens the serial port connection.
    ///
    /// - Throws: `RigError.serialPortError` if port cannot be opened
    func open() async throws

    /// Closes the serial port connection.
    func close() async

    /// Writes data to the serial port.
    ///
    /// - Parameter data: The data to write
    /// - Throws: `RigError.serialPortError` if write fails
    func write(_ data: Data) async throws

    /// Reads data from the serial port.
    ///
    /// - Parameter timeout: Maximum time to wait for data in seconds
    /// - Returns: The data read from the port
    /// - Throws: `RigError.timeout` if no data received within timeout
    func read(timeout: TimeInterval) async throws -> Data

    /// Reads data until a specific terminator byte is found.
    ///
    /// - Parameters:
    ///   - terminator: The byte that marks the end of a frame
    ///   - timeout: Maximum time to wait for complete frame
    /// - Returns: The complete frame including the terminator
    /// - Throws: `RigError.timeout` if frame not received within timeout
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data

    /// Reads data until `terminator` or any byte in `alternates` is found.
    ///
    /// Icom CI-V uses this to end a read at a collision byte (`0xFC`) as well
    /// as at the `0xFD` frame end, as Hamlib's `read_icom_frame` does
    /// (`rigs/icom/frame.c`, `icom_block_end`), so a collision jam with no
    /// frame after it is seen at once instead of timing out.
    ///
    /// **Default implementation** (protocol extension below) ignores
    /// `alternates` and calls ``readUntil(terminator:timeout:)``, so existing
    /// conformers compile unchanged and keep their behaviour. Override it to
    /// end reads at the alternates too.
    ///
    /// ```swift
    /// let frame = try await transport.readUntil(terminator: 0xFD, orAnyOf: [0xFC], timeout: 1.0)
    /// ```
    ///
    /// - Parameters:
    ///   - terminator: The byte that normally ends a frame.
    ///   - alternates: Further bytes that end the read early.
    ///   - timeout: Maximum time to wait in seconds.
    /// - Returns: The bytes read, ending with `terminator` or an alternate.
    /// - Throws: `RigError.timeout` if no ending byte arrives within `timeout`.
    func readUntil(terminator: UInt8, orAnyOf alternates: Set<UInt8>, timeout: TimeInterval) async throws -> Data

    /// Reads exactly `count` bytes with a **total-elapsed** timeout.
    ///
    /// Accumulates bytes across multiple underlying reads until either
    /// `count` bytes have been received or `timeout` elapses. On
    /// timeout throws ``RigError/timeout`` regardless of how many
    /// partial bytes were received — matching the semantic of
    /// ``readUntil(terminator:timeout:)``.
    ///
    /// Use this for fixed-length binary protocols (Yaesu portable /
    /// FT-847 / FT-100 CAT, and any protocol with a per-command known
    /// response length) where a single underlying `read` may return a
    /// partial frame — particularly at low baud rates (≤ 4800 baud).
    /// At 4800 baud a 5-byte frame takes ~10 ms to transit, which is
    /// longer than typical read-poll intervals; without accumulation
    /// the caller receives 1–3 bytes and mistakes it for a
    /// malformed response.
    ///
    /// **Default implementation** provided as a protocol extension
    /// below wraps ``read(timeout:)`` and accumulates. This keeps
    /// existing external `SerialTransport` conformers source-
    /// compatible — they get correct behavior for free but can
    /// override for a more efficient direct-syscall implementation.
    ///
    /// - Parameters:
    ///   - count: Exact number of bytes to return.
    ///   - timeout: Total time budget in seconds.
    /// - Returns: Exactly `count` bytes.
    /// - Throws: ``RigError/timeout`` if the full count is not
    ///   received within the timeout; ``RigError/notConnected`` if
    ///   the port is closed.
    func readExact(count: Int, timeout: TimeInterval) async throws -> Data

    /// Checks if the port is currently open.
    var isOpen: Bool { get async }

    /// Flushes any pending data in input and output buffers.
    func flush() async throws

    /// Drives the DTR (Data Terminal Ready) modem control line.
    ///
    /// `open()` on a serial transport de-asserts DTR by default so that
    /// radios which use DTR as a hardware PTT signal (some Yaesu HF
    /// models with Menu 048 set to DTR, TS-590 with DTR-as-PTT, etc.)
    /// do not key on connect. Call this method with `true` only if a
    /// specific device requires DTR asserted for RX or for legacy
    /// PTT-via-DTR keying.
    ///
    /// Transports that have no modem control lines (e.g. TCP) implement
    /// this as a no-op.
    ///
    /// - Parameter enabled: `true` to assert DTR, `false` to de-assert.
    /// - Throws: `RigError.serialPortError` if the port is not open or
    ///   the underlying ioctl fails.
    func setDTR(_ enabled: Bool) async throws

    /// Drives the RTS (Request To Send) modem control line.
    ///
    /// `open()` on a serial transport de-asserts RTS by default so that
    /// radios which use RTS as a hardware PTT signal (Yaesu FT-DX10,
    /// FT-DX101, FT-991A, FT-450D, and many earlier HF models) do not
    /// key on connect. Call this method with `true` only if a specific
    /// device legitimately requires RTS asserted.
    ///
    /// Transports that have no modem control lines (e.g. TCP) implement
    /// this as a no-op.
    ///
    /// - Parameter enabled: `true` to assert RTS, `false` to de-assert.
    /// - Throws: `RigError.serialPortError` if the port is not open or
    ///   the underlying ioctl fails.
    func setRTS(_ enabled: Bool) async throws
}

// MARK: - Default readUntil(terminator:orAnyOf:timeout:) implementation

extension SerialTransport {
    /// Portable default: ignores `alternates` and waits for `terminator` with
    /// ``readUntil(terminator:timeout:)``, as transports did before the
    /// alternates existed. ``IOKitSerialPort``, ``TCPSerialTransport``,
    /// ``IcomLANTransport`` and ``MockSerialTransport`` override it to honour the alternates.
    ///
    /// - Parameters:
    ///   - terminator: The byte that ends a frame.
    ///   - alternates: Ignored by this default.
    ///   - timeout: Maximum time to wait in seconds.
    /// - Returns: The bytes read, ending with `terminator`.
    /// - Throws: `RigError.timeout` if `terminator` does not arrive in time.
    public func readUntil(
        terminator: UInt8, orAnyOf alternates: Set<UInt8>, timeout: TimeInterval
    ) async throws -> Data {
        try await readUntil(terminator: terminator, timeout: timeout)
    }
}

// MARK: - Default readExact implementation

extension SerialTransport {
    /// Portable default: repeatedly calls ``read(timeout:)`` with the
    /// remaining time budget and accumulates into a buffer until
    /// `count` bytes have been received or the total budget expires.
    ///
    /// Transports with direct file-descriptor access
    /// (``IOKitSerialPort``) override this with a tighter
    /// `Darwin.read` loop to avoid the per-iteration
    /// `Task.sleep` overhead of the shared `read(timeout:)`.
    public func readExact(count: Int, timeout: TimeInterval) async throws -> Data {
        precondition(count >= 0, "readExact count must be non-negative")
        if count == 0 { return Data() }

        var buffer = Data()
        buffer.reserveCapacity(count)
        let deadline = Date().addingTimeInterval(timeout)

        while buffer.count < count {
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                // Take what has already arrived before timing out: a task
                // stalled past its deadline on a loaded Mac must not leave a
                // complete reply for the next command (as IOKitSerialPort,
                // and Hamlib's select(2) wait). Bounded: at most one look per
                // byte still missing, each with no wait.
                for _ in 0..<(count - buffer.count) {
                    guard let chunk = try? await read(timeout: 0), !chunk.isEmpty else { break }
                    buffer.append(chunk.prefix(count - buffer.count))
                    if buffer.count == count { return buffer }
                }
                throw RigError.timeout
            }
            let chunk = try await read(timeout: remaining)
            if !chunk.isEmpty {
                let needed = count - buffer.count
                buffer.append(chunk.prefix(needed))
            }
        }
        return buffer
    }
}

/// Configuration for serial port connections.
public struct SerialConfiguration: Sendable {
    /// Path to the serial device (e.g., "/dev/cu.usbserial-A1B2C3")
    public let path: String

    /// Baud rate (bits per second)
    public let baudRate: Int

    /// Data bits (typically 8)
    public let dataBits: Int

    /// Stop bits (typically 1)
    public let stopBits: Int

    /// Parity (none, even, odd)
    public let parity: Parity

    /// Hardware flow control (RTS/CTS)
    public let hardwareFlowControl: Bool

    /// Software flow control (XON/XOFF)
    public let softwareFlowControl: Bool

    /// Serial-port parity setting. Almost every amateur-radio
    /// CAT interface uses `.none`; check the manufacturer's
    /// programmer reference if you're unsure.
    public enum Parity: String, Sendable {
        /// No parity bit. Default for all SwiftRigControl-supported radios.
        case none
        /// Even parity.
        case even
        /// Odd parity.
        case odd
    }

    /// Builds a new serial-port configuration.
    ///
    /// - Parameters:
    ///   - path: Device path (e.g. `"/dev/cu.usbserial-A1B2C3"`).
    ///   - baudRate: Bits per second. Each `RadioDefinition` ships
    ///     a `defaultBaudRate` you can use here when unsure.
    ///   - dataBits: Bits per character. 8 for every supported radio.
    ///   - stopBits: Stop bits. 1 for every supported radio.
    ///   - parity: Parity setting. `.none` for every supported radio.
    ///   - hardwareFlowControl: Enable RTS/CTS hardware flow control.
    ///   - softwareFlowControl: Enable XON/XOFF software flow control.
    public init(
        path: String,
        baudRate: Int = 9600,
        dataBits: Int = 8,
        stopBits: Int = 1,
        parity: Parity = .none,
        hardwareFlowControl: Bool = false,
        softwareFlowControl: Bool = false
    ) {
        self.path = path
        self.baudRate = baudRate
        self.dataBits = dataBits
        self.stopBits = stopBits
        self.parity = parity
        self.hardwareFlowControl = hardwareFlowControl
        self.softwareFlowControl = softwareFlowControl
    }
}
