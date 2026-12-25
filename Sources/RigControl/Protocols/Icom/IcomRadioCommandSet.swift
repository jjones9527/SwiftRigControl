import Foundation

/// Enhanced protocol for Icom radio command sets with smart default implementations.
///
/// This protocol extends `CIVCommandSet` to provide intelligent default implementations
/// based on radio behavioral characteristics. Instead of using ambiguous boolean flags,
/// it uses explicit enums and types to describe radio behavior.
///
/// ## Design Philosophy
/// - **Explicit over implicit**: Use `VFOOperationModel` instead of `requiresVFOSelection`
/// - **Behavior-based**: Group radios by how they behave, not by model number
/// - **Minimal override**: Radios only override what's different from standard
/// - **Type-safe**: Compiler enforces correct VFO codes and command formats
///
/// ## Adding a New Radio
/// ```swift
/// struct IC7700CommandSet: IcomRadioCommandSet {
///     let civAddress: UInt8 = 0x74
///     let vfoModel: VFOOperationModel = .targetable
///     let requiresModeFilter = true
///     let echoesCommands = false
///     let powerUnits: PowerUnits = .percentage
///     // All command methods inherited from protocol extension!
/// }
/// ```
///
/// ## VFO Operation Models
/// - **targetable**: Can target VFO A/B directly (IC-7300, IC-7610, IC-7700, IC-7800)
/// - **currentOnly**: Operates on current VFO (IC-7100, IC-705, IC-7200, IC-7410;
///   also the IC-9100 / IC-910H, whose VFO A / B are on the selected band)
/// - **mainSub**: Uses Main/Sub receivers (IC-7600, IC-7610 dual RX)
/// - **mainSubDualVFO**: Main/Sub plus A/B per receiver (IC-9700)
/// - **none**: No VFO support (receivers)
public protocol IcomRadioCommandSet: CIVCommandSet {
    /// VFO operation model for this radio
    var vfoModel: VFOOperationModel { get }

    /// Whether mode commands require filter byte (0x00 = default filter)
    ///
    /// - **true**: Modern radios with DSP filters (IC-7300, IC-7610, IC-9700, IC-9100, IC-7600, IC-7200, IC-7410)
    /// - **false**: IC-7100 family (IC-7100, IC-705) and IC-7000 — these radios NAK if filter byte is sent
    var requiresModeFilter: Bool { get }

    /// Whether the radio has DSP DATA sub-modes and accepts the
    /// `0x1A 0x06 [data_flag, filter]` follow-up frame that flips
    /// the DATA bit after a base mode is set.
    ///
    /// Corresponds to Hamlib's `.data_mode_supported` per-radio
    /// flag (`rigs/icom/*.c` in each `icom_priv_caps` block).
    /// Defaults to `true` because that matches the vast majority
    /// of shipped radios — override to `false` for a specific
    /// model whose firmware does not implement the DATA sub-mode
    /// dispatch (Hamlib skips the follow-up entirely for those
    /// via the `!priv_caps->data_mode_supported` branch at
    /// `icom.c:2434`).
    ///
    /// As of v1.2.19 every shipped command set follows Hamlib's
    /// `data_mode_supported`: the IC-7000, IC-F8101, IC-706, IC-746,
    /// IC-756 / 756PRO, IC-718 family, IC-910H, IC-970, IC-7400,
    /// IC-2730, ID-series and IC-R receivers set `false`.
    var supportsDataMode: Bool { get }

    /// Whether `IcomCIVProtocol.sendFrame` should flush the
    /// transport's input buffer before writing every command
    /// frame.
    ///
    /// Set `true` for radios that share a single physical CI-V
    /// port between async transceive notifications and CAT
    /// command replies, such that stale async bytes may sit in
    /// the OS serial buffer between transactions.  When those
    /// stale bytes are consumed by the next `receiveFrame`, they
    /// mis-align the reply stream and set-then-ACK operations
    /// (setPTT / setMode / setFreq) throw `.commandFailed` even
    /// though the CAT write succeeded.
    ///
    /// The **IC-7100** is the canonical case, called out by name
    /// in Hamlib `rigs/icom/frame.c:158-165`:
    ///
    ///     // The IC7100 cannot separate the CI-V port from the USB CI-V
    ///     // We see async packets coming in so we'll try and do the flush
    ///     if (rig->caps->rig_model == RIG_MODEL_IC7100)
    ///     { rig_flush(rp); }
    ///
    /// Hamlib's comment notes the tradeoff: flushing before each
    /// transaction means the IC-7100 effectively cannot support
    /// operator-driven async notifications through this
    /// controller (they get flushed away). SwiftRigControl does
    /// not expose async transceive notifications through its
    /// public API today, so the tradeoff is invisible to library
    /// consumers.
    ///
    /// Defaults to `false`; every non-IC-7100 command set
    /// inherits the default and skips the flush (Hamlib does the
    /// same — the flush is IC-7100-only).
    var requiresPreTransactionFlush: Bool { get }

    /// Whether the radio accepts `C_SEND_SEL_MODE` (`0x26`), the
    /// command that sets mode, DATA flag and filter in one frame.
    ///
    /// Hamlib enables `0x26` only for the radios whose `priv_caps` set
    /// `x25x26_always` or `x25x26_possibly` (`icom.c:10142`), and
    /// switches it off at open for some of those (the IC-7700,
    /// `ic7700.c:153-158`). A VFO model of `.targetable` is not enough:
    /// the IC-706, IC-746 and IC-F8101 are targetable but have no
    /// `0x26`. Defaults to `false`; as of v1.2.19 only the IC-7300 and
    /// IC-7300MK2 set it.
    var acceptsSelectedVFOModeCommand: Bool { get }
}

extension IcomRadioCommandSet {
    /// Default: the radio has no `0x26` command.
    public var acceptsSelectedVFOModeCommand: Bool { false }

    /// Default: assume the radio supports DATA sub-modes via the
    /// `0x1A 0x06` follow-up. Overriding this to `false` on a
    /// specific radio makes `requiresDataModeSubCommand` return
    /// `false`, so `IcomCIVProtocol.setMode` skips the follow-up.
    public var supportsDataMode: Bool { true }

    /// Default: no pre-transaction flush. Only the IC-7100 needs
    /// this in practice (see the property docstring for the
    /// Hamlib citation).
    public var requiresPreTransactionFlush: Bool { false }
}

// MARK: - Default Implementations

extension IcomRadioCommandSet {
    /// Default VFO selection implementation based on VFO operation model.
    ///
    /// Automatically handles the different VFO architectures:
    /// - **Targetable / CurrentOnly**: Uses standard VFO A/B codes
    ///   (`0x00` / `0x01`). Only `.a` and `.b` are meaningful.
    /// - **MainSub**: Uses Main/Sub codes (`0xD0` / `0xD1`) for
    ///   `.main` / `.sub`. `.a` / `.b` are silently mapped to Main / Sub
    ///   respectively so that callers using the generic VFO A/B API
    ///   still get a valid selection on dual-receiver radios. See
    ///   `Documentation/VFO_MODEL_AUDIT.md` for the semantics discussion.
    /// - **MainSubDualVFO**: Accepts BOTH Main/Sub (`0xD0` / `0xD1`) AND
    ///   VFO A/B (`0x00` / `0x01`), with A/B addressing the current
    ///   receiver rather than falling back to Main/Sub.
    /// - **None**: Returns `nil` (VFO selection not supported).
    public func selectVFOCommand(_ vfo: VFO) -> (command: [UInt8], data: [UInt8])? {
        switch vfoModel {
        case .targetable, .currentOnly:
            // Standard VFO A/B selection
            let vfoCode = VFOCodeHelper.standardCode(for: vfo)
            return ([CIVFrame.Command.selectVFO], [vfoCode])

        case .mainSub:
            // Main/Sub receiver architecture (2-state: Main or Sub only)
            // .main/.sub map directly; .a/.b fall back to Main/Sub (A=Main, B=Sub)
            // so that callers using the conventional VFO A/B API still get a valid selection.
            let vfoCode: UInt8
            switch vfo {
            case .main, .a: vfoCode = CIVFrame.VFOSelect.main  // 0xD0
            case .sub, .b:  vfoCode = CIVFrame.VFOSelect.sub   // 0xD1
            }
            return ([CIVFrame.Command.selectVFO], [vfoCode])

        case .mainSubDualVFO:
            // Main/Sub receiver with VFO A/B per receiver (4-state)
            // Supports BOTH band selection (.main/.sub) AND VFO selection (.a/.b)
            if let bandCode = VFOCodeHelper.mainSubCode(for: vfo) {
                // Band selection (Main=0xD0, Sub=0xD1)
                return ([CIVFrame.Command.selectVFO], [bandCode])
            } else if let vfoCode = VFOCodeHelper.dualVFOCode(for: vfo) {
                // VFO selection (A=0x00, B=0x01) on current receiver
                return ([CIVFrame.Command.selectVFO], [vfoCode])
            } else {
                return nil
            }

        case .none:
            // No VFO support
            return nil
        }
    }

    /// Whether this radio requires VFO selection before frequency/mode commands.
    ///
    /// This is computed from the VFO model:
    /// - **targetable**: true (must select target VFO)
    /// - **currentOnly**: true (must switch to desired VFO)
    /// - **mainSub**: true (must select Main/Sub)
    /// - **mainSubDualVFO**: true (must select band and/or VFO)
    /// - **none**: false (no VFO operations)
    public var requiresVFOSelection: Bool {
        switch vfoModel {
        case .targetable, .currentOnly, .mainSub, .mainSubDualVFO:
            return true
        case .none:
            return false
        }
    }

    // MARK: - Mode Commands

    /// Whether mode commands go through `0x26` (`C_SEND_SEL_MODE`).
    ///
    /// `true` when the radio is `.targetable` **and**
    /// ``acceptsSelectedVFOModeCommand`` is set. The frame is
    /// `0x26 [vfo, mode, data_flag, filter]`, where `vfo` is `0x00`
    /// for the selected VFO (`icom.c:2392-2394`,
    /// `icom_get_vfo_number_x25x26`). `IcomCIVProtocol` selects the
    /// VFO first, so it always sends `0x00`.
    ///
    /// As of v1.2.19 this is the IC-7300 and IC-7300MK2 only. Hamlib
    /// sends `0x26` for every mode on these (`x25x26_always = 1`,
    /// `ic7300.c:543`, `652`), which also clears the DATA flag when
    /// leaving a DATA mode. Before v1.2.19 every `.targetable` radio was
    /// treated this way, including the IC-7700 (which Hamlib never
    /// sends `0x26`) and the IC-F8101.
    public var supportsTargetableMode: Bool {
        vfoModel == .targetable && acceptsSelectedVFOModeCommand
    }

    /// See ``CIVCommandSet/usesSelectedVFOModeCommand``.
    public var usesSelectedVFOModeCommand: Bool {
        supportsTargetableMode
    }

    /// Default mode set command for normal (non-data) modes.
    ///
    /// Handles filter byte based on `requiresModeFilter`:
    /// - If true: Sends mode + filter byte (0x01 = FIL1, default filter)
    /// - If false: Sends mode only (IC-7100 family — NAKs if filter byte sent)
    public func setModeCommand(mode: UInt8) -> (command: [UInt8], data: [UInt8]) {
        setModeCommand(mode: mode, filter: CIVFrame.FilterCode.fil1)
    }

    /// Mode set command with an explicit CI-V filter selection.
    public func setModeCommand(
        mode: UInt8,
        filter: UInt8
    ) -> (command: [UInt8], data: [UInt8]) {
        if requiresModeFilter {
            return ([CIVFrame.Command.setMode], [mode, filter])
        } else {
            return ([CIVFrame.Command.setMode], [mode])
        }
    }

    /// Mode set command for DATA modes.
    ///
    /// Three different wire shapes depending on the radio's
    /// `vfoModel` and `requiresModeFilter`:
    ///
    /// - **``supportsTargetableMode`` radios** (IC-7300, IC-7300MK2)
    ///   — single frame `0x26 [vfo=0x00, mode, data_flag=0x01,
    ///   filter=FIL1]` that carries the DATA flag in the same
    ///   command. No follow-up needed.
    /// - **`requiresDataModeSubCommand` radios** (every other radio
    ///   with ``supportsDataMode``: IC-7100, IC-705, IC-7200, IC-7410,
    ///   IC-7600, IC-7610, IC-7700, IC-7800, IC-7851, IC-9100, IC-9700,
    ///   IC-910H, ID-5100, ID-52, …) — send the base mode first
    ///   via the normal `setModeCommand` path, then
    ///   `IcomCIVProtocol.setMode` follows up with `0x1A 0x06
    ///   [0x01, filter]` to flip the DATA sub-mode bit. The
    ///   value returned here is the base-mode frame; the
    ///   protocol takes care of the second frame.
    /// - **Legacy** radios without `data_mode_supported` and
    ///   without `requiresDataModeSubCommand` — fall back to the
    ///   original `0x06 [mode, filter=0x00]` shorthand for
    ///   compatibility.
    ///
    /// Matches Hamlib `icom_set_mode` for each family
    /// (`rigs/icom/icom.c` around line 2494; the specific
    /// runtime dispatch is documented in
    /// `Documentation/VFO_MODEL_AUDIT.md`).
    public func setDataModeCommand(mode: UInt8) -> (command: [UInt8], data: [UInt8]) {
        if supportsTargetableMode {
            // 0x26 [vfo=selected, mode, data_flag=0x01, filter=FIL1]
            return ([CIVFrame.Command.targetableMode],
                    [CIVFrame.selectedVFO, mode, 0x01, CIVFrame.FilterCode.fil1])
        } else if requiresDataModeSubCommand {
            // Non-targetable with explicit 0x1A 0x06 follow-up:
            // send the normal base-mode frame here; the protocol
            // sends 0x1A 0x06 separately to flip the data bit.
            return setModeCommand(mode: mode)
        } else if requiresModeFilter {
            // Legacy radios without data_mode_supported: the old
            // 0x06 [mode, filter=0x00] shorthand. Kept for
            // backward compatibility with any radio whose driver
            // historically relied on this.
            return ([CIVFrame.Command.setMode], [mode, CIVFrame.FilterCode.data])
        } else {
            // No filter byte, no follow-up. (No shipping radio
            // in our catalog hits this branch; reserved for a
            // future minimal-CAT radio.)
            return ([CIVFrame.Command.setMode], [mode])
        }
    }

    /// Whether this radio needs the separate `0x1A 0x06
    /// [data_flag, filter]` follow-up to enter/exit a DATA
    /// sub-mode after the base mode has been set.
    ///
    /// Returns `true` when the radio doesn't use `0x26`
    /// (``supportsTargetableMode``) **and** supports DATA sub-modes at
    /// all (`supportsDataMode`).
    /// - `0x26` radios skip the follow-up because the `0x26`
    ///   command above already carried the data flag in its
    ///   payload.
    /// - Radios with `supportsDataMode = false` (as of v1.2.6:
    ///   IC-7000) skip the follow-up because their firmware
    ///   doesn't implement DATA sub-mode dispatch. Hamlib gates
    ///   the same code path on `!priv_caps->data_mode_supported`
    ///   at `rigs/icom/icom.c:2434`.
    public var requiresDataModeSubCommand: Bool {
        !supportsTargetableMode && supportsDataMode
    }

    public func readModeCommand() -> [UInt8] {
        return [CIVFrame.Command.readMode]
    }

    public func parseModeResponse(_ response: CIVFrame) throws -> UInt8 {
        guard response.command.count == 1,
              response.command[0] == CIVFrame.Command.readMode,
              !response.data.isEmpty else {
            throw RigError.invalidResponse
        }
        return response.data[0]
    }

    // MARK: - Frequency Commands

    public func setFrequencyCommand(frequency: UInt64) -> (command: [UInt8], data: [UInt8]) {
        let bcd = BCDEncoding.encodeFrequency(frequency)
        return ([CIVFrame.Command.setFrequency], bcd)
    }

    public func readFrequencyCommand() -> [UInt8] {
        return [CIVFrame.Command.readFrequency]
    }

    public func parseFrequencyResponse(_ response: CIVFrame) throws -> UInt64 {
        guard response.command.count == 1,
              response.command[0] == CIVFrame.Command.readFrequency,
              response.data.count == 5 else {
            throw RigError.invalidResponse
        }
        return try BCDEncoding.decodeFrequency(response.data)
    }

    // MARK: - Power Commands

    /// Default power set command implementation.
    ///
    /// All Icom radios use percentage (0-100%) for power display.
    /// Command: 0x14 0x0A (Set RF Power Level)
    ///
    /// The percentage is sent as the nearest code, as Hamlib sends
    /// `L RFPOWER <percent / 100>` (`icom_level_code`, `icom.c:3405-3418` at
    /// 814b01163): 50% is `01 28`. Through v1.5.0 the code was truncated
    /// (`01 27`), so 50% read back as 49%.
    public func setPowerCommand(value: Int) -> (command: [UInt8], data: [UInt8]) {
        // Clamp to 0-100%
        let percentage = min(max(value, 0), 100)
        let scale = HamlibLevelCode.code(for: Double(percentage) / 100) ?? 0
        let bcd = BCDEncoding.encodePower(scale)
        return ([CIVFrame.Command.settings, CIVFrame.SettingsCode.rfPower], bcd)
    }

    public func readPowerCommand() -> [UInt8] {
        return [CIVFrame.Command.settings, CIVFrame.SettingsCode.rfPower]
    }

    public func parsePowerResponse(_ response: CIVFrame) throws -> Int {
        guard response.command.count >= 2,
              response.command[0] == CIVFrame.Command.settings,
              response.command[1] == CIVFrame.SettingsCode.rfPower,
              response.data.count >= 2 else {
            throw RigError.invalidResponse
        }
        // Clamp to the 0-255 scale. At full power the Xiegu G90 replies
        // `02 5F` instead of `02 55`, which decodes to 265 (103%).
        // Hamlib clamps it in `g90_get_level` (`xiegu.c:1392-1410`,
        // upstream `b61dd14d`); here the clamp is shared, since a valid
        // reply never exceeds 255 on any radio.
        let scale = min(BCDEncoding.decodePower(response.data), 255)
        // The nearest percentage to Hamlib's reading, `(float) code / 255`
        // (`icom.c:4942`), so every percentage written reads back unchanged.
        let fraction = Double(Float(scale) / 255)
        return Int((fraction * 100).rounded(.toNearestOrAwayFromZero))
    }

    // MARK: - PTT Commands

    /// Default PTT command implementation.
    ///
    /// Command: 0x1C 0x00 (PTT control)
    /// Data: 0x01 = transmit, 0x00 = receive
    public func setPTTCommand(enabled: Bool) -> (command: [UInt8], data: [UInt8]) {
        return ([CIVFrame.Command.ptt, 0x00], [enabled ? 0x01 : 0x00])
    }

    public func readPTTCommand() -> [UInt8] {
        return [CIVFrame.Command.ptt, 0x00]
    }

    public func parsePTTResponse(_ response: CIVFrame) throws -> Bool {
        guard response.command.count >= 2,
              response.command[0] == CIVFrame.Command.ptt,
              response.command[1] == 0x00,
              !response.data.isEmpty else {
            throw RigError.invalidResponse
        }
        return response.data[0] == 0x01
    }
}

// MARK: - Convenience Protocol for Standard Radios

/// Protocol for "standard" Icom radios that follow modern CI-V conventions.
///
/// Use this for most radios manufactured after 2010 that:
/// - Require mode filter byte
/// - Don't echo commands
/// - Use targetable VFO model
/// - Display power as percentage
///
/// Examples: IC-7300, IC-7610, IC-7700, IC-7800, IC-9100, IC-7200, IC-7410
public protocol StandardIcomRadio: IcomRadioCommandSet {}

extension StandardIcomRadio {
    // Standard defaults for modern radios
    public var vfoModel: VFOOperationModel { .targetable }
    public var requiresModeFilter: Bool { true }
    public var echoesCommands: Bool { false }
    public var powerUnits: PowerUnits { .percentage }
}
