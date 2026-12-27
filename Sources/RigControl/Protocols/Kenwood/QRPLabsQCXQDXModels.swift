import Foundation

// QRP Labs QCX/QDX, Hamlib model 2052 (`RIG_MODEL_QRPLABS`, riglist.h:245),
// `qrplabs_caps` in `rigs/kenwood/ts480.c:1482-1681` @c615128f2.
//
// Protocol path: plain `KenwoodProtocol`, not `QRPLabsQMXProtocol`.
// The QMX actor exists for the QMX's model-specific `PC` / `SW` meter
// decoding and its own mode code in `qmx.c`. The QCX/QDX caps use none of
// that: apart from `qrplabs_open` and the `TM` clock helpers (`qmx.c:48-104`)
// every entry point is a shared `kenwood_*` or `ts480_*` routine, so the
// TS-480 configuration of `KenwoodProtocol` already sends what Hamlib sends.
// The QRP Labs special cases are carried by the mode style, the level
// profile and the split / DCD profiles below.
//
// Hamlib facts and quirks (all @c615128f2):
// - Serial 4800-115200 baud, 8-N-1, no handshake (`ts480.c:1494-1499`).
//   rigctl opens at `serial_rate_max` (`rig.c:794`), hence 115200 here.
// - PTT over CAT (`RIG_PTT_RIG`, `ts480.c:1491`): `TX;` / `RX;`
//   (`kenwood_set_ptt`, `kenwood.c:5780-5835`); PTT read from `IF` offset 28
//   (`kenwood_get_ptt`, `kenwood.c:5756-5778`).
// - Timeout 500 ms, 3 retries, no write delays (`ts480.c:1500-1503`).
//   Divergence: `KenwoodProtocol` waits 1 s and does not retry, as it does
//   for every Kenwood-protocol radio.
// - `IF` replies of any length are accepted for this model only
//   (`kenwood.c:1330-1331`): the QDX sends 36 characters, not 37
//   (`ic10.c:558-563`). See `KenwoodLevelProfile.qrpLabsQCXQDX`.
// - `qrplabs_open` (`qmx.c:49-72`) marks the radio as an emulation, so
//   `MD6` / `MD9` read as DATA-LSB / DATA-USB (`kenwood.c:3108-3118`,
//   `3523-3533`). See `KenwoodLevelProfile.usesQRPLabsModeTable`
//   (a profile flag, so v1.6.0 adds no public enum case). It also
//   reads `VN;` (firmware version) for a debug log only; not sent here.
// - Busy status is `BY` plus one digit: the model is not in the 4-character
//   list in `kenwood_get_dcd` (`kenwood.c:5878-5886`), hence `.single`.
// - Split uses `kenwood_set_split_vfo` (FR then FT) and
//   `kenwood_get_split_vfo_if` (IF offsets 28 / 30 / 32), which is the
//   `.frFT` split profile. Its `IF` read takes any reply longer than 32.
// - `KY` CW text is unpadded (`kenwood.c:6287-6289`).
// - No `PS` power control (`kenwood.c:1425-1433`; no `set_powerstat`).
// - Divergences not mirrored: the `TM` clock (`qrplabs_get_clock` /
//   `qrplabs_set_clock`, `qmx.c:74-104`) is not implemented, so clock calls
//   throw `unsupportedOperation`; Hamlib's read-before-write in
//   `kenwood_set_freq` (`kenwood.c:2546-2555`) and its cached VFO-B mode for
//   emulations (`kenwood.c:3440-3444`) are not reproduced, as for the other
//   Kenwood-protocol radios.

extension RadioDefinition.QRPLabs {
    /// QRP Labs QCX / QDX family over USB or serial CAT (definition-only).
    ///
    /// Mirrors Hamlib model 2052 ("QCX/QDX", `ts480.c`), a TS-480 command
    /// subset. Not verified on hardware.
    ///
    /// ```swift
    /// let rig = try RigController(
    ///     radio: .QRPLabs.qcxQDX,
    ///     connection: .serial(path: "/dev/cu.usbmodem14101")
    /// )
    /// try await rig.connect()
    /// try await rig.setFrequency(14_074_000, vfo: .a)
    /// try await rig.setMode(.usb, vfo: .a)
    /// ```
    public static let qcxQDX = RadioDefinition(
        manufacturer: .qrpLabs,
        model: "QCX/QDX",
        defaultBaudRate: 115_200,
        capabilities: RadioCapabilitiesDatabase.QRPLabs.qcxQDX,
        serialDefaults: .standard,
        protocolFactory: { transport in
            KenwoodProtocol(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.QRPLabs.qcxQDX,
                modeStyle: .standard,
                levelProfile: .qrpLabsQCXQDX,
                dcdProfile: .single,
                splitProfile: .frFT,
                autoInformation: .unlisted
            )
        },
        // The QDX works digital modes as USB audio. Hamlib's PKTUSB is
        // `MD9` on this model, so applications should prefer plain USB.
        preferredDataMode: .usb
    )
}
