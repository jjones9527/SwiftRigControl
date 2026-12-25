import Foundation

// MARK: - Serial framing override
//
// Hamlib lets the operator override a backend's framing per connection
// (`rigctl -C stop_bits=1`, `serial_parity`, `serial_handshake`). Some
// USB-serial adapters need it: on 2026-12-09 a PL2303-style adapter on
// the bench K2 corrupted most replies at the K2's 8-N-2 (Hamlib
// `k2.c:133`) and was clean at 8-N-1, and Hamlib itself only worked with
// `-C stop_bits=1`.

extension RadioDefinition {

    /// Returns a copy of this definition that opens its serial port with
    /// different framing.
    ///
    /// Each definition carries the stop bits, parity and flow control that
    /// Hamlib and the manufacturer specify for the radio (``serialDefaults``).
    /// Override them only when the link in between needs something else,
    /// typically a USB-serial adapter that mishandles two stop bits. This is
    /// the equivalent of Hamlib's `-C stop_bits=…`, `serial_parity=…` and
    /// `serial_handshake=…`.
    ///
    /// Everything else about the definition is kept, and a later
    /// ``withCivAddress(_:)`` keeps the override. The framing applies to
    /// ``ConnectionType/serial(path:baudRate:)`` connections; TCP, LAN and
    /// XPC connections ignore it.
    ///
    /// ```swift
    /// // A K2 behind an adapter that garbles 8-N-2:
    /// let k2 = RadioDefinition.Elecraft.k2
    ///     .withSerialDefaults(.init(stopBits: 1))
    /// let rig = try RigController(
    ///     radio: k2,
    ///     connection: .serial(path: "/dev/cu.usbserial-14240", baudRate: nil)
    /// )
    /// try await rig.connect()
    /// ```
    ///
    /// - Parameter serialDefaults: The framing to use instead of the radio's.
    /// - Returns: A copy of this definition with `serialDefaults` replaced.
    public func withSerialDefaults(_ serialDefaults: SerialDefaults) -> RadioDefinition {
        var rebuilder: (@Sendable (UInt8?) -> RadioDefinition)?
        if let rebuild = civAddressRebuilder {
            rebuilder = { rebuild($0).withSerialDefaults(serialDefaults) }
        }
        return RadioDefinition(
            manufacturer: manufacturer,
            model: model,
            defaultBaudRate: defaultBaudRate,
            capabilities: capabilities,
            civAddress: civAddress,
            verificationStatus: verificationStatus,
            serialDefaults: serialDefaults,
            protocolFactory: protocolFactory,
            civAddressRebuilder: rebuilder,
            hostRequirement: hostRequirement,
            preferredDataMode: preferredDataMode
        )
    }
}
