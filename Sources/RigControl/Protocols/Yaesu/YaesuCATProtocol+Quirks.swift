import Foundation

// Per-model behavioural quirks for the Yaesu newcat command family.
//
// Extracted from `YaesuCATProtocol.swift` in the v1.2.4 structural
// refactor — the struct plus its presets grew to ~320 lines
// through the v1.2.0-v1.2.3 wire-format audit and dominated the
// actor file. Splitting it here keeps `YaesuCATProtocol.swift`
// under the 500-line soft cap and gives the quirks their own
// documented home.

extension YaesuCATProtocol {
    /// Per-model behavioural quirks.
    ///
    /// The Yaesu newcat command family is *mostly* uniform across
    /// modern HF radios, but the `ST` (split) and `FT` (TX VFO
    /// selection) commands diverge across models. This struct
    /// captures the differences without leaking Yaesu-specifics
    /// into the shared `RigCapabilities` type.
    ///
    /// Sourced from Hamlib `rigs/yaesu/newcat.c` — the
    /// `valid_commands` table (which model supports which command)
    /// and the model-specific branches inside `newcat_set_split_vfo`
    /// / `newcat_set_tx_vfo`.
    public struct Quirks: Sendable {
        /// `true` when the radio supports the `ST0;` / `ST1;` split
        /// command. FTDX-10, FT-DX101(D/MP), FT-710, FT-450 — but
        /// FT-450's `ST` means Step, not Split, so Hamlib excludes
        /// it there. See `newcat.c:578` and the exclusion at
        /// `newcat.c:8327`.
        public internal(set) var supportsSTSplit: Bool

        /// Accepts the FT-891's `ST2` split-with-5-kHz-offset status.
        /// Shared newcat ST replies otherwise allow only 0/1.
        public internal(set) var supportsOffsetSplitStatus: Bool

        /// `true` when the radio's `FT` command uses the `FT2;` /
        /// `FT3;` numeric encoding for VFO A/B (with `FT0;`/`FT1;`
        /// reserved for toggling the TX function). Applies to
        /// FT-950, FT-2000, FT-DX3000/5000/1200, FT-991(A),
        /// FTDX-10, FT-DX101(D/MP). Other radios use the classic
        /// `FT0;`/`FT1;` for A/B, the FTDX-9000 and FT-450 among them.
        /// See `newcat.c:8301-8307`.
        public internal(set) var usesFT23ForVFOSelection: Bool

        /// `true` when the radio's `FT` command exists at all. The
        /// FT-891 is the only known modern Yaesu HF radio that has
        /// no `FT` command per `newcat.c:516`. Without `FT`, split
        /// operation cannot be established via the newcat protocol.
        public let supportsFTVFOSelection: Bool

        /// `true` when `VS;` / `VS0;` / `VS1;` can inspect and select
        /// the receive VFO. Hamlib uses this for temporary receive-VFO
        /// switches when a non-targetable command must operate on VFO B.
        public internal(set) var supportsReceiveVFOSelection: Bool

        /// Number of decimal digits the radio's `FA` / `FB` frequency
        /// commands expect on the wire. Modern newcat radios use 9
        /// (FT-DX10 / FT-DX101 / FT-991A / FT-710 / FTX-1). Older
        /// newcat radios (identifiable by a 27- or 30-byte `IF`
        /// response per `newcat.c`) use 8. Default is 9.
        ///
        /// Prior to v1.2.0 this was hard-coded to 11, which no real
        /// Yaesu radio actually accepts — a latent bug affecting
        /// every newcat radio in the catalog. See the v1.2.0
        /// CHANGELOG for the fix.
        public let frequencyDigits: Int

        /// Per-radio `MD` mode selector table, or `nil` to use the
        /// shared newcat table,
        /// ``YaesuCATProtocol/newcatModeCodeTable`` (`1=LSB, 2=USB,
        /// 3=CW-U, 4=FM, 5=AM, 6=RTTY-L, 7=CW-L, 8=DATA-L, 9=RTTY-U,
        /// A=DATA-FM, B=FM-N, C=DATA-U, D=AM-N, E=C4FM, F=DATA-FM-N`,
        /// Hamlib `newcat.c:10963-10980`).
        ///
        /// The FTX-1 preset sets its own table, which currently has
        /// the same contents. Radios that use the shared table can
        /// leave this `nil`.
        public let modeCodeTable: [Mode: Character]?

        /// When `true`, `setMode` / `setFrequency` should send an
        /// `SV;` (or equivalent) prelude to force the radio out of
        /// Memory mode before the actual set command. Required by
        /// the FTX-1 per Hamlib `rigs/yaesu/ftx1/ftx1_mode.c`
        /// ("Memory-mode MD sets on Main are accepted but do not
        /// persist — they act as a transient memory-tune overlay").
        public let requiresMemoryModeEscape: Bool

        /// Per-family `SH` (IF filter / bandwidth) wire format. Yaesu
        /// newcat has four incompatible SH variants across the family
        /// per Hamlib `rigs/yaesu/newcat.c:9202-9220`. Defaults to
        /// ``SHCommandStyle/qualifierOnly`` — the form used by
        /// FT-950 / FT-991 / FT-991A / FTDX-5000 / FTDX-1200 /
        /// FTDX-9000 / FT-450(D).
        public let filterCommandStyle: SHCommandStyle

        /// `true` when the radio implements `RIG_TARGETABLE_MODE` per
        /// Hamlib — meaning the `MD` command's qualifier byte
        /// selects VFO A (`0`) or VFO B (`1`) rather than always
        /// addressing main. Applies to FT-2000, FTDX-5000, FTDX-9000,
        /// FTDX-10, FT-710, FTDX-101D/MP, and FTX-1. On these radios
        /// `setMode(mode, vfo: .b)` emits `MD1<char>;` instead of
        /// `MD0<char>;`.
        ///
        /// On non-targetable radios (FT-950, FT-991/A, FTDX-3000,
        /// FTDX-1200, FT-450(D), FT-891) the qualifier is always `0`
        /// and the `vfo` argument to `setMode` / `getMode` is
        /// ignored on the wire — the front-panel VFO selection
        /// dictates which VFO the mode change lands on.
        ///
        /// Cross-checked against `.targetable_vfo` in each Hamlib
        /// backend (`rigs/yaesu/*.c`); see `newcat.c:1797-1800`
        /// (set) and `newcat.c:1879-1882` (get) for the dispatch.
        public internal(set) var hasTargetableMode: Bool

        /// Query sent after a set command to find out whether the
        /// radio rejected it (a `?;` arrives before the query's reply).
        ///
        /// `"ID"` everywhere except the FTDX-9000, which Hamlib
        /// verifies with `"AI"` (`newcat.c:10806-10807`, `10926-10927`).
        /// See ``YaesuCATProtocol`` `sendSetCommand(_:)`.
        public internal(set) var verifyCommand: String

        /// Uses the `CF` command family (FTX-1, FT-710) for independent
        /// RX/TX clarifiers instead of the shared newcat
        /// `RC`/`RU`/`RD`/`RT`/`XT` commands.
        public let usesFTX1ClarifierCommands: Bool

        /// `SH` command wire format.
        ///
        /// Every value cites the Hamlib line where the format is
        /// emitted in `rigs/yaesu/newcat.c::newcat_set_rx_bandwidth`.
        /// Get-side format is inferred from the same file's
        /// `newcat_get_rx_bandwidth` (lines 9477-9486).
        public enum SHCommandStyle: Sendable, Equatable {
            /// `SH%c%02d;` set / `SH%c;` get, where `%c` is `0`
            /// (main) or `1` (sub). The default form — matches
            /// FT-950 / FT-991 / FT-991A / FTDX-5000 / FTDX-1200 /
            /// FTDX-9000 / FT-450(D). Hamlib `newcat.c:9218`.
            case qualifierOnly
            /// `SH0%02d;` set / `SH0;` get. VFO qualifier is always
            /// `0`, no separate `%c` byte. FT-2000 / FTDX-3000.
            /// Hamlib `newcat.c:9210` and `newcat.c:9481`.
            case zeroWithoutQualifier
            /// `SH00%02d;` set / `SH0;` get. Literal double-zero
            /// prefix. FTDX-10 / FT-710 / FTX-1. Hamlib
            /// `newcat.c:9214` (set) and `newcat.c:9481` (get; note
            /// FTX-1 falls through to the qualifier get form — see
            /// implementation note in ``YaesuCATProtocol/setIFFilter(_:)``).
            case doubleZero
            /// `SH%c%d%02d;` set / `SH%c;` get, where the second
            /// digit is the "bandwidth on" flag. FT-DX101D/MP send
            /// the actual on-state; FT-891 always sends `1`.
            /// Hamlib `newcat.c:9205-9207`.
            case vfoAndNarrow(narrowAlwaysOn: Bool)
        }

        /// Full scale of the `SQ` squelch level on the wire: 100 on the
        /// FT-991/991A, FT-891, FT-710, FTDX-10 and FTDX-101D/MP, 255
        /// elsewhere. Hamlib scales by each model's `level_gran` SQL step
        /// (`newcat_set_level` RIG_LEVEL_SQL, `newcat.c:4703-4716`).
        /// Through v1.3.1 every radio got 0-255, so 30% squelch reached a
        /// 0-100 radio as 76%.
        public internal(set) var squelchMax: Int = 255

        /// Full scale of the `RG` RF gain level: 30 on the FT-891, 255
        /// elsewhere (Hamlib `level_gran` RF step).
        public internal(set) var rfGainMax: Int = 255

        /// Full scale of the `RL` noise-reduction level: 11 on the
        /// FT-450/450D, 15 elsewhere (Hamlib `newcat_set_level`
        /// RIG_LEVEL_NR, `newcat.c:4549-4590`).
        public internal(set) var noiseReductionLevelMax: Int = 15

        /// FTX-1 `PC`: a head digit then the watts, `PC1nnn;` on the
        /// field head (0.5-10 W, `PC10.5;` below 1 W) and `PC2nnn;` with
        /// the Optima / SPA-1 amplifier (5-100 W), per Hamlib
        /// `ftx1_set_power` / `ftx1_get_power` (`ftx1_audio.c:310-455`).
        /// Other newcat radios take `PCnnn;`.
        public internal(set) var usesFTX1PowerCommands: Bool = false

        /// The radio's attenuator steps in dB. `RA0n` selects step n
        /// (1-based) of this list; `RA00` is off. Hamlib indexes the
        /// model's `.attenuator` caps list the same way
        /// (`newcat_set_level` RIG_LEVEL_ATT, `newcat.c:4492-4533`).
        /// Through v1.3.1 the codes were fixed at 6/12/18 dB, wrong on
        /// radios with another list (FT-991A: `RA01` is 12 dB).
        public internal(set) var attenuatorSteps: [Int] = [6, 12, 18]

        /// S-meter calibration from the model's Hamlib `.str_cal`; see
        /// ``YaesuCATProtocol/getSignalStrength()``.
        public internal(set) var sMeterCalibration: CalibrationTable = YaesuCATProtocol.defaultSMeterCalibration

        // MARK: Per-model function forms (newcat_set_func / newcat_vfo_op)

        /// `PR0n` (receiver digit) or `PRn` for the speech compressor.
        /// Hamlib sends `PR0n` on the FT-891/991/710, FTDX-1200/3000 and
        /// FTDX-101D/MP and `PRn` on the rest (`newcat.c:6354-6366`).
        public internal(set) var compressorHasReceiverDigit: Bool = true

        /// The `LK` values for lock on and off: `7` / `4` on the
        /// FTDX-1200/3000/5000/101D/101MP, `1` / `0` elsewhere
        /// (`newcat.c:6227-6243`).
        public internal(set) var lockOnCode: String = "1"
        /// See ``lockOnCode``.
        public internal(set) var lockOffCode: String = "0"

        /// Starts an ATU tune: `AC003` on the FT-710, `AC002` elsewhere
        /// (`newcat_vfo_op` RIG_OP_TUNE, `newcat.c:7563-7571`).
        public internal(set) var tuneCommand: String = "AC002"

        /// Copies VFO A to B: `VV` on the FT-450, `AB` elsewhere
        /// (`newcat.c:7575-7583`).
        public internal(set) var copyVFOCommand: String = "AB"

        /// TX-meter calibration from the model's Hamlib caps; see
        /// ``YaesuCATProtocol/MeterCalibration``.
        public internal(set) var meterCalibration: MeterCalibration = .default

        /// The FTDX-9000 numbers its meters `RM06`-`RM11`; the rest
        /// `RM3`-`RM8` (`newcat_get_level`, `newcat.c:5317-5432`).
        public internal(set) var usesTwoDigitMeterNumbers: Bool = false

        /// The FT-2000 reads its power meter on the 200 W FT-2000D table
        /// and halves the result (`newcat.c:5685-5690`).
        public internal(set) var halvesRFPowerMeter: Bool = false

        /// The FTDX-3000 / FTDX-5000 read SWR on `RM2` while the tuner is
        /// on, which needs the front-panel meter set to SWR; with the
        /// tuner off they use `RM6` like the rest (`newcat.c:5327-5345`).
        public internal(set) var readsTunerSWROnRM2: Bool = false

        /// Returns a copy with the TX-meter settings replaced.
        ///
        /// - Parameters:
        ///   - calibration: ``meterCalibration``.
        ///   - twoDigitNumbers: ``usesTwoDigitMeterNumbers``.
        ///   - halvesRFPower: ``halvesRFPowerMeter``.
        ///   - tunerSWROnRM2: ``readsTunerSWROnRM2``.
        /// - Returns: The adjusted quirks.
        public func withMeters(
            _ calibration: MeterCalibration,
            twoDigitNumbers: Bool = false,
            halvesRFPower: Bool = false,
            tunerSWROnRM2: Bool = false
        ) -> Quirks {
            var copy = self
            copy.meterCalibration = calibration
            copy.usesTwoDigitMeterNumbers = twoDigitNumbers
            copy.halvesRFPowerMeter = halvesRFPower
            copy.readsTunerSWROnRM2 = tunerSWROnRM2
            return copy
        }

        /// How CW text is sent through the keyer memories.
        public enum CWMessageStyle: Sendable, Equatable {
            /// `KM1<text>;` then `KY6;` (Hamlib `newcat_send_morse`,
            /// `newcat.c:7304-7387`). A single digit plays a stored
            /// message, 1-`storedMessages` (3 on the FT-450, 5 elsewhere):
            /// `KY6`-`KYA`, or `KY1`-`KY5` on the FT-710.
            case newcat(storedMessages: Int, playsSlotsDirectly: Bool)
            /// FTX-1: `KM5<text>;` then `KY05;`, stop with `KY00;`
            /// (Hamlib `ftx1_cw.c`).
            case ftx1
        }

        /// CW message style.
        public internal(set) var cwMessageStyle: CWMessageStyle = .newcat(storedMessages: 5, playsSlotsDirectly: false)

        /// `KP` pitch scale: `KP%02d` is `(hz - min + step/2) / step`
        /// (`newcat_set_level` RIG_LEVEL_CWPITCH, `newcat.c:4310-4323`).
        /// 300 Hz + 10 Hz steps on most radios; 400 + 100 on the
        /// FT-450/450D; 300 + 50 on the FT-950 / FT-2000 / FTDX-9000
        /// (Hamlib `level_gran`).
        public internal(set) var cwPitchMinHz: Int = 300
        /// See ``cwPitchMinHz``.
        public internal(set) var cwPitchStepHz: Int = 10

        /// Creates a quirks preset; every parameter defaults to modern-newcat behavior.
        public init(
            supportsSTSplit: Bool = false,
            supportsOffsetSplitStatus: Bool = false,
            usesFT23ForVFOSelection: Bool = false,
            supportsFTVFOSelection: Bool = true,
            supportsReceiveVFOSelection: Bool = false,
            frequencyDigits: Int = 9,
            modeCodeTable: [Mode: Character]? = nil,
            requiresMemoryModeEscape: Bool = false,
            filterCommandStyle: SHCommandStyle = .qualifierOnly,
            hasTargetableMode: Bool = false,
            verifyCommand: String = "ID",
            usesFTX1ClarifierCommands: Bool = false
        ) {
            self.supportsSTSplit = supportsSTSplit
            self.supportsOffsetSplitStatus = supportsOffsetSplitStatus
            self.usesFT23ForVFOSelection = usesFT23ForVFOSelection
            self.supportsFTVFOSelection = supportsFTVFOSelection
            self.supportsReceiveVFOSelection = supportsReceiveVFOSelection
            self.frequencyDigits = frequencyDigits
            self.modeCodeTable = modeCodeTable
            self.requiresMemoryModeEscape = requiresMemoryModeEscape
            self.filterCommandStyle = filterCommandStyle
            self.hasTargetableMode = hasTargetableMode
            self.verifyCommand = verifyCommand
            self.usesFTX1ClarifierCommands = usesFTX1ClarifierCommands
        }

        /// Portable / mobile radios (FT-817/818/857/897/847/920/100/
        /// 1000MP): pre-newcat binary CAT — this shared newcat
        /// implementation does not drive them anyway, but for the
        /// factories that reference this struct we default to the
        /// classic (non-newcat) semantics.
        public static let classic = Quirks()

        /// FT-950, FT-DX5000/1200, FT-991, FT-991A, FTDX-9000 —
        /// no `ST` command, `FT` uses 2/3 for VFO A/B, `SH%c%02d;`
        /// filter format. Split is not a first-class state on these
        /// radios; operators drive split by explicitly selecting TX
        /// VFO.
        ///
        /// FT-2000 and FTDX-3000 belong to a different SH family
        /// (`SH0%02d;`) — use ``ft2000Family`` for those.
        public static let newcatNoST = Quirks(
            supportsSTSplit: false,
            usesFT23ForVFOSelection: true,
            supportsFTVFOSelection: true,
            filterCommandStyle: .qualifierOnly
        )

        /// FT-2000 / FTDX-3000 — same `ST` / `FT` behavior as
        /// ``newcatNoST`` but the SH (IF filter / bandwidth) command
        /// uses the `SH0%02d;` form (no VFO byte, just a fixed
        /// zero). Hamlib `newcat.c:9210`, `newcat.c:9481`.
        public static let ft2000Family = Quirks(
            supportsSTSplit: false,
            usesFT23ForVFOSelection: true,
            supportsFTVFOSelection: true,
            filterCommandStyle: .zeroWithoutQualifier
        )

        /// FT-DX10, FT-DX101D, FT-DX101MP — full `ST` support and
        /// `FT` uses 2/3 for VFO selection. Prefer the family-
        /// specific presets ``ftdx10Family`` and ``ftdx101Family``
        /// where possible: FTDX-10 uses `SH00%02d;` while the
        /// FTDX-101 pair uses `SH%c%d%02d;` (VFO + narrow flag).
        /// This preset defaults to the ``SHCommandStyle/qualifierOnly``
        /// form and is retained for source compatibility.
        public static let newcatWithSTDX = Quirks(
            supportsSTSplit: true,
            usesFT23ForVFOSelection: true,
            supportsFTVFOSelection: true
        )

        /// FT-DX10 — ST-DX split, `FT` 2/3 VFO, and the double-zero
        /// SH form (`SH00%02d;`). Has RIG_TARGETABLE_MODE. Hamlib
        /// `newcat.c:9214`, `rigs/yaesu/ftdx10.c:.targetable_vfo`.
        public static let ftdx10Family = Quirks(
            supportsSTSplit: true,
            usesFT23ForVFOSelection: true,
            supportsFTVFOSelection: true,
            filterCommandStyle: .doubleZero,
            hasTargetableMode: true
        )

        /// FT-DX101D / FT-DX101MP — ST-DX split, `FT` 2/3 VFO, and
        /// the VFO-plus-narrow SH form (`SH%c%d%02d;`). The narrow
        /// flag reflects the actual bandwidth-on state on these
        /// radios (unlike the FT-891 which always sends `1`). Has
        /// RIG_TARGETABLE_MODE. Hamlib `newcat.c:9205-9207`,
        /// `rigs/yaesu/ftdx101.c:.targetable_vfo`.
        ///
        /// **Implementation note:** SwiftRigControl's `IFFilter` API
        /// has three symbolic slots and no separate "bandwidth off"
        /// state, so this preset always emits the flag as `1`. That
        /// matches how flrig and WSJT-X drive DX101 in practice.
        public static let ftdx101Family = Quirks(
            supportsSTSplit: true,
            usesFT23ForVFOSelection: true,
            supportsFTVFOSelection: true,
            filterCommandStyle: .vfoAndNarrow(narrowAlwaysOn: false),
            hasTargetableMode: true
        )

        /// FT-710 — supports `ST` split, uses classic `FT0;`/`FT1;`
        /// for VFO A/B selection, and the double-zero SH form
        /// (`SH00%02d;`). Has RIG_TARGETABLE_MODE. Hamlib
        /// `newcat.c:9214`, `rigs/yaesu/ft710.c:.targetable_vfo`.
        public static let ft710 = Quirks(
            supportsSTSplit: true,
            usesFT23ForVFOSelection: false,
            supportsFTVFOSelection: true,
            filterCommandStyle: .doubleZero,
            hasTargetableMode: true,
            // Hamlib drives FT-710 RIT/XIT with the CF clarifier commands
            // (ft710.c:281-284 newcat_set_clarifier_frequency, CF%c01%+05d;
            // newcat_set_clarifier, CF%c00%d%d000, newcat.c:11236-11290),
            // the same scheme as the FTX-1. Through v1.3.1 it used
            // RC / RU / RT / XT.
            usesFTX1ClarifierCommands: true
        )

        /// FT-450 / FT-450D — `ST` means Step, not Split, on this
        /// radio. Hamlib explicitly disables split via `ST`
        /// (`newcat.c:8327`). Fall back to `FT` for VFO selection.
        /// SH uses the default `qualifierOnly` form.
        public static let ft450 = Quirks(
            supportsSTSplit: false,
            usesFT23ForVFOSelection: false,
            supportsFTVFOSelection: true,
            filterCommandStyle: .qualifierOnly
        )

        /// FT-891 — no `FT` command per `newcat.c:516`. Its dedicated
        /// backend uses ST for split and also accepts ST2 (+5 kHz).
        /// Explicit TX VFO selection remains unavailable. SH
        /// uses `SH%c%d%02d;` with the narrow flag always `1`
        /// per Hamlib `newcat.c:9207`.
        public static let ft891 = Quirks(
            // Hamlib's FT-891 has its own split: `ST1;` / `ST0;`
            // (ft891.c:377-420), although the shared newcat table
            // lists no ST for it.
            supportsSTSplit: true,
            supportsOffsetSplitStatus: true,
            usesFT23ForVFOSelection: false,
            supportsFTVFOSelection: false,
            filterCommandStyle: .vfoAndNarrow(narrowAlwaysOn: true)
        )

        /// Returns a copy with ``usesFT23ForVFOSelection`` replaced.
        ///
        /// - Parameter enabled: `true` for `FT2;` / `FT3;`, `false` for
        ///   `FT0;` / `FT1;`.
        /// - Returns: The adjusted quirks.
        public func withFT23VFOSelection(_ enabled: Bool) -> Quirks {
            var copy = self
            copy.usesFT23ForVFOSelection = enabled
            return copy
        }

        /// Returns a copy with receive-VFO selection support overridden.
        public func withReceiveVFOSelection(_ enabled: Bool = true) -> Quirks {
            var copy = self
            copy.supportsReceiveVFOSelection = enabled
            return copy
        }

        /// Returns a copy of this preset with `hasTargetableMode`
        /// overridden. Convenience for factory sites where a
        /// preset shared across models needs per-radio targetable-
        /// mode gating (e.g. `.ft2000Family` is shared by FT-2000
        /// which is targetable and FTDX-3000 which is not).
        public func withTargetableMode(_ enabled: Bool = true) -> Quirks {
            // Copy-and-mutate: the previous field-by-field rebuild
            // silently dropped usesFTX1ClarifierCommands.
            var copy = self
            copy.hasTargetableMode = enabled
            return copy
        }

        /// Returns a copy with ``verifyCommand`` replaced.
        ///
        /// - Parameter command: The verification query, without the
        ///   `;` terminator (`"AI"` for the FTDX-9000).
        /// - Returns: The adjusted quirks.
        public func withVerifyCommand(_ command: String) -> Quirks {
            var copy = self
            copy.verifyCommand = command
            return copy
        }

        /// Returns a copy with per-model level scales replaced.
        ///
        /// Values come from the model's Hamlib caps (`rigctl -m <model> -u`).
        ///
        /// ```swift
        /// let quirks = Quirks.newcatNoST.withLevelScales(squelchMax: 100, attenuatorSteps: [12])
        /// ```
        ///
        /// - Parameters:
        ///   - squelchMax: ``squelchMax``, or `nil` to keep it.
        ///   - rfGainMax: ``rfGainMax``, or `nil` to keep it.
        ///   - noiseReductionLevelMax: ``noiseReductionLevelMax``, or `nil` to keep it.
        ///   - attenuatorSteps: ``attenuatorSteps``, or `nil` to keep it.
        ///   - sMeterCalibration: ``sMeterCalibration``, or `nil` to keep it.
        /// - Returns: The adjusted quirks.
        public func withLevelScales(
            squelchMax: Int? = nil,
            rfGainMax: Int? = nil,
            noiseReductionLevelMax: Int? = nil,
            attenuatorSteps: [Int]? = nil,
            sMeterCalibration: CalibrationTable? = nil
        ) -> Quirks {
            var copy = self
            if let sMeterCalibration { copy.sMeterCalibration = sMeterCalibration }
            if let squelchMax { copy.squelchMax = squelchMax }
            if let rfGainMax { copy.rfGainMax = rfGainMax }
            if let noiseReductionLevelMax { copy.noiseReductionLevelMax = noiseReductionLevelMax }
            if let attenuatorSteps { copy.attenuatorSteps = attenuatorSteps }
            return copy
        }

        /// Returns a copy with per-model function command forms replaced.
        ///
        /// ```swift
        /// let quirks = Quirks.newcatNoST.withFunctionForms(compressorHasReceiverDigit: false)
        /// ```
        ///
        /// - Parameters:
        ///   - compressorHasReceiverDigit: ``compressorHasReceiverDigit``, or `nil` to keep it.
        ///   - lockCodes: ``lockOnCode`` and ``lockOffCode``, or `nil` to keep them.
        ///   - tuneCommand: ``tuneCommand``, or `nil` to keep it.
        ///   - copyVFOCommand: ``copyVFOCommand``, or `nil` to keep it.
        ///   - cwPitch: ``cwPitchMinHz`` and ``cwPitchStepHz``, or `nil` to keep them.
        ///   - cwMessageStyle: ``cwMessageStyle``, or `nil` to keep it.
        /// - Returns: The adjusted quirks.
        public func withFunctionForms(
            compressorHasReceiverDigit: Bool? = nil,
            lockCodes: (on: String, off: String)? = nil,
            tuneCommand: String? = nil,
            copyVFOCommand: String? = nil,
            cwPitch: (minHz: Int, stepHz: Int)? = nil,
            cwMessageStyle: CWMessageStyle? = nil
        ) -> Quirks {
            var copy = self
            if let compressorHasReceiverDigit { copy.compressorHasReceiverDigit = compressorHasReceiverDigit }
            if let lockCodes {
                copy.lockOnCode = lockCodes.on
                copy.lockOffCode = lockCodes.off
            }
            if let tuneCommand { copy.tuneCommand = tuneCommand }
            if let copyVFOCommand { copy.copyVFOCommand = copyVFOCommand }
            if let cwMessageStyle { copy.cwMessageStyle = cwMessageStyle }
            if let cwPitch {
                copy.cwPitchMinHz = cwPitch.minHz
                copy.cwPitchStepHz = cwPitch.stepHz
            }
            return copy
        }
    }
}
