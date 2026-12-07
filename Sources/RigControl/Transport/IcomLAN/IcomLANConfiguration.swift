import Foundation

/// Settings for an Icom LAN (network) session.
///
/// The credentials are the **network user** configured in the radio's own
/// menu, not an account of this library. The protocol obfuscates them into
/// a fixed 16-byte field, so both are limited to 16 printable ASCII
/// characters; longer values or other characters are refused rather than
/// sent as a login failure that looks like a wrong password.
///
/// Passwords are never logged and never appear in an error description, and
/// a configuration's `description`, `debugDescription` and `dump` show the
/// password as `<redacted>`. The `password` property itself still holds it.
///
/// - Important: Use the radio's network server on a trusted LAN only. The
///   Icom protocol sends the credentials through a fixed substitution table
///   (as Hamlib and wfview do), which anyone who can see the traffic can
///   reverse, and nothing else on the link is encrypted.
///
/// ```swift
/// let lan = try IcomLANConfiguration(host: "192.168.1.50", username: "user", password: "secret")
/// let transport = try IcomLANTransport(configuration: lan, for: .Icom.ic9700())
/// let rig = try RigController(radio: .Icom.ic9700(), transport: transport)
/// try await rig.connect()
/// ```
public struct IcomLANConfiguration: Sendable, Equatable {
    /// Which radio to use when the server advertises more than one.
    ///
    /// A radio's own server advertises exactly one. An RS-BA1 PC server may
    /// advertise several.
    public enum RadioSelection: Sendable, Equatable {
        /// The radio whose advertised name matches the radio definition
        /// (case-insensitive). The default.
        case matchingRadio
        /// The advertised radio at this position (0-based).
        case index(Int)
        /// The advertised radio with this name (case-insensitive).
        case name(String)
    }

    /// The radio's address (IPv4 literal or host name).
    public var host: String

    /// The radio's control port. Defaults to 50001; the radio assigns the
    /// CI-V and audio ports during the handshake.
    public var controlPort: UInt16

    /// The radio's network user name (at most 16 UTF-8 bytes).
    public let username: String

    /// That user's password (at most 16 UTF-8 bytes).
    public let password: String

    /// How to choose among advertised radios.
    public var radioSelection: RadioSelection

    /// Name this client reports to the radio (at most 16 bytes are sent).
    public var clientName: String

    /// How long the radio may stay silent on a socket before the session is
    /// declared lost. Default 5 s (ten missed pings); `nil` never gives up,
    /// leaving loss to show as command timeouts. Values outside 1 s...60 s are
    /// brought into that range (Hamlib's `net_liveness_timeout` rejects them).
    ///
    /// What "lost" does depends on ``autoReconnect``. A radio that disconnects
    /// the session (another client took it) always fails calls with
    /// ``IcomLANError/sessionLost(reason:)``. Plain silence does not: as in
    /// Hamlib, calls keep timing out instead, so a brief network hiccup cannot
    /// break control of a radio that comes back.
    public var livenessTimeout: Duration?

    /// Re-establish a lost session in the background, retrying after 1, 2, 4,
    /// 8, 16 and then every 30 seconds until it works or the transport is
    /// closed. Off by default, as in Hamlib. While a session is down, calls
    /// fail at once with ``IcomLANError/sessionLost(reason:)``; the radio
    /// refuses a new session for about 20 seconds after an unclean one.
    public var autoReconnect: Bool

    /// Longest credential the protocol can carry, in UTF-8 bytes.
    public static let maximumCredentialLength = 16

    /// Whether every character is printable ASCII (space to `~`), the range
    /// the protocol's substitution table covers. Other bytes map to zero and
    /// the radio rejects the login as a wrong password.
    static func isEncodable(_ credential: String) -> Bool {
        credential.utf8.allSatisfy { (0x20...0x7e).contains($0) }
    }

    /// Creates a configuration.
    ///
    /// - Throws: ``IcomLANError/credentialTooLong(field:)`` if the username or
    ///   password exceeds 16 UTF-8 bytes, or
    ///   ``IcomLANError/credentialNotEncodable(field:)`` if either holds a
    ///   character other than printable ASCII.
    public init(
        host: String,
        controlPort: UInt16 = 50001,
        username: String,
        password: String,
        radioSelection: RadioSelection = .matchingRadio,
        clientName: String = "SwiftRigControl",
        livenessTimeout: Duration? = .seconds(5),
        autoReconnect: Bool = false
    ) throws {
        guard username.utf8.count <= Self.maximumCredentialLength else {
            throw IcomLANError.credentialTooLong(field: "username")
        }
        guard password.utf8.count <= Self.maximumCredentialLength else {
            throw IcomLANError.credentialTooLong(field: "password")
        }
        guard Self.isEncodable(username) else { throw IcomLANError.credentialNotEncodable(field: "username") }
        guard Self.isEncodable(password) else { throw IcomLANError.credentialNotEncodable(field: "password") }
        self.host = host
        self.controlPort = controlPort
        self.username = username
        self.password = password
        self.radioSelection = radioSelection
        self.clientName = clientName
        self.livenessTimeout = livenessTimeout
        self.autoReconnect = autoReconnect
    }
}

extension IcomLANConfiguration: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The settings with the password shown as `<redacted>`.
    public var description: String {
        "IcomLANConfiguration(host: \(host), controlPort: \(controlPort), username: \(username), "
            + "password: <redacted>, radioSelection: \(radioSelection), clientName: \(clientName), "
            + "livenessTimeout: \(livenessTimeout.map { "\($0)" } ?? "nil"), autoReconnect: \(autoReconnect))"
    }

    /// Same as ``description``.
    public var debugDescription: String { description }

    /// The settings for `dump` and debuggers, with the password redacted.
    public var customMirror: Mirror {
        Mirror(self, children: [
            "host": host, "controlPort": controlPort, "username": username, "password": "<redacted>",
            "radioSelection": radioSelection, "clientName": clientName,
            "livenessTimeout": livenessTimeout as Any, "autoReconnect": autoReconnect,
        ], displayStyle: .struct)
    }
}

/// Why an Icom LAN session could not be established or was lost.
///
/// These are separate from ``RigError`` because callers need to tell a wrong
/// password from a radio that is simply busy or unreachable, and adding cases
/// to ``RigError`` would break every exhaustive `switch` over it.
public enum IcomLANError: Error, Sendable, Equatable {
    /// A credential is longer than the 16 bytes the protocol carries.
    case credentialTooLong(field: String)
    /// A credential holds a character other than printable ASCII, which the
    /// protocol's substitution table cannot carry.
    case credentialNotEncodable(field: String)
    /// The host name did not resolve to an IPv4 address.
    case invalidHost(String)
    /// The radio did not answer a handshake step. The radio holds a half-open
    /// session's slot for about 20 seconds, so an immediate retry can fail
    /// even when everything is correct.
    case handshakeTimeout(step: String)
    /// The radio rejected the user name or password.
    case authenticationFailed
    /// The radio rejected the login for another reason.
    case loginRejected(code: UInt32)
    /// The server's capabilities reply could not be used.
    case invalidResponse(String)
    /// No advertised radio matches the selection.
    case radioNotAdvertised(requested: String, advertised: [String])
    /// The radio's CI-V address differs from the radio definition's, so
    /// commands would be sent to the wrong address and simply time out.
    case civAddressMismatch(advertised: UInt8, configured: UInt8)
    /// The radio offers no audio path at the rate this session asks for.
    case unsupportedSampleRate(requested: Int, advertised: [Int])
    /// The radio refused the connection-info request.
    case connectionRefused(code: UInt32)
    /// The radio definition is not one of the six LAN-capable Icom models.
    case unsupportedRadio(String)
    /// The session ended: the radio disconnected us (often because another
    /// client took it), went silent, or a socket failed.
    case sessionLost(reason: LossReason)

    /// Why a session ended.
    public enum LossReason: Sendable, Equatable {
        case peerDisconnected
        case linkTimeout
        case socketError
    }
}
