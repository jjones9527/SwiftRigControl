import Foundation
import RigControl

/// A ``SerialTransport`` that forwards to another transport and logs the wire.
///
/// Every write is printed to stderr as `TX hh hh …` and every successful read
/// as `RX hh hh …`, each with a local millisecond timestamp and a printable
/// ASCII rendering (for text protocols such as the K2 and TH-D72). It also
/// keeps byte counters and the list of written chunks, so a bench tool can
/// assert "no bytes sent" or "no `07` select frame was written".
///
/// ```swift
/// let inner = TracingTransport.serialPort(for: radio, path: port, baudRate: nil)
/// let tracer = TracingTransport(wrapping: inner)
/// let rig = try RigController(radio: radio, transport: tracer)
/// ```
public actor TracingTransport: SerialTransport {
    private let inner: any SerialTransport
    private let label: String

    /// Whether lines are printed. Counters are kept either way.
    public var isTracing: Bool

    /// Total bytes written through this transport.
    public private(set) var writeCount = 0

    /// Total bytes successfully read through this transport.
    public private(set) var readCount = 0

    /// Every chunk written, in order.
    public private(set) var writes: [Data] = []

    /// When the last byte was read, if any.
    public private(set) var lastReadDate: Date?

    /// Wraps `inner`.
    ///
    /// - Parameters:
    ///   - inner: The transport that does the real I/O.
    ///   - label: Prefix for each trace line (empty by default).
    ///   - tracing: `false` keeps the counters but prints nothing.
    public init(wrapping inner: any SerialTransport, label: String = "", tracing: Bool = true) {
        self.inner = inner
        self.label = label
        self.isTracing = tracing
    }

    /// Turns line printing on or off.
    public func setTracing(_ on: Bool) { isTracing = on }

    // MARK: - SerialTransport

    public func open() async throws {
        log("--", Data("open".utf8), hex: false)
        try await inner.open()
    }

    public func close() async {
        await inner.close()
        log("--", Data("close".utf8), hex: false)
    }

    public func write(_ data: Data) async throws {
        writeCount += data.count
        writes.append(data)
        log("TX", data)
        try await inner.write(data)
    }

    public func read(timeout: TimeInterval) async throws -> Data {
        record(try await inner.read(timeout: timeout))
    }

    public func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        record(try await inner.readUntil(terminator: terminator, timeout: timeout))
    }

    public func readExact(count: Int, timeout: TimeInterval) async throws -> Data {
        record(try await inner.readExact(count: count, timeout: timeout))
    }

    public var isOpen: Bool {
        get async { await inner.isOpen }
    }

    public func flush() async throws {
        try await inner.flush()
    }

    public func setDTR(_ enabled: Bool) async throws {
        try await inner.setDTR(enabled)
    }

    public func setRTS(_ enabled: Bool) async throws {
        try await inner.setRTS(enabled)
    }

    // MARK: - Queries for bench checks

    /// The written chunks from index `start` on (use `writes.count` as a mark).
    public func writes(since start: Int) -> [Data] {
        Array(writes[min(start, writes.count)...])
    }

    /// Whether any chunk written since `start` contains `bytes` in sequence.
    public func wrote(_ bytes: [UInt8], since start: Int = 0) -> Bool {
        writes(since: start).contains { TracingTransport.contains(Array($0), bytes) }
    }

    /// The CI-V frames written since `start`, each as `[command, payload…]`
    /// (the `FE FE to from` header and `FD` stripped).
    public func civCommands(since start: Int = 0) -> [[UInt8]] {
        writes(since: start).flatMap { TracingTransport.civBodies(in: Array($0)) }
    }

    /// Splits `bytes` into CI-V frame bodies (command and payload).
    public static func civBodies(in bytes: [UInt8]) -> [[UInt8]] {
        var bodies: [[UInt8]] = []
        var i = 0
        while i + 1 < bytes.count {
            if bytes[i] == 0xFE, bytes[i + 1] == 0xFE {
                var j = i + 2
                while j < bytes.count, bytes[j] == 0xFE { j += 1 }
                guard let end = bytes[j...].firstIndex(of: 0xFD) else { break }
                // to, from, then the body.
                if end - j > 2 { bodies.append(Array(bytes[(j + 2)..<end])) }
                i = end + 1
            } else {
                i += 1
            }
        }
        return bodies
    }

    /// Whether `haystack` contains `needle` as a contiguous run.
    public static func contains(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
        guard !needle.isEmpty, haystack.count >= needle.count else { return needle.isEmpty }
        for start in 0...(haystack.count - needle.count)
        where haystack[start..<(start + needle.count)].elementsEqual(needle) {
            return true
        }
        return false
    }

    /// Hex rendering, `hh hh …`.
    public static func hex(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    // MARK: - Building the inner transport

    /// An ``IOKitSerialPort`` configured exactly as
    /// `RigController(radio:connection: .serial(path:baudRate:))` configures
    /// it: the radio's `serialDefaults` (stop bits, parity, flow control) and
    /// its default baud rate unless `baudRate` is given.
    ///
    /// - Parameters:
    ///   - radio: The radio definition.
    ///   - path: Device path.
    ///   - baudRate: Override; `nil` uses `radio.defaultBaudRate`.
    /// - Returns: An unopened serial port.
    public static func serialPort(for radio: RadioDefinition, path: String, baudRate: Int?) -> IOKitSerialPort {
        let d = radio.serialDefaults
        return IOKitSerialPort(configuration: SerialConfiguration(
            path: path, baudRate: baudRate ?? radio.defaultBaudRate, dataBits: 8,
            stopBits: d.stopBits, parity: d.parity,
            hardwareFlowControl: d.hardwareFlowControl,
            softwareFlowControl: d.softwareFlowControl))
    }

    /// An ``IcomLANTransport`` built as `RigctldEmulator -l` builds it:
    /// `host[:port]` (control port 50001 by default), credentials from
    /// `ICOM_LAN_USER` / `ICOM_LAN_PASSWORD` only. Credentials are never printed.
    ///
    /// - Parameters:
    ///   - radio: The radio definition (one of the LAN-capable Icom models).
    ///   - hostAndPort: `host` or `host:port`.
    ///   - autoReconnect: Passed to ``IcomLANConfiguration``.
    /// - Returns: An unopened LAN transport.
    /// - Throws: Configuration errors from the library.
    public static func icomLAN(for radio: RadioDefinition, hostAndPort: String,
                               autoReconnect: Bool = false) throws -> IcomLANTransport {
        let parts = hostAndPort.split(separator: ":", maxSplits: 1).map(String.init)
        let environment = ProcessInfo.processInfo.environment
        let configuration = try IcomLANConfiguration(
            host: parts[0], controlPort: parts.count == 2 ? (UInt16(parts[1]) ?? 50001) : 50001,
            username: environment["ICOM_LAN_USER"] ?? "",
            password: environment["ICOM_LAN_PASSWORD"] ?? "",
            autoReconnect: autoReconnect)
        return try IcomLANTransport(configuration: configuration, for: radio)
    }

    // MARK: - Private

    private func record(_ data: Data) -> Data {
        if !data.isEmpty {
            readCount += data.count
            lastReadDate = Date()
            log("RX", data)
        }
        return data
    }

    private func log(_ direction: String, _ data: Data, hex: Bool = true) {
        guard isTracing else { return }
        let body: String
        if hex {
            let ascii = String(data.map { (0x20...0x7E).contains($0) ? Character(UnicodeScalar($0)) : "." })
            body = "\(TracingTransport.hex(data))  |\(ascii)|"
        } else {
            body = String(decoding: data, as: UTF8.self)
        }
        let line = "\(TracingTransport.timestamp()) \(label)\(direction) \(body)\n"
        FileHandle.standardError.write(Data(line.utf8))
    }

    /// Local time, `HH:mm:ss.SSS`.
    public static func timestamp(_ date: Date = Date()) -> String {
        let seconds = date.timeIntervalSince1970
        var t = time_t(seconds)
        var parts = tm()
        localtime_r(&t, &parts)
        let ms = Int((seconds - Double(t)) * 1000)
        return String(format: "%02d:%02d:%02d.%03d", parts.tm_hour, parts.tm_min, parts.tm_sec, ms)
    }
}
