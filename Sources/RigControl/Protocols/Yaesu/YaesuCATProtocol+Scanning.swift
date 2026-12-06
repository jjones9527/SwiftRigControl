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
        try await withCATTransaction {
            try await sendSetCommand("SC1")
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
