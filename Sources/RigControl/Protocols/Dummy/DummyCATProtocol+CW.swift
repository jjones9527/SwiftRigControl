import Foundation

// Dummy radio: CW keyer.

extension DummyCATProtocol {

    // MARK: - CW keyer

    public func setCWSpeed(_ speed: CWSpeed) async throws {
        try requireConnected()
        cwSpeed = speed
    }

    public func getCWSpeed() async throws -> CWSpeed {
        try requireConnected()
        return cwSpeed
    }

    public func setCWPitch(_ pitch: CWPitch) async throws {
        try requireConnected()
        cwPitch = pitch
    }

    public func getCWPitch() async throws -> CWPitch {
        try requireConnected()
        return cwPitch
    }

    public func setBreakIn(_ mode: BreakInMode) async throws {
        try requireConnected()
        breakInMode = mode
    }

    public func getBreakIn() async throws -> BreakInMode {
        try requireConnected()
        return breakInMode
    }

    public func sendCW(_ text: String) async throws {
        try requireConnected()
        // Same 30-char ASCII truncation as IcomCIVProtocol so the
        // dummy faithfully simulates Icom behavior for tests.
        let truncated = String(
            text.unicodeScalars
                .compactMap { $0.isASCII ? Character($0) : nil }
                .prefix(30)
        )
        lastCWMessage = truncated
        cwSending = true
    }

    public func stopCW() async throws {
        try requireConnected()
        cwSending = false
    }

    /// Test helper — returns the last text passed to ``sendCW(_:)``,
    /// post-truncation. Not part of `CATProtocol`.
    public var lastSentCW: String {
        lastCWMessage
    }

    /// Test helper — true if a CW message is in flight (set by
    /// ``sendCW(_:)``, cleared by ``stopCW()``). Real radios update
    /// this on a real timer; the dummy just tracks the explicit
    /// start/stop calls. Not part of `CATProtocol`.
    public var isSendingCW: Bool {
        cwSending
    }
}
