import Foundation

// MARK: - Antenna selection (Phase 4.4)

extension RigController {

    /// Selects the active antenna.
    ///
    /// Indexing is 1-based to match how the operator and the radio
    /// front panel refer to antenna jacks ("ANT 1", "ANT 2"). Most
    /// supported multi-antenna radios have two jacks.
    ///
    /// - Parameter index: Antenna number (1-based), in
    ///   `1...capabilities.antennaCount`.
    /// - Throws:
    ///   - ``RigError/notConnected`` if not connected.
    ///   - ``RigError/unsupportedOperation(_:)`` if the radio does
    ///     not support software antenna selection (i.e.
    ///     `capabilities.antennaCount <= 1`).
    ///   - ``RigError/invalidParameter(_:)`` if `index` is out of
    ///     range.
    ///   - ``RigError/commandFailed(_:)`` if the radio rejects the
    ///     command — common when an optional tuner (e.g., KAT-2 on
    ///     the K2) isn't installed.
    public func selectAntenna(_ index: Int) async throws {
        try requireConnected()
        let p = try requireTrait((any SupportsAntenna).self, named: "Antenna selection")
        try await p.selectAntenna(index)
    }

    // rigctld can explicitly set the supported Icom RX antenna option.
    func selectIcomAntennaWithRXOption(_ index: Int, rxOption: UInt8) async throws {
        try requireConnected()
        guard let icom = proto as? IcomCIVProtocol, icom.hasRXAntennaOption else {
            throw RigError.unsupportedOperation("RX antenna option is not supported")
        }
        try await icom.selectAntenna(index, rxOption: rxOption)
    }

    func icomAntennaRoutingWithRXOption() async throws -> (index: Int, option: UInt8) {
        try requireConnected()
        guard let icom = proto as? IcomCIVProtocol, icom.hasRXAntennaOption else {
            throw RigError.unsupportedOperation("RX antenna option is not supported")
        }
        let routing = try await icom.readAntenna()
        guard let option = routing.option else { throw RigError.invalidResponse }
        return (routing.index, option)
    }

    func yaesuAntennaRouting() async throws -> (current: Int, tx: Int, rx: Int) {
        try requireConnected()
        guard let yaesu = proto as? YaesuCATProtocol else {
            throw RigError.unsupportedOperation("Yaesu antenna routing is not supported")
        }
        if yaesu.receiverSettingsModel == .ft2000 {
            return try await yaesu.ft2000AntennaRouting()
        }
        return try await yaesu.ftdx3000AntennaRouting()
    }

    /// Reads the currently-selected antenna.
    /// FT-2000 returns its transmit antenna even when its separate RX input is active.
    /// FTDX-3000 returns the AN selection (1–3); ANT3 menu routing can
    /// direct transmission to a different connector.
    ///
    /// - Returns: Antenna number (1-based).
    /// - Throws: ``RigError/notConnected``,
    ///   ``RigError/unsupportedOperation(_:)``.
    public func antenna() async throws -> Int {
        try requireConnected()
        let p = try requireTrait((any SupportsAntenna).self, named: "Antenna selection")
        return try await p.getAntenna()
    }

    /// Internal: shared guard.
    private func requireConnected() throws {
        guard connected else { throw RigError.notConnected }
    }
}
