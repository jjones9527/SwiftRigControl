import Foundation

// MARK: - VFO scan (newcat_scan)
//
// Hamlib newcat.c:7654 sends `SC<ch>;` and every newcat backend that declares
// `scan_ops` declares only RIG_SCAN_VFO. The radio takes 0 = stop, 1 = scan up
// (what rigctl's `g VFO 1` sends) and 2 = scan down.
//
// Divergence: Hamlib's function returns -RIG_EINVAL for anything that is not
// RIG_SCAN_VFO before it builds the command, which includes RIG_SCAN_STOP, so
// the `SC0;` it formats for a stop is unreachable through `rig_scan`. Here
// `stopScan` sends `SC0;` so a scan can actually be cancelled.

extension YaesuCATProtocol: SupportsScanning {

    public func startScan(_ kind: ScanKind) async throws {
        guard kind == .vfo, capabilities.supportsVFOScan else {
            throw RigError.unsupportedOperation("Scan kind \(kind.rawValue) is not supported by this radio")
        }
        try await startVFOScan(channel: 1)
    }

    /// Sends `SC<channel>;` as Hamlib's `newcat_scan` does, so rigctld's
    /// `g VFO <channel>` reaches the radio unchanged.
    ///
    /// ```swift
    /// try await radio.startVFOScan(channel: 2)   // scan down
    /// ```
    /// - Parameter channel: 0 stops, 1 scans up, 2 scans down.
    /// - Throws: `RigError.unsupportedOperation` when the radio has no VFO scan,
    ///   `RigError.invalidParameter` for any other value.
    public func startVFOScan(channel: Int) async throws {
        guard capabilities.supportsVFOScan else {
            throw RigError.unsupportedOperation("Scan kind vfo is not supported by this radio")
        }
        guard (0...2).contains(channel) else {
            throw RigError.invalidParameter("VFO scan direction must be 0 (stop), 1 (up) or 2 (down)")
        }
        try await withCATTransaction {
            try await sendSetCommand("SC\(channel)")
        }
    }

    public func stopScan() async throws {
        guard capabilities.supportsVFOScan else {
            throw RigError.unsupportedOperation("Scanning is not supported by this radio")
        }
        try await withCATTransaction {
            try await sendSetCommand("SC0")
        }
    }
}
