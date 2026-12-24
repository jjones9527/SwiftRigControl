import Foundation
@testable import RigControl

/// Radio state the IC-9700 hardware tests need, checked before they start.
///
/// Measured on the radio 2026-12-24: the IC-9700 refuses a Main tune to the
/// band Sub is on ("Radio rejected frequency 144174000 Hz" with Sub on
/// 145 MHz), and refuses mode sets while Main is in DV or DR ("Radio rejected
/// mode lsb"; Hamlib sends the same bytes and gets the same refusal). The
/// two receivers cannot share a band. Without these checks the tests failed
/// part-way with a bare rejection.
enum IC9700Preconditions {

    /// A precondition the radio does not meet; the description says what to
    /// change on the front panel.
    struct NotMet: Error, CustomStringConvertible {
        let description: String
    }

    /// The IC-9700's bands, in Hz.
    static let bands: [(name: String, range: ClosedRange<UInt64>)] = [
        ("2 m", 144_000_000...148_000_000),
        ("70 cm", 430_000_000...450_000_000),
        ("23 cm", 1_240_000_000...1_300_000_000),
    ]

    static func band(of hz: UInt64) -> String? {
        bands.first { $0.range.contains(hz) }?.name
    }

    /// Why Main cannot tune to `mainTarget` while Sub is on `subHz`, or nil.
    static func subBlocksMainTune(subHz: UInt64, mainTarget: UInt64) -> String? {
        guard let band = band(of: mainTarget), band == self.band(of: subHz) else { return nil }
        return "Sub is on \(band) (\(HardwareTestHelpers.formatFrequency(subHz))), and the IC-9700 "
            + "cannot tune Main to the band Sub is on. Put Sub on another band (e.g. 70 cm) and rerun."
    }

    /// Why Main refuses mode sets in `mainMode`, or nil.
    static func modeBlocksModeSets(_ mainMode: Mode) -> String? {
        guard mainMode == .dstar else { return nil }
        return "Main is in DV (D-STAR), where the IC-9700 refuses mode sets. "
            + "Switch Main to FM or SSB (and DR off) and rerun."
    }

    /// Throws ``NotMet`` when Sub is on the band of `mainTarget`.
    static func requireMainCanTune(_ rig: RigController, to mainTarget: UInt64) async throws {
        let sub = try await rig.frequency(vfo: .sub, cached: false)
        if let reason = subBlocksMainTune(subHz: sub, mainTarget: mainTarget) {
            throw NotMet(description: "Precondition not met: \(reason)")
        }
    }

    /// Throws ``NotMet`` when Main is in DV.
    ///
    /// DR mode is not readable over CI-V on its own, so a mode refusal later
    /// in the test is reported with ``modeRefusalHint`` as well.
    static func requireMainAcceptsModeSets(_ rig: RigController) async throws {
        let mode = try await rig.mode(vfo: .main, cached: false)
        if let reason = modeBlocksModeSets(mode) {
            throw NotMet(description: "Precondition not met: \(reason)")
        }
    }

    /// Appended to a mode refusal: the radio may be in DR mode.
    static let modeRefusalHint = "If DR is on for Main, turn it off (and leave DV) and rerun."
}
