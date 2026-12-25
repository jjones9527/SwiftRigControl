import Foundation

// Dummy radio: scanning and antenna selection.

extension DummyCATProtocol {

    // MARK: - Scanning

    public func startScan(_ kind: ScanKind) async throws {
        try requireConnected()
        // The dummy is permissive by default — any kind succeeds.
        // The real protocols gate on capabilities; tests that need
        // to verify capability gating should use IcomCIVProtocol
        // with a stripped-down RigCapabilities instead.
        scanState = kind
    }

    public func stopScan() async throws {
        try requireConnected()
        scanState = nil
    }

    /// Test/preview helper — currently-active scan kind, or nil if
    /// no scan is running. Not part of `CATProtocol`.
    public var activeScan: ScanKind? {
        scanState
    }

    // MARK: - Antenna selection

    public func selectAntenna(_ index: Int) async throws {
        try requireConnected()
        guard capabilities.antennaCount > 1 else {
            throw RigError.unsupportedOperation("Antenna selection not supported by this radio")
        }
        guard (1...capabilities.antennaCount).contains(index) else {
            throw RigError.invalidParameter(
                "Antenna index \(index) out of range (1...\(capabilities.antennaCount))"
            )
        }
        antennaIndex = index
    }

    public func getAntenna() async throws -> Int {
        try requireConnected()
        guard capabilities.antennaCount > 1 else {
            throw RigError.unsupportedOperation("Antenna selection not supported by this radio")
        }
        return antennaIndex
    }
}
