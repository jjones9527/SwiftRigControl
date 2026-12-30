import Foundation

/// A memory channel's tone signalling when transmit and receive use different
/// tone types (a "cross" or "split" tone), as stored in
/// ``MemoryChannel/crossToneMode``.
///
/// The tone and code values stay in the channel's existing fields; the mode
/// says which direction each one applies to:
///
/// | Mode | Transmit | Receive (squelch) | Hamlib `channel_t` | CHIRP `CrossMode` |
/// |---|---|---|---|---|
/// | ``dcsTransmitOnly`` | `dcsCode` | none (carrier) | `dcs_code` | `DTCS->` |
/// | ``toneToDCS`` | `toneFrequency` | `dcsCode` | `ctcss_tone`, `dcs_sql` | `Tone->DTCS` |
/// | ``dcsToTone`` | `dcsCode` | `toneSqelchFrequency` | `dcs_code`, `ctcss_sql` | `DTCS->Tone` |
/// | ``toneToTone`` | `toneFrequency` | `toneSqelchFrequency` | `ctcss_tone`, `ctcss_sql` | `Tone->Tone` |
///
/// The four are the cross types the IC-9700 stores (tone types 6-9 in its CI-V
/// `16 5D` table) and the Kenwood TH-D74/D75 cross selectors 0-3, whose Hamlib
/// mapping to the four `channel_t` fields (`thd74_channel_tones`, thd74.c:2234
/// at ba5c3640c) the table follows. When ``MemoryChannel/crossToneMode`` is
/// `nil` the fields keep their usual meaning: `toneFrequency` is a transmit
/// tone (TONE), `toneSqelchFrequency` a tone squelch (TSQL) and `dcsCode` a DCS
/// code used both ways (DTCS).
///
/// Radios that cannot store a cross mode refuse a channel that sets one with
/// `RigError.unsupportedOperation` before any I/O. That includes the IC-9700:
/// it reports its split tone types on a read but rejects them in a memory
/// write, so the library reads them and refuses to write them.
///
/// ```swift
/// // A repeater that takes 110.9 Hz on the input and sends DCS 023 on the output.
/// let channel = try await ic9700.getMemoryChannel(8, band: .vhf144)
/// if channel.crossToneMode == .toneToDCS {
///     print(channel.toneFrequency!, channel.dcsCode!)   // 110.9, 23
/// }
/// ```
public enum CrossToneMode: String, Sendable, Hashable, CaseIterable, Codable {
    /// Transmit DCS (`dcsCode`), receive on carrier squelch.
    case dcsTransmitOnly
    /// Transmit a CTCSS tone (`toneFrequency`), receive with DCS squelch (`dcsCode`).
    case toneToDCS
    /// Transmit DCS (`dcsCode`), receive with tone squelch (`toneSqelchFrequency`).
    case dcsToTone
    /// Transmit one CTCSS tone (`toneFrequency`), receive with tone squelch on
    /// another (`toneSqelchFrequency`).
    case toneToTone

    /// Whether the transmit side is a tone (else a DCS code).
    var transmitsTone: Bool { self == .toneToDCS || self == .toneToTone }

    /// Whether the receive side is a tone squelch.
    var receivesTone: Bool { self == .dcsToTone || self == .toneToTone }

    /// Whether either side uses `dcsCode`.
    var usesDCS: Bool { self != .toneToTone }
}

extension MemoryChannel {

    /// Refuses a channel whose ``crossToneMode`` lacks one of the values it
    /// names or sets one it does not use.
    ///
    /// - Throws: `RigError.invalidParameter`.
    func validateCrossTone() throws {
        guard let cross = crossToneMode else { return }
        guard (toneFrequency != nil) == cross.transmitsTone,
              (toneSqelchFrequency != nil) == cross.receivesTone,
              (dcsCode != nil) == cross.usesDCS else {
            var fields: [String] = []
            if cross.transmitsTone { fields.append("toneFrequency") }
            if cross.receivesTone { fields.append("toneSqelchFrequency") }
            if cross.usesDCS { fields.append("dcsCode") }
            throw RigError.invalidParameter(
                "Cross tone mode \(cross.rawValue) uses exactly \(fields.joined(separator: " and "))")
        }
    }
}
