import Foundation

extension RigController {

    /// Whether this radio's clock can be read and set.
    public var supportsRadioClock: Bool {
        get async {
            guard let p = proto as? any SupportsClock else { return false }
            return await p.supportsClock(model: radio.fullName)
        }
    }

    /// Sets the radio's clock.
    /// - Throws: `RigError.invalidParameter` for out-of-range fields (before
    ///   any I/O), `RigError.unsupportedOperation` when the radio has no
    ///   clock command, or a protocol error.
    public func setRadioClock(_ clock: RigClock) async throws {
        guard connected else { throw RigError.notConnected }
        guard await supportsRadioClock, let p = proto as? any SupportsClock else {
            throw RigError.unsupportedOperation("\(radio.fullName) has no clock command")
        }
        try clock.validate()
        try await p.setClock(clock)
    }

    /// Reads the radio's clock.
    public func radioClock() async throws -> RigClock {
        guard connected else { throw RigError.notConnected }
        guard await supportsRadioClock, let p = proto as? any SupportsClock else {
            throw RigError.unsupportedOperation("\(radio.fullName) has no clock command")
        }
        return try await p.readClock()
    }
}
