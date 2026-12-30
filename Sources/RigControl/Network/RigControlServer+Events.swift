import Foundation

/// What a ``RigControlServer`` reports to its `eventHandler`, for the host
/// app's log. Clients are numbered from 1 in the order they connect.
public enum RigControlServerEvent: Sendable, Equatable {
    /// A client connected from `endpoint`.
    case clientConnected(client: Int, endpoint: String)
    /// A connection was closed unanswered: the server was full or stopping.
    case clientRejected(endpoint: String)
    /// A client's connection closed.
    case clientDisconnected(client: Int)
    /// A client set PTT (`T`); `reply` is the Hamlib reply, such as `RPRT 0`.
    case ptt(client: Int, enabled: Bool, reply: String, duration: Duration)
    /// Any other command took longer than
    /// ``RigControlServer/slowCommandThreshold``.
    case slowCommand(client: Int, command: String, duration: Duration)

    /// The event for a finished command, if it is one to report.
    static func forCommand(_ command: RigctldCommand, line: String, response: RigctldResponse,
                           client: Int, duration: Duration) -> RigControlServerEvent? {
        if case .setPTT(let enabled) = command {
            let reply = response.formatDefault().trimmingCharacters(in: .whitespacesAndNewlines)
            return .ptt(client: client, enabled: enabled, reply: reply, duration: duration)
        }
        guard duration > RigControlServer.slowCommandThreshold else { return nil }
        return .slowCommand(client: client, command: line, duration: duration)
    }
}

extension RigControlServer {
    /// A command that takes longer than this is reported as
    /// ``RigControlServerEvent/slowCommand(client:command:duration:)``.
    public static let slowCommandThreshold: Duration = .seconds(1)
}
