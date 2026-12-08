import Foundation
import Network

extension RigControlServer {
    /// IPv4 loopback, for a server that only apps on this Mac can reach:
    /// `RigControlServer(rigController: rig, listenAddress: RigControlServer.loopbackAddress)`.
    /// The same as `rigctld -T 127.0.0.1`.
    public static let loopbackAddress = "127.0.0.1"

    /// Builds the listener, bound to `listenAddress` when one is given.
    ///
    /// Hamlib `rigctld -T` resolves the address with `getaddrinfo`
    /// (`tests/rigctld.c:628`, `:965` at 75706af). Here it must be a numeric IPv4 or IPv6
    /// address: a host name could resolve to several addresses, or to
    /// none at the moment the server starts, and the caller would not
    /// learn which interface is exposed.
    ///
    /// - Returns: `nil` if the address is not numeric or the listener
    ///   cannot be created.
    static func makeListener(parameters: NWParameters, port: UInt16,
                             listenAddress: String?) -> NWListener? {
        let nwPort = NWEndpoint.Port(integerLiteral: port)
        guard let listenAddress else {
            return try? NWListener(using: parameters, on: nwPort)
        }
        guard let host = numericHost(listenAddress) else { return nil }
        parameters.requiredLocalEndpoint = .hostPort(host: host, port: nwPort)
        return try? NWListener(using: parameters)
    }

    /// The address as an IP host, or `nil` if it is not a numeric address.
    static func numericHost(_ address: String) -> NWEndpoint.Host? {
        if let v4 = IPv4Address(address) { return .ipv4(v4) }
        if let v6 = IPv6Address(address) { return .ipv6(v6) }
        return nil
    }
}
