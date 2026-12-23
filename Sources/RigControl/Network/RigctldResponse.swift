import Foundation

/// Formats responses for rigctld protocol.
///
/// Supports both Default and Extended response protocols:
/// - **Default Protocol**: Minimal responses with just the data
/// - **Extended Protocol**: Verbose responses with command echo and return codes
///
/// ## Examples
///
/// ### Default Protocol
/// ```
/// Client: f\n
/// Server: 14230000\n
/// ```
///
/// ### Extended Protocol
/// ```
/// Client: \get_freq\n
/// Server: get_freq: 14230000\n
/// Server: RPRT 0\n
/// ```
public struct RigctldResponse: Sendable {
    /// Response data
    public let data: [String]

    /// Command that was executed (for extended protocol)
    public let command: RigctldCommand?

    /// Return code (for extended protocol)
    public let returnCode: RigctldProtocol.ReturnCode

    /// Whether to omit the trailing `RPRT <n>\n` in default-protocol
    /// output. Real Hamlib rigctld omits the RPRT trailer for
    /// commands declared with `ARG_OUT` that carry their own
    /// protocol-defined terminators inside the payload — including
    /// `\get_dcd`, `\dump_state` and `\dump_caps`. netrigctl reads a fixed
    /// number of fields off the wire for these; a stray `RPRT 0\n`
    /// afterwards stays in the socket buffer and corrupts the very
    /// next command's response.
    public let suppressRPRTTrailer: Bool

    /// Text `send_cmd` printed after the radio was written to, verbatim
    /// (it may hold NUL bytes and lack a final newline). Extended replies
    /// put it after `Reply: `.
    var rawReply: String?

    /// The `RPRT` number when it isn't ``returnCode``'s raw value. Hamlib's
    /// `rig_mW2power` and `k4_mW2power` return `RIG_ETRUNC` *positive*
    /// (`src/rig.c:7586`, `rigs/kenwood/k3.c:2478` at 814b01163), so rigctld
    /// prints `RPRT 10`; ``returnCode`` is then `.argTruncated`.
    private(set) var wireCode: Int?

    /// The `RPRT <n>` line rigctld prints for this response.
    var rprtLine: String { wireCode.map { "RPRT \($0)" } ?? returnCode.description }

    /// Hamlib's positive `RIG_ETRUNC`: `RPRT 10` and no value.
    init(positiveTruncationFor command: RigctldCommand?) {
        self.init(error: .argTruncated, command: command)
        self.wireCode = 10
    }

    /// Create a successful response
    ///
    /// - Parameters:
    ///   - data: Response data lines
    ///   - command: Command that was executed (optional, for extended protocol)
    ///   - suppressRPRTTrailer: Omit the trailing `RPRT` line in
    ///     default protocol mode for successful ARG_OUT responses, such as
    ///     `\get_dcd`, `\dump_state` and `\dump_caps`.
    public init(data: [String], command: RigctldCommand? = nil, suppressRPRTTrailer: Bool = false) {
        self.data = data
        self.command = command
        self.returnCode = .ok
        self.suppressRPRTTrailer = suppressRPRTTrailer
    }

    /// Create a successful response with single value
    ///
    /// - Parameters:
    ///   - value: Response value
    ///   - command: Command that was executed (optional, for extended protocol)
    public init(value: String, command: RigctldCommand? = nil) {
        self.data = [value]
        self.command = command
        self.returnCode = .ok
        self.suppressRPRTTrailer = false
    }

    /// Create an error response
    ///
    /// - Parameters:
    ///   - returnCode: Error code
    ///   - command: Command that was executed (optional, for extended protocol)
    public init(error returnCode: RigctldProtocol.ReturnCode, command: RigctldCommand? = nil) {
        self.data = []
        self.command = command
        self.returnCode = returnCode
        self.suppressRPRTTrailer = false
    }

    /// Format response for default protocol
    ///
    /// Returns minimal response with just the data, one value per line.
    ///
    /// - Returns: Formatted response string
    public func formatDefault() -> String {
        // Hamlib rigctld framing (see RigctldWireFormat): getters print only
        // their values; commands without output end with `RPRT 0`; errors
        // print `RPRT <code>`.
        RigctldWireFormat.format(self, request: nil, vfoMode: false)
    }

    /// Format response for extended protocol
    ///
    /// Returns Hamlib's extended framing: `name:`, labeled values and the
    /// return code. Use ``format(request:vfoMode:)`` to include the
    /// arguments and VFO a client sent.
    ///
    /// - Returns: Formatted response string
    public func formatExtended() -> String {
        guard let command else { return rprtLine + "\n" }
        let request = RigctldRequest(command: command, extended: true, separator: "\n", vfo: nil, arguments: [])
        return RigctldWireFormat.format(self, request: request, vfoMode: false)
    }

    /// Formats the reply for a specific request, as Hamlib rigctld does.
    ///
    /// - Parameters:
    ///   - request: The parsed request, including any `+`/separator prefix.
    ///   - vfoMode: The connection's `vfo_opt`.
    /// - Returns: The wire reply.
    public func format(request: RigctldRequest, vfoMode: Bool) -> String {
        RigctldWireFormat.format(self, request: request, vfoMode: vfoMode)
    }

    /// As ``format(request:vfoMode:)``, leaving out the extended header when
    /// it was sent ahead of a command's prompts.
    func format(request: RigctldRequest, vfoMode: Bool, includeHeader: Bool) -> String {
        RigctldWireFormat.format(self, request: request, vfoMode: vfoMode, includeHeader: includeHeader)
    }

    /// Format response based on protocol mode
    ///
    /// - Parameter mode: Response protocol mode
    /// - Returns: Formatted response string
    public func format(mode: RigctldProtocol.ResponseMode) -> String {
        switch mode {
        case .default:
            return formatDefault()
        case .extended:
            return formatExtended()
        }
    }
}

/// Helper for creating common responses
public extension RigctldResponse {
    /// Create frequency response
    static func frequency(_ hz: UInt64, command: RigctldCommand? = nil) -> RigctldResponse {
        RigctldResponse(value: String(hz), command: command)
    }

    /// Create mode response
    static func mode(_ mode: String, passband: Int, command: RigctldCommand? = nil) -> RigctldResponse {
        RigctldResponse(data: [mode, String(passband)], command: command)
    }

    /// Create VFO response
    static func vfo(_ vfo: String, command: RigctldCommand? = nil) -> RigctldResponse {
        RigctldResponse(value: vfo, command: command)
    }

    /// Create PTT response
    static func ptt(_ enabled: Bool, command: RigctldCommand? = nil) -> RigctldResponse {
        RigctldResponse(value: enabled ? "1" : "0", command: command)
    }

    /// Create split VFO response
    static func splitVFO(enabled: Bool, txVFO: String, command: RigctldCommand? = nil) -> RigctldResponse {
        RigctldResponse(data: [enabled ? "1" : "0", txVFO], command: command)
    }

    /// Create power response
    static func power(_ watts: Int, command: RigctldCommand? = nil) -> RigctldResponse {
        RigctldResponse(value: String(watts), command: command)
    }

    /// Create OK response (for set commands)
    static func ok(command: RigctldCommand? = nil) -> RigctldResponse {
        RigctldResponse(data: [], command: command)
    }

    /// Create error response
    static func error(_ code: RigctldProtocol.ReturnCode, command: RigctldCommand? = nil) -> RigctldResponse {
        RigctldResponse(error: code, command: command)
    }
}
