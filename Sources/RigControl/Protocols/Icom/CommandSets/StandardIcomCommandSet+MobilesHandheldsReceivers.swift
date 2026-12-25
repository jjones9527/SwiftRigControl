import Foundation

// Presets for the VHF/UHF mobiles, D-STAR handhelds, receivers and the
// IC-F8101 / ID-1, moved out of StandardIcomCommandSet.swift to keep it
// under the 500-line cap. No behaviour change.

extension StandardIcomCommandSet {

    /// IC-2730 VHF/UHF dual-band mobile transceiver
    /// - VFO Model: Main/Sub (dual receiver, no VFO operations)
    /// - 19200 baud, 25W/50W depending on region
    /// - Note: No memory support via CI-V (clone mode only)
    public static var ic2730: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x90, vfoModel: .mainSub, echoesCommands: true, supportsDataMode: false)
    }

    /// ID-5100 VHF/UHF mobile transceiver with D-STAR
    /// - VFO Model: Main/Sub (complex dual-watch architecture)
    /// - 19200 baud, 25W/50W depending on region
    /// - Note: Use SP2 port for rig control, not Data port
    public static var id5100: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x8C, vfoModel: .mainSub, echoesCommands: true, supportsDataMode: false)
    }

    /// ID-4100 VHF/UHF mobile transceiver with D-STAR
    /// - VFO Model: Main/Sub (dual receiver)
    /// - 19200 baud, 25W/50W depending on region
    /// - Note: Use SP2 port for rig control, not Data port
    public static var id4100: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x9A, vfoModel: .mainSub, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-R8600 wideband communications receiver
    ///
    /// **Wire quirks (per Hamlib `rigs/icom/icr8600.c`):**
    /// - VFO Model: `.currentOnly` per `.targetable_vfo = 0`.
    ///   The IC-R8600 does not implement the `0x25` / `0x26`
    ///   per-VFO opcodes and has a single VFO + memory
    ///   architecture (`RIG_VFO_VFO | RIG_VFO_MEM` in Hamlib).
    /// - Receiver only — no PTT, no TX power control
    ///   (`RIG_PTT_NONE`, `RIG_TYPE_RECEIVER`).
    /// - 115200 baud (high speed).
    ///
    /// **v1.2.7 change:** shipped as `.targetable` in v1.2.6 and
    /// earlier. The mistake was cosmetic — none of the wire
    /// paths that actually get exercised diverge between
    /// `.targetable` and `.currentOnly` on this receiver
    /// (identical `0x07 [0x00|0x01]` VFO select bytes; no
    /// DATA-mode paths reachable because IC-R8600 doesn't
    /// support `PKTUSB` / `PKTLSB`). Corrected to
    /// `.currentOnly` for Hamlib parity. See
    /// `Documentation/VFO_MODEL_AUDIT.md`.
    public static var icR8600: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x96, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-R75 HF communications receiver
    ///
    /// **Wire quirks (per Hamlib `rigs/icom/icr75.c`):**
    /// - VFO Model: `.currentOnly` per `.targetable_vfo = 0`.
    ///   Single VFO + memory architecture.
    /// - Receiver only — no PTT, no TX power control.
    /// - 19200 baud.
    ///
    /// **v1.2.7 change:** was `.targetable`; corrected to
    /// `.currentOnly` for Hamlib parity (see IC-R8600 note for
    /// the wire-impact analysis).
    public static var icR75: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x5A, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-R9500 professional wideband communications receiver
    ///
    /// **Wire quirks (per Hamlib `rigs/icom/icr9500.c`):**
    /// - VFO Model: `.currentOnly` per `.targetable_vfo = 0`.
    ///   VFO A + memory architecture (`RIG_VFO_A | RIG_VFO_MEM`).
    /// - Receiver only — no PTT, no TX power control.
    /// - 1200 baud (very slow — older serial hardware).
    ///
    /// **v1.2.7 change:** was `.targetable`; corrected to
    /// `.currentOnly` for Hamlib parity.
    public static var icR9500: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x72, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    // MARK: - D-STAR Handhelds (v1.1 parity additions)

    /// IC-R30 wideband digital handheld receiver (2018)
    /// - VFO Model: Main/Sub (per Hamlib `icr30.c`)
    /// - 9600 baud default, receiver only (no PTT/power control)
    public static var icR30: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x9C, vfoModel: .mainSub, echoesCommands: true, supportsDataMode: false)
    }

    /// ID-31A/E single-band UHF D-STAR handheld (2012)
    /// - VFO Model: Current Only (no targetable VFO)
    /// - 9600 baud, 5W UHF, FM + D-STAR
    /// - Note: Use the SP (speaker) port for CAT; the Data port
    ///   is firmware-upgrade only (per Hamlib `id31.c`).
    public static var id31: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0xA0, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// ID-51A/E / ID-51A Plus2 dual-band V/U D-STAR handheld (2012/2016)
    /// - VFO Model: Main/Sub (logical dual-watch)
    /// - 9600 baud, 5W / 25W (EU) or 50W (USA) high power, FM + D-STAR
    /// - Note: Use the SP port for CAT (Data port is firmware-only).
    public static var id51: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x86, vfoModel: .mainSub, echoesCommands: true, supportsDataMode: false)
    }

    /// Original ID-52A/E dual-band V/U D-STAR handheld (2020).
    /// - VFO Model: Main/Sub (logical dual-watch)
    /// - 9600 baud, 5W max, FM + D-STAR. Successor to ID-51.
    /// - Icom ID-52A/E CI-V Reference Guide, page 4: default address 0xA6.
    public static var id52: StandardIcomCommandSet {
        StandardIcomCommandSet(
            civAddress: 0xA6,
            vfoModel: .mainSub,
            requiresModeFilter: true,
            echoesCommands: true,
            supportsDataMode: false
        )
    }

    /// ID-52A/E PLUS, matching Hamlib `id52plus.c`.
    public static var id52Plus: StandardIcomCommandSet {
        StandardIcomCommandSet(
            civAddress: 0xB4,
            vfoModel: .mainSub,
            requiresModeFilter: true,
            echoesCommands: true,
            supportsDataMode: false
        )
    }

    /// IC-92AD / IC-E92D dual-band D-STAR handheld (2008)
    ///
    /// **Wire quirks (per Hamlib `rigs/icom/ic92d.c`):**
    /// - VFO Model: `.currentOnly` per `.targetable_vfo = 0`.
    ///   Has VFO A (broadband RX), VFO B (2m/70cm), and memory
    ///   — `RIG_VFO_A | RIG_VFO_B | RIG_VFO_MEM` — but Hamlib
    ///   treats VFO switching as select-then-set, not
    ///   per-command targeting.
    /// - No PTT (`RIG_PTT_NONE`, `RIG_TYPE_HANDHELD`).
    /// - 38400 baud, 5 W. Predecessor to the ID-51 family.
    /// - Uses 0x01 default address (unusual — shared with ID-1;
    ///   set a custom address if both are on one CI-V bus) and
    ///   full-duplex serial.
    /// - Controller address `0x80`, not `0xE0`: Hamlib's
    ///   `icom_controller_id` returns `0x80` for `serial_full_duplex`
    ///   radios (`frame.c:178-182` at `ba5c3640c`), and the IC-92D is the
    ///   only one (`ic92d.c:93`). Through v1.6.0 this sent `0xE0`.
    ///
    /// **v1.2.7 change:** was `.targetable`; corrected to
    /// `.currentOnly` for Hamlib parity.
    public static var ic92d: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x01, vfoModel: .currentOnly, supportsDataMode: false,
                               controllerAddress: 0x80)
    }

    // MARK: - v1.2.0 Group D — receivers + specialty

    /// IC-R6 compact handheld wideband receiver (2009)
    /// - VFO Model: Current Only (single-VFO handheld)
    /// - 19200 baud, receiver only
    /// - Per Hamlib `icr6.c`, default CI-V address 0x7E.
    public static var icR6: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x7E, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-R20 dual-VFO handheld wideband receiver (2004)
    ///
    /// **Wire quirks (per Hamlib `rigs/icom/icr20.c`):**
    /// - VFO Model: `.currentOnly` per `.targetable_vfo = 0`.
    ///   Marketed as "dual-VFO with simultaneous audio," but the
    ///   Hamlib backend enumerates only `RIG_VFO_A`; the second
    ///   audio channel is not addressable as a separate VFO
    ///   over CI-V.
    /// - Receiver only — no PTT, no TX power control
    ///   (`RIG_PTT_NONE`, `RIG_TYPE_RECEIVER | RIG_FLAG_HANDHELD`).
    /// - 19200 baud. Default CI-V address 0x6C.
    ///
    /// **v1.2.7 change:** was `.targetable`; corrected to
    /// `.currentOnly` for Hamlib parity.
    public static var icR20: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x6C, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-R7100 VHF/UHF communications receiver (1993)
    /// - VFO Model: Current Only
    /// - **1200 baud** (very slow — older serial hardware), receiver only
    /// - Per Hamlib `icr7000.c`, default CI-V address 0x34.
    public static var icR7100: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x34, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-F8101 HF SSB transceiver (2010)
    /// - VFO Model: Targetable
    /// - **38400 baud** (higher than most Icoms of the era)
    /// - Per Hamlib `icf8101.c`, default CI-V address 0x8A. 100 W TX.
    ///
    ///
    /// Not used by the catalog since v1.2.19: the IC-F8101 takes
    /// frequency, mode and PTT through `1A 35` / `1A 36` / `1A 34` /
    /// `1A 37`, which ``ICF8101CommandSet`` implements. Kept for source
    /// compatibility; prefer ``ICF8101CommandSet``.
    public static var icF8101: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x8A, vfoModel: .targetable, echoesCommands: true,
                               supportsDataMode: false)
    }

    /// ID-1 first-generation 1.2 GHz D-STAR mobile (2004)
    ///
    /// **Wire quirks (per Hamlib `rigs/icom/id1.c`):**
    /// - VFO Model: `.currentOnly` per `.targetable_vfo = 0`.
    ///   `RIG_VFO_A | RIG_VFO_MEM` — single VFO + memory
    ///   architecture.
    /// - Has PTT (`RIG_PTT_RIG`, `RIG_TYPE_MOBILE`), 10 W TX.
    ///   Modes: FM, DIGDATA (D-STAR data), DIGVOICE (D-STAR
    ///   voice) — no SSB-DATA path, so the `PKTUSB` / `PKTLSB`
    ///   dispatch is not exercised.
    /// - 19200 baud. Default CI-V address 0x01 (shared with
    ///   IC-92AD; set a custom address if both on one bus).
    ///
    /// **v1.2.7 change:** was `.targetable`; corrected to
    /// `.currentOnly` for Hamlib parity.
    public static var id1: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x01, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }

    /// IC-RX7 compact handheld wideband receiver (2007)
    /// - VFO Model: Current Only
    /// - 19200 baud, receiver only
    /// - Per Hamlib `icrx7.c`, default CI-V address 0x78.
    public static var icRX7: StandardIcomCommandSet {
        StandardIcomCommandSet(civAddress: 0x78, vfoModel: .currentOnly, echoesCommands: true, supportsDataMode: false)
    }
}
