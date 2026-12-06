import Foundation

// MARK: - VFO scan (kenwood_scan)
//
// Hamlib kenwood.c `kenwood_scan` ignores the scan type and sends "SC1" to
// start and "SC0" to stop; the TS-990S takes two digits ("SC01" / "SC00").
// Every Kenwood-text backend that declares `scan_ops` declares only
// RIG_SCAN_VFO (TS-2000 `TS2000_SCAN_OP`, TS-590 `TS590_SCAN_OPS`, TS-570,
// TS-450S, TS-690S, TS-940S, TS-990S, TX-500), so only `.vfo` is accepted here
// rather than letting `.memory` start whatever the front panel is showing.
// The radio keeps scanning until it finds a signal or `stopScan` is called.

extension KenwoodProtocol: SupportsScanning {

    public func startScan(_ kind: ScanKind) async throws {
        guard kind == .vfo, capabilities.supportsVFOScan else {
            throw RigError.unsupportedOperation("Scan kind \(kind.rawValue) is not supported by this radio")
        }
        try await withCATTransaction {
            try await sendSetCommand(scanCommand(start: true))
        }
    }

    public func stopScan() async throws {
        guard capabilities.supportsVFOScan else {
            throw RigError.unsupportedOperation("Scanning is not supported by this radio")
        }
        try await withCATTransaction {
            try await sendSetCommand(scanCommand(start: false))
        }
    }

    private func scanCommand(start: Bool) -> String {
        let digit = start ? "1" : "0"
        return receiverSettingsModel == .ts990s ? "SC0" + digit : "SC" + digit
    }
}
