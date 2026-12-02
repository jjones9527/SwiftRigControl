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

    /// Response separator character
    private static let separator = "\n"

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
        // Real Hamlib rigctld always terminates a default-protocol
        // response with `RPRT <n>\n`, whether the response includes
        // data or not.  Data (if present) goes on its own line(s),
        // followed by the RPRT trailer.
        //
        // Historically we omitted the RPRT trailer for successful
        // responses ("just the data, one value per line") — that
        // works for read-side commands like `f` because the value
        // itself terminates the response, but breaks Hamlib's
        // client-side parser for write-side commands (`T 0`, `F <hz>`,
        // `M USB 2400`) where an empty data set produced a bare `\n`.
        // Hamlib's `netrigctl` treats the bare newline as an invalid
        // response and returns `-5 Communication timed out`, which
        // Direwolf logs as a "Hamlib Error: rig_set_ptt command"
        // (jjones9527/SwiftRigControl#15).
        //
        // Fix: always emit `RPRT <n>\n` after the data.  Matches
        // real Hamlib rigctld's wire format precisely.
        var output = ""
        if !data.isEmpty {
            output += data.joined(separator: Self.separator) + Self.separator
        }
        // `\dump_state` / `\dump_caps` mirror Hamlib's `ARG_OUT`
        // path — netrigctl reads exactly the fields inside the
        // payload and stops. An RPRT trailer after that gets
        // orphaned in the socket buffer.
        if !suppressRPRTTrailer {
            output += returnCode.description + Self.separator
        }
        return output
    }

    /// Format response for extended protocol
    ///
    /// Returns verbose response with command echo, data, and return code.
    ///
    /// - Returns: Formatted response string
    public func formatExtended() -> String {
        if case .getReceiverSetting(let setting, _) = command {
            let value = data.first.map { "\(setting.fieldLabel): \($0)\n" } ?? ""
            return "get_\(setting.rawValue):\n" + value + returnCode.description + Self.separator
        }
        if case .setReceiverSetting(let setting, let value, _) = command {
            let text = setting == .repeaterShift ? (value == 0 ? "None" : value < 0 ? "-" : "+") : String(value)
            return "set_\(setting.rawValue): \(text)\n" + returnCode.description + Self.separator
        }
        // Hamlib 49d0aeb rigctld: get_dcd is ARG_OUT with the
        // field label "DCD" (rigctl_parse.c:392,3581-3602).
        if command == .getDCD {
            let value = data.first.map { "DCD: \($0)\n" } ?? ""
            return "get_dcd:\n" + value + returnCode.description + Self.separator
        }
        // get_lock_mode is ARG_OUT with the field label "Locked"
        // (rigctl_parse.c:419,6576-6606).
        if command == .getLockMode {
            let value = data.first.map { "Locked: \($0)\n" } ?? ""
            return "get_lock_mode:\n" + value + returnCode.description + Self.separator
        }
        var lines: [String] = []

        // Echo command with data if present
        if let command = command {
            if data.isEmpty {
                lines.append("\(command.longName):")
            } else {
                lines.append("\(command.longName): \(data.joined(separator: " "))")
            }
        } else if !data.isEmpty {
            // No command echo, just data
            lines.append(contentsOf: data)
        }

        // Append return code
        lines.append(returnCode.description)

        return lines.joined(separator: Self.separator) + Self.separator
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
