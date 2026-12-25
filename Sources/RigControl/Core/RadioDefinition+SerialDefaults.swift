import Foundation

// Per-radio serial-port settings (stop bits, parity, flow control) and the shared profiles.

extension RadioDefinition {

    /// Per-radio serial-port termios settings that ``defaultBaudRate``
    /// does not cover: stop bits, parity, and flow control.
    ///
    /// The `SerialConfiguration` fed to `IOKitSerialPort` was
    /// historically built with the radio's `defaultBaudRate` and the
    /// `SerialConfiguration.init` defaults for everything else, which
    /// hard-coded 8-N-1 with no flow control. That is correct for Icom
    /// CI-V, Elecraft K3/KX2/KX3/K4, TS-480, and most other modern
    /// radios — but wrong for Yaesu HF radios (which need 8-N-2) and
    /// for desktop Kenwood rigs (which need hardware handshake).
    ///
    /// Values here should mirror Hamlib's per-radio `serial_stop_bits`
    /// and `serial_handshake` fields (`~/Developer/hamlib/rigs/`),
    /// which is the compatibility ground truth for the same radios
    /// under WSJT-X / fldigi / rigctld.
    public struct SerialDefaults: Sendable {
        /// Stop bits (1 or 2). Yaesu HF radios uniformly need 2.
        public let stopBits: Int

        /// Parity. Every currently-supported radio uses `.none`; the
        /// field exists so a future radio needing even/odd parity does
        /// not force a source-breaking init change.
        public let parity: SerialConfiguration.Parity

        /// `true` when the radio's CAT interface uses RTS/CTS. Enabled
        /// for Yaesu HF desktop rigs and desktop Kenwood rigs.
        public let hardwareFlowControl: Bool

        /// `true` when the radio's CAT interface uses XON/XOFF. No
        /// currently-supported radio needs this.
        public let softwareFlowControl: Bool

        /// Creates serial framing defaults (default: 1 stop bit, no parity, no flow control).
        public init(
            stopBits: Int = 1,
            parity: SerialConfiguration.Parity = .none,
            hardwareFlowControl: Bool = false,
            softwareFlowControl: Bool = false
        ) {
            self.stopBits = stopBits
            self.parity = parity
            self.hardwareFlowControl = hardwareFlowControl
            self.softwareFlowControl = softwareFlowControl
        }

        /// 8-N-1, no flow control. Correct for Icom CI-V (all
        /// supported models), Elecraft K3/K3S/K4/KX2/KX3, Kenwood
        /// TS-480 and TS-890S, Yaesu FT-710, and every FlexRadio /
        /// Xiegu / Lab599 model in the catalog.
        public static let standard = SerialDefaults()

        /// 8-N-2 with RTS/CTS hardware flow control. Yaesu HF desktop
        /// profile — FT-DX10, FT-DX101(D/MP), FT-991(A), FT-891,
        /// FT-950, FT-2000, FT-DX1200/3000/5000/9000, FT-450(D).
        ///
        /// Source: Hamlib `rigs/yaesu/ftdx10.c` and friends —
        /// `.serial_stop_bits = 2, .serial_handshake = HARDWARE`.
        public static let yaesuHFDesktop = SerialDefaults(
            stopBits: 2,
            hardwareFlowControl: true
        )

        /// 8-N-2, no flow control. Yaesu portable / mobile profile —
        /// FT-817(ND), FT-818, FT-857(D), FT-897(D), FT-847, FT-920,
        /// FT-100, FT-1000MP. These radios need 2 stop bits like the
        /// rest of the Yaesu family, but their CAT interfaces do not
        /// have RTS/CTS lines.
        ///
        /// Source: Hamlib `rigs/yaesu/ft817.c` and friends —
        /// `.serial_stop_bits = 2, .serial_handshake = NONE`.
        public static let yaesuHFPortable = SerialDefaults(stopBits: 2)

        /// 8-N-1 with RTS/CTS hardware flow control. Desktop Kenwood
        /// profile — TS-590(S/SG), TS-990S, TS-2000, TS-570(D/S),
        /// TH-D72(A).
        ///
        /// Source: Hamlib `rigs/kenwood/ts590.c` and friends —
        /// `.serial_stop_bits = 1, .serial_handshake = HARDWARE`.
        public static let kenwoodDesktop = SerialDefaults(
            hardwareFlowControl: true
        )

        /// 8-N-1 with XON/XOFF software flow control. Used by the
        /// TH-D74 USB serial interface.
        ///
        /// Source: Hamlib `rigs/kenwood/thd74.c` —
        /// `.serial_handshake = RIG_HANDSHAKE_XONXOFF`.
        public static let kenwoodTHD74 = SerialDefaults(
            softwareFlowControl: true
        )

        /// 8-N-2 with RTS/CTS hardware flow control. Legacy Kenwood
        /// desktop HF profile — TS-450S, TS-690S, TS-850S, TS-940S.
        ///
        /// These are 1990s-era HF transceivers whose CAT interfaces
        /// predate the 8-N-1 convention Kenwood adopted for the
        /// TS-570 forward. Second stop bit + hardware handshake is
        /// required for reliable communication.
        ///
        /// Source: Hamlib `rigs/kenwood/ts850.c`, `ts450s.c`,
        /// `ts690.c`, `ts940.c` — `.serial_stop_bits = 2,
        /// .serial_handshake = HARDWARE`.
        public static let kenwoodLegacy = SerialDefaults(
            stopBits: 2,
            hardwareFlowControl: true
        )

        /// 8-N-2, no flow control. TS-950S/SDX profile.
        ///
        /// The TS-950S and TS-950SDX are contemporaries of the
        /// TS-940 (late-1980s / early-1990s flagship HF radios)
        /// but their CAT interfaces uniquely dropped hardware
        /// handshake while keeping the 8-N-2 framing. Software
        /// flow control is also disabled per Hamlib.
        ///
        /// Source: Hamlib `rigs/kenwood/ts950.c` —
        /// `.serial_stop_bits = 2, .serial_handshake = NONE`.
        public static let kenwoodLegacyNoHandshake = SerialDefaults(
            stopBits: 2
        )

        /// 8-N-2, no flow control. Elecraft K2 profile.
        ///
        /// The K2 predates Elecraft's move to 8-N-1 for the K3 and
        /// later. Hamlib specifies 8-N-2 for the K2's CAT interface;
        /// SwiftRigControl shipped 8-N-1 through v1.1.1 and the K2
        /// was hardware-verified against that (likely because the
        /// K2's ATmega UART is tolerant of variable stop-bit
        /// counts). This profile brings the K2 in line with Hamlib
        /// and is what future K2 validators should test against.
        ///
        /// Source: Hamlib `rigs/kenwood/k2.c` —
        /// `.serial_stop_bits = 2, .serial_handshake = NONE`.
        public static let elecraftK2 = SerialDefaults(stopBits: 2)

        /// 8-N-1 with RTS/CTS hardware flow control. Ten-Tec
        /// profile — Jupiter (TT-538), Pegasus (TT-550), Orion
        /// (TT-565), Orion II (TT-566), Eagle, Omni VII.
        ///
        /// Hamlib specifies hardware handshake uniformly across
        /// the Ten-Tec HF line — the CAT ports on these radios do
        /// rely on RTS/CTS for reliable operation at 57600 baud.
        /// (The legacy Argonaut is the exception, running at
        /// 1200 baud without handshake — it uses `.standard`.)
        ///
        /// Source: Hamlib `rigs/tentec/{jupiter,pegasus}.c`,
        /// `rigs/tentec/orion.h`, `rigs/tentec/omnivii.c` —
        /// `.serial_stop_bits = 1, .serial_handshake = HARDWARE`.
        public static let tentecModern = SerialDefaults(
            hardwareFlowControl: true
        )
    }
}
