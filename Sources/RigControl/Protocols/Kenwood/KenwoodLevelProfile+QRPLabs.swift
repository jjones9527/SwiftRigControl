import Foundation

extension KenwoodLevelProfile {
    /// QRP Labs QCX/QDX (Hamlib model 2052, `qrplabs_caps`,
    /// `ts480.c:1482-1681` @c615128f2).
    ///
    /// Hamlib drives this radio as a TS-480: same level, function and
    /// meter routines (`kenwood_ts480_set_level` / `_get_level`,
    /// `ts480_set_func`), so this starts from ``ts480``. The differences
    /// are the QRP Labs special cases in `kenwood.c`:
    ///
    /// - `MD6` / `MD9` are DATA-LSB / DATA-USB (``usesQRPLabsModeTable``).
    /// - `KY` text is sent unpadded (`kenwood.c:6287-6289`).
    /// - An `IF` reply of any length is accepted (`kenwood.c:1330-1331`).
    ///   The QDX answers 36 characters instead of 37 (`ic10.c:558-563`):
    ///   P14 is one digit, not two. Offsets up to 33 (TX/RX at 28, mode
    ///   29, RX VFO 30, split 32) are where a TS-480 has them.
    /// - No `PS` power control: the caps omit `set_powerstat` /
    ///   `get_powerstat` and `kenwood_init` clears `has_ps`
    ///   (`kenwood.c:1425-1433`).
    public static let qrpLabsQCXQDX = ts480.with {
        $0.padsCWText = false
        $0.usesQRPLabsModeTable = true
        $0.acceptsAnyIFReplyLength = true
        $0.hasPowerState = false
    }
}
