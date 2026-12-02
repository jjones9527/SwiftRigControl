import Foundation

/// Antenna selection and independently known transmit/receive routes.
/// Numbers are one-based protocol identities; a dedicated RX input may have
/// a sparse identity such as 5. Nil routes are unknown, not the selected port.
public struct AntennaRouting: Sendable, Equatable {
    /// The antenna selection reported by the radio.
    public let selected: Int
    /// The transmit antenna, or nil when firmware/menu evidence is ambiguous.
    public let transmit: Int?
    /// The receive antenna, or nil when it is not reported.
    public let receive: Int?

    /// Creates a routing result without inferring missing routes.
    /// - Parameters:
    ///   - selected: Radio-reported antenna selection.
    ///   - transmit: Known transmit port, if any.
    ///   - receive: Known receive port, if any.
    public init(selected: Int, transmit: Int?, receive: Int?) {
        self.selected = selected
        self.transmit = transmit
        self.receive = receive
    }
}

/// Radios with explicitly mapped antenna receiver targeting and route readback.
public protocol SupportsAntennaRouting: SupportsAntenna {
    /// Selects an antenna for an explicitly addressed receiver.
    /// - Parameters:
    ///   - index: A valid transmit/combined antenna choice for the model.
    ///   - vfo: Receiver to address; unsupported targets throw before I/O.
    func selectAntenna(_ index: Int, vfo: VFO) async throws
    /// Reads antenna routes for an explicitly addressed receiver.
    /// - Parameter vfo: Receiver to address.
    /// - Returns: Selection and known routes, without filling unknown fields.
    func antennaRouting(vfo: VFO) async throws -> AntennaRouting
}
