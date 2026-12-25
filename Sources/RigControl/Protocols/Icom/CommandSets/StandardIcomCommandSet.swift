import Foundation

/// Standard CI-V command set for most Icom radios.
///
/// This command set implements the "standard" CI-V protocol used by the majority of Icom radios.
/// It uses the `IcomRadioCommandSet` protocol with sensible defaults that work for ~90% of radios.
///
/// ## Standard CI-V Characteristics
/// - **Mode Filter**: REQUIRED - Mode commands include filter byte
/// - **Command Echo**: NO - Most radios don't echo commands
/// - **VFO Model**: Configurable (targetable, currentOnly, or mainSub)
/// - **Power Display**: Percentage (0-100%) for all Icom radios
///
/// ## Radios Using This Command Set
/// This command set is suitable for:
/// - **HF transceivers**: IC-7300, IC-7610, IC-7600, IC-7700, IC-7800, IC-7200, IC-7410
/// - **HF/VHF transceivers**: IC-9100, IC-746PRO, IC-7000
/// - **VHF/UHF mobiles**: ID-5100, ID-4100
/// - **Receivers**: IC-R8600, IC-R75, IC-R9500
///
/// ## Exceptions (Don't Use This)
/// - **IC-7100/IC-705**: Use `IC7100CommandSet` (no filter byte, echoes commands)
/// - **IC-9700**: Use `IC9700CommandSet` (uses Main/Sub VFO model)
///
/// ## Customization
/// You can customize behavior by passing parameters to the initializer:
/// ```swift
/// // IC-7200 (operates on current VFO, requires filter)
/// let ic7200 = StandardIcomCommandSet(
///     civAddress: 0x76,
///     vfoModel: .currentOnly,
///     echoesCommands: false
/// )
///
/// // IC-7610 (can target VFO, dual receiver capable)
/// let ic7610 = StandardIcomCommandSet(
///     civAddress: 0x98,
///     vfoModel: .mainSub,  // Has dual receiver
///     echoesCommands: false
/// )
/// ```
///
/// ## Implementation
/// Uses `IcomRadioCommandSet` protocol with all methods inherited from default implementations.
/// Only properties need to be set - zero code duplication!
public struct StandardIcomCommandSet: IcomRadioCommandSet {
    public let civAddress: UInt8
    public let vfoModel: VFOOperationModel
    public let requiresModeFilter: Bool
    public let echoesCommands: Bool
    public let powerUnits: PowerUnits
    /// Whether the radio supports DATA modes (`false` on IC-7000, per Hamlib `.data_mode_supported = 0`).
    public let supportsDataMode: Bool
    /// Whether the radio accepts `0x26` (`true` on IC-7300 / IC-7300MK2).
    /// See ``IcomRadioCommandSet/acceptsSelectedVFOModeCommand``.
    public let acceptsSelectedVFOModeCommand: Bool
    /// The controller address frames are sent from (`0x80` on the IC-92D,
    /// otherwise `0xE0`). See ``CIVCommandSet/controllerAddress``.
    public let controllerAddress: UInt8

    /// Initialize a standard Icom command set.
    /// - Parameters:
    ///   - civAddress: Radio's CI-V address
    ///   - vfoModel: VFO operation model (default: .targetable)
    ///   - requiresModeFilter: Whether mode commands need filter byte (default: true)
    ///   - echoesCommands: Whether radio echoes commands (default: false)
    ///   - supportsDataMode: Whether the radio implements DATA sub-modes
    ///     via the `0x1A 0x06` follow-up (default: true; set `false` for
    ///     the IC-7000 and any other Hamlib
    ///     `data_mode_supported = 0` radio).
    ///   - acceptsSelectedVFOModeCommand: Whether the radio accepts
    ///     `0x26` (default: false; Hamlib enables it only for
    ///     `x25x26_always` / `x25x26_possibly` radios). Has an effect only
    ///     with `vfoModel: .targetable`.
    ///   - controllerAddress: The source address of every frame (default:
    ///     `0xE0`; Hamlib uses `0x80` only for the full-duplex IC-92D).
    public init(
        civAddress: UInt8,
        vfoModel: VFOOperationModel = .targetable,
        requiresModeFilter: Bool = true,
        echoesCommands: Bool = false,
        supportsDataMode: Bool = true,
        acceptsSelectedVFOModeCommand: Bool = false,
        controllerAddress: UInt8 = CIVFrame.controllerAddress
    ) {
        self.controllerAddress = controllerAddress
        self.civAddress = civAddress
        self.vfoModel = vfoModel
        self.requiresModeFilter = requiresModeFilter
        self.echoesCommands = echoesCommands
        self.powerUnits = .percentage  // All Icom radios use percentage
        self.supportsDataMode = supportsDataMode
        self.acceptsSelectedVFOModeCommand = acceptsSelectedVFOModeCommand
    }

    // All command methods inherited from IcomRadioCommandSet protocol extension!
    // No need to implement:
    // - selectVFOCommand() - automatic based on vfoModel
    // - setModeCommand() - automatic based on requiresModeFilter
    // - setPowerCommand() - standard percentage format
    // - setPTTCommand() - standard PTT
    // - setFrequencyCommand() - standard BCD encoding
    // - All parse methods - standard CI-V response parsing
}

// MARK: - Convenience Initializers for Specific Radios

// Echo skipping (`echoesCommands`) is on for every variant except the
// IC-92D. Hamlib reads back and discards its own frame on every Icom unless
// the open-time probe found no echo (`frame.c:303`, `icom_get_usb_echo_off`
// at `icom.c:728-765`, called from `icom_rig_open` at `icom.c:1095`;
// Hamlib `ba5c3640c`), and even then drops a frame identical to the one it
// sent while waiting for the reply (`frame.c:504-508`). Whether a radio
// echoes depends on the link, not the model: the CI-V jack is one wire, so
// it reads back every command; USB follows the radio's "CI-V USB Echo
// Back" menu; LAN does not echo. The flag only skips frames that are
// echoes (from the controller address, `CIVFrame.isEcho`), so `true` also
// reads a radio that does not echo correctly. `false` on an echoing link
// fails every command (the echo is read as the reply). The IC-92D is the
// one radio Hamlib marks `serial_full_duplex` (`ic92d.c:93`), so it never
// reads an echo there.
//
// DATA sub-modes (`supportsDataMode`) follow Hamlib's per-radio
// `data_mode_supported` flag. As of v1.2.19 the variants Hamlib leaves it
// unset for pass `supportsDataMode: false`: before that they inherited
// `true`, so `setMode` followed every mode set with a `0x1A 0x06` the
// radio doesn't implement (and v1.2.19's `getMode` would read it).
extension StandardIcomCommandSet {
    /// IC-7300 HF/50MHz entry-level transceiver
    /// - VFO Model: Targetable (can target VFO A/B directly)
    /// - Mode commands use `0x26` (Hamlib `x25x26_always = 1`,
    ///   `ic7300.c:543`)
    /// - 115200 baud, 100W, requires mode filter
    public static var ic7300: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x94, vfoModel: .targetable, echoesCommands: true,
                               acceptsSelectedVFOModeCommand: true)
    }

    /// IC-7300MK2 HF/50MHz/70MHz transceiver (2025)
    ///
    /// Same CAT command set as the IC-7300 (Hamlib `ic7300mk2_caps`
    /// differs from `ic7300_caps` only in model and `priv` caps;
    /// `IC7300MK2_priv_caps` differs only in address, `extcmds` and
    /// clock commands, `ic7300.c:448-662`). Its own variant so the two
    /// can diverge without touching each other:
    /// - default CI-V address **0xB6**, not 0x94 (`icom.c:585`)
    /// - `1A 05` menu numbers are renumbered — see
    ///   ``IcomRadioModel`` `menuSettingParameter(_:)` and
    ///   jjones9527/SwiftRigControl#19.
    public static var ic7300MK2: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0xB6, vfoModel: .targetable, echoesCommands: true,
                               acceptsSelectedVFOModeCommand: true)
    }

    /// IC-7610 HF/50MHz SDR transceiver with dual receivers
    /// - VFO Model: Main/Sub (dual receiver architecture)
    /// - 115200 baud, 100W, requires mode filter
    public static var ic7610: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x98, vfoModel: .mainSub, echoesCommands: true)
    }

    /// IC-7600 HF/50MHz high-end transceiver with dual receiver
    /// - VFO Model: Main/Sub (dual receiver, NOT VFO A/B)
    /// - Note: Uses Main/Sub bands, operates on currently selected band
    /// - 19200 baud, 100W, requires mode filter
    /// - Echoes commands over USB when the radio's echo-back setting is on
    ///   (Hamlib issue #583)
    public static var ic7600: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x7A, vfoModel: .mainSub, echoesCommands: true)
    }

    /// IC-9100 HF/VHF/UHF all-mode transceiver with dual receivers
    /// - VFO Model: `.currentOnly` — VFO A / B on the selected band, as
    ///   Hamlib drives it
    /// - 115200 baud, 100W, requires mode filter
    public static var ic9100: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x7C, vfoModel: .currentOnly, echoesCommands: true)
    }

    // `.currentOnly`: Hamlib maps Main to VFO A (`07 00`) and Sub to VFO B
    // (`07 01`) on the IC-9100 and IC-910H; the bands are reached with
    // `selectBand` / `selectBandVFO`. See `IcomCIVProtocol+DualVFO.swift`.


    /// IC-7200 HF/50MHz mid-range transceiver
    /// - VFO Model: Current Only (operates on current VFO)
    /// - 19200 baud, 100W, requires mode filter
    public static var ic7200: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x76, vfoModel: .currentOnly, echoesCommands: true)
    }

    /// IC-718 HF budget transceiver
    /// - VFO Model: Current Only (operates on current VFO)
    /// - 19200 baud, 100W, requires mode filter
    public static var ic718: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x5E, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-703 Portable HF/6m QRP transceiver
    /// - VFO Model: Current Only (operates on current VFO)
    /// - 19200 baud, 10W, requires mode filter
    public static var ic703: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x68, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-7410 HF/50MHz transceiver
    /// - VFO Model: Current Only (operates on current VFO)
    /// - 19200 baud, 100W, requires mode filter
    public static var ic7410: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x80, vfoModel: .currentOnly, echoesCommands: true)
    }

    /// IC-7700 HF/50MHz high-power flagship transceiver
    /// - VFO Model: Targetable (can target VFO A/B directly)
    /// - 19200 baud, 200W, requires mode filter
    /// - No `0x26`: Hamlib turns `0x25` / `0x26` off when the IC-7700
    ///   opens (`ic7700.c:153-158`). DATA modes use `0x06` + `0x1A 0x06`.
    ///   Pre-v1.2.19 we sent `0x26` for DATA-USB/LSB here.
    ///   Divergence: Hamlib keeps `RIG_TARGETABLE_MODE` on the IC-7700,
    ///   so after the `0x26` refusal it sends only `0x1A 0x06` and
    ///   never sets the base mode (`icom.c:2517-2524`, `2586-2609`). We
    ///   send `0x06` first, as Hamlib does for every other non-`0x26`
    ///   radio, so LSB → DATA-USB changes the sideband too.
    public static var ic7700: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x74, vfoModel: .targetable, echoesCommands: true)
    }

    /// IC-7800 HF/50MHz high-power flagship transceiver
    /// - VFO Model: Main/Sub (dual receiver architecture)
    /// - 19200 baud, 200W, requires mode filter
    public static var ic7800: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x6A, vfoModel: .mainSub, echoesCommands: true)
    }

    /// IC-7850/IC-7851 HF/50MHz flagship with spectrum scope
    /// - VFO Model: Main/Sub (dual receiver architecture with targetable spectrum)
    /// - 19200 baud, 200W, requires mode filter
    public static var ic7851: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x8E, vfoModel: .mainSub, echoesCommands: true)
    }

    /// IC-7000 HF/VHF/UHF mobile transceiver
    ///
    /// **Wire quirks (all cross-referenced against Hamlib
    /// `rigs/icom/ic7000.c`):**
    /// - VFO Model: `.currentOnly` per `.targetable_vfo = 0` at
    ///   `ic7000.c:264`. The IC-7000 does not accept the newer
    ///   `0x25` / `0x26` per-VFO opcodes; callers must select VFO
    ///   A/B via `0x07 [0x00|0x01]` and then operate on the
    ///   currently-selected VFO.
    /// - **`requiresModeFilter = false`** — Hamlib
    ///   `icom.c:2199` explicitly lists the IC-7000 as a radio
    ///   whose set-mode command must NOT carry a passband /
    ///   filter byte. Emitting `0x06 [mode, 0x01]` would be
    ///   rejected; the correct wire is `0x06 [mode]`.
    /// - **`supportsDataMode = false`** — Hamlib does not set
    ///   `.data_mode_supported` on IC-7000, so it takes the
    ///   `icom_set_mode_without_data` path at `icom.c:2434-2452`
    ///   and skips the `0x1A 0x06 [data_flag, filter]` follow-up
    ///   entirely.
    /// - 19200 baud, 100W HF/50W VHF/35W UHF.
    ///
    /// **v1.2.6 fix:** prior releases shipped this variant as
    /// `.targetable` with the default `requiresModeFilter: true`,
    /// which broke every `setMode` call on the IC-7000 —
    /// `setMode(.usb, ...)` emitted `0x06 [0x01, 0x01]` (bad
    /// filter byte) and `setMode(.dataUSB, ...)` emitted the
    /// `0x26` targetable-mode opcode (not supported by IC-7000).
    /// See `Documentation/VFO_MODEL_AUDIT.md` for the full
    /// audit context.
    public static var ic7000: StandardIcomCommandSet {
        StandardIcomCommandSet(
            civAddress: 0x70,
            vfoModel: .currentOnly,
            requiresModeFilter: false,
            echoesCommands: true,
            supportsDataMode: false
        )
    }

    /// IC-910H VHF/UHF satellite transceiver
    /// - VFO Model: `.currentOnly` — VFO A / B on the selected band, as
    ///   Hamlib drives it (see the IC-9100)
    /// - 19200 baud, 100W 2m/75W 70cm
    public static var ic910H: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x60, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }
}
