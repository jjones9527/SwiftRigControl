import Foundation

// rigctld `\dump_caps` and `\dump_state`. Split from
// RigctldCommandHandler.swift to keep it under the 500-line soft cap.

extension RigctldCommandHandler {

    // MARK: - Information Commands

    func dumpCapabilities() async -> RigctldResponse {
        var lines: [String] = []

        let name = await rigController.radioName
        let caps = await rigController.capabilities

        lines.append("Caps dump for model: \(name)")
        lines.append("Model name: \(name)")
        lines.append("Mfg name: SwiftRigControl")
        lines.append("Backend: SwiftRigControl")
        lines.append("Rig type: Transceiver")
        lines.append("PTT type: RIG")
        let hasDCD = await rigController.supportsDCD
        lines.append("DCD type: \(hasDCD ? "RIG" : "NONE")")
        lines.append("Can get DCD: \(hasDCD ? "Y" : "N")")
        let readable = await rigController.readableReceiverSettings
        let writable = await rigController.writableReceiverSettings
        for setting in ReceiverSetting.allCases {
            lines.append("Can get \(setting.fieldLabel): \(readable.contains(setting) ? "Y" : "N")")
            lines.append("Can set \(setting.fieldLabel): \(writable.contains(setting) ? "Y" : "N")")
        }
        lines.append("Has priv data: 1")

        // Frequency ranges
        lines.append("Freq range:")
        if let freqRange = caps.frequencyRange {
            lines.append("  \(freqRange.min)-\(freqRange.max) Hz")
        } else if let firstRange = caps.detailedFrequencyRanges.first {
            lines.append("  \(firstRange.min)-\(firstRange.max) Hz")
        }

        // Modes
        lines.append("Modes:")
        for mode in hamlibOrderedModes(caps.supportedModes) {
            lines.append("  \(formatMode(mode))")
        }

        // VFO operations
        lines.append("VFO ops: TOGGLE COPY")
        if caps.hasSplit {
            lines.append("Split: Yes")
        }

        // Power
        if caps.powerControl {
            lines.append("Max power: \(caps.maxPower) W")
        }

        // Level capabilities
        lines.append("Has set level: AF RF SQL PREAMP ATT RFPOWER AGC NB NR IF")
        lines.append("Has get level: AF RF SQL PREAMP ATT RFPOWER AGC NB NR IF")
        lines.append("Has set powerstat: Yes")

        return RigctldResponse(data: lines, command: .dumpCapabilities)
    }

    /// Emit the canonical Hamlib `\dump_state` payload.
    ///
    /// This is the wire format `netrigctl_open()` (in Hamlib's
    /// `rigs/dummy/netrigctl.c`) parses positionally with a fixed
    /// sequence of `read_string(..., "\n", ...)` + `num_sscanf`
    /// calls. Any missing or malformed line bails the client with
    /// `-8 Protocol error`, which is what MacWinlink beta37 saw
    /// when Direwolf's `PTT RIG 2` path (netrigctl backend) pointed
    /// at our embedded server (jjones9527/macwinlink-releases#54).
    ///
    /// Format (Hamlib `rigctl_parse.c:4685` `dump_state` +
    /// `netrigctl.c:249` `netrigctl_open`):
    /// ```
    /// <protocol_version>
    /// <rig_model>
    /// <itu_region>
    /// <rx_range_1>        // one per RX slot, up to HAMLIB_FRQRANGESIZ
    /// ...
    /// 0 0 0 0 0 0 0       // RX range terminator
    /// <tx_range_1>        // one per TX slot
    /// ...
    /// 0 0 0 0 0 0 0       // TX range terminator
    /// <tuning_step_1>     // one per step, up to HAMLIB_TSLSTSIZ
    /// ...
    /// 0 0                 // TS terminator
    /// <filter_1>          // one per filter, up to HAMLIB_FLTLSTSIZ
    /// ...
    /// 0 0                 // filter terminator
    /// <max_rit>
    /// <max_xit>
    /// <max_ifshift>
    /// <announces>
    /// <preamp values, space-separated, blank if none>
    /// <attenuator values, space-separated, blank if none>
    /// <has_get_func hex>
    /// <has_set_func hex>
    /// <has_get_level hex>
    /// <has_set_level hex>
    /// <has_get_parm hex>
    /// <has_set_parm hex>
    /// ```
    /// Where per-radio data isn't modeled by our capabilities, we
    /// emit safe conservative defaults that netrigctl_open accepts.
    /// The goal is a parseable handshake, not exhaustive capability
    /// accuracy — that lives in `\dump_caps`.
    func dumpState() async -> RigctldResponse {
        var lines: [String] = []
        let caps = await rigController.capabilities

        // Protocol version + model + (deprecated) ITU region.
        // Hamlib `rigctl_parse.c:4696` uses `RIGCTLD_PROT_VER = 1`;
        // matching that unlocks the "protocol 1" `setting=value`
        // extension section. netrigctl reads the deprecated region
        // field but never uses it — real Hamlib emits `0` for
        // backward compat (see `rigctl_parse.c:4702`).
        lines.append("1")                                        // protocol version
        lines.append("2")                                        // rig_model = NETRIGCTL
        lines.append("0")                                        // deprecated ITU region

        // ---- RX frequency ranges + terminator ----
        // Line format (from `rigctl_parse.c:4708`):
        //   <startf> <endf> <modes-mask-hex> <low_power> <high_power>
        //   <vfo-mask-hex> <ant-mask-hex>
        // netrigctl parses 7 fields via `num_sscanf`
        // (`netrigctl.c:334`); anything less kills `-RIG_EPROTO`.
        //
        // The modes mask is the radio's Hamlib `mode_list`
        // (``hamlibModeMask()``), the same mask `get_modes` lists. A master
        // netrigctl client builds its `mode_list` as the OR of these masks
        // (netrigctl.c:694-705 at ba5c3640c), not from the filter list.
        // Through v1.6.0 every radio printed `0x1ff`.
        //
        // Divergence: rigctld prints each backend range with its own modes
        // (rigctl_parse.c:5432-5460), e.g. IC-7100 TX ranges without AM plus
        // HF AM-only ranges at 25 W (ic7100.c:304-313). Our slots are the
        // radio's band plan, not Hamlib's ranges, so every line carries the
        // whole mask; the OR a client computes is the same. Radios in
        // HamlibRangeManifest (the Kenwood handhelds and mobiles) print
        // Hamlib's ranges exactly instead.
        //
        // `-1 / -1` = don't-care power window (netrigctl treats -1 as
        // "unknown"). `0x03` for both VFO and antenna masks = "both VFOs,
        // both antennas" — inert defaults that don't lock behavior.
        let modesMask = "0x" + String(await hamlibModeMask(), radix: 16)
        let vfoMask = "0x3"
        let antMask = "0x3"

        // If we have detailed ranges, use them (each becomes a slot);
        // else fall back to the coarse `frequencyRange`; else emit no
        // RX ranges at all (immediate terminator — allowed but
        // unusual).
        // Radios in ``HamlibRangeManifest`` print Hamlib's own ranges and
        // steps instead: per-range modes, mW powers, VFO and antenna masks.
        let manifest = HamlibRangeManifest.entries[rigController.radio.fullName]
        let rxRanges = rxFrequencyRanges(caps: caps)
        if let manifest {
            lines += manifest.rx.map(Self.rangeLine)
        } else {
            for range in rxRanges {
                lines.append("\(range.startHz) \(range.endHz) \(modesMask) -1 -1 \(vfoMask) \(antMask)")
            }
        }
        lines.append("0 0 0 0 0 0 0")                            // RX terminator

        // ---- TX frequency ranges + terminator ----
        // For TX we filter to ranges the radio can transmit on.
        // Users of `.detailedFrequencyRanges` mark this per-band
        // (some HF radios are RX-only above 30 MHz); users of the
        // coarse `frequencyRange` fall through to "TX = RX" which
        // matches what netrigctl expected before per-band TX
        // policy existed.
        let txRanges = txFrequencyRanges(caps: caps, fallback: rxRanges)
        let lowPower: Int
        let highPower: Int
        if caps.powerControl {
            // Hamlib expresses power in milliwatts. `caps.maxPower`
            // is the rated output in watts on every radio, including
            // `.percentage` (Icom/Xiegu) ones. It is one figure per
            // radio, not Hamlib's per-band tx_range high power.
            lowPower = 1_000                                     // conservative 1W floor
            highPower = max(caps.maxPower, 1) * 1_000
        } else {
            lowPower = -1
            highPower = -1
        }
        if let manifest {
            lines += manifest.tx.map(Self.rangeLine)
        } else {
            for range in txRanges {
                lines.append("\(range.startHz) \(range.endHz) \(modesMask) \(lowPower) \(highPower) \(vfoMask) \(antMask)")
            }
        }
        lines.append("0 0 0 0 0 0 0")                            // TX terminator

        // ---- Tuning steps + terminator ----
        // Line format: `<modes-mask-hex> <step-hz>`. Real rigs
        // enumerate every per-mode step; each step here applies to all
        // the radio's modes (the range-line mask), or a single "any
        // step" slot of 1 Hz when none are modeled. netrigctl
        // never enforces the step against `set_freq` — it just
        // needs the sequence to parse.
        if let manifest {
            lines += manifest.steps.map { "0x\(String($0.modes, radix: 16)) \($0.hz)" }
        } else if caps.availableTuningSteps.isEmpty {
            lines.append("\(modesMask) 1")
        } else {
            for step in caps.availableTuningSteps {
                lines.append("\(modesMask) \(Int(step))")
            }
        }
        lines.append("0 0")                                      // TS terminator

        // ---- Filter widths + terminator ----
        // `0x<modes> <width>` per entry of the filter list, as rigctld
        // prints `rs->filters` (rigctl_parse.c:5474-5480 at ba5c3640c). A
        // master client derives rig_passband_normal / _narrow / _wide from
        // it, and caches the normal width when it sets a mode with width 0
        // (cache.c:451-470), so it must be the list `get_modes` reads.
        for filter in await hamlibFilterList() {
            lines.append("0x\(String(filter.modes, radix: 16)) \(filter.width)")
        }
        lines.append("0 0")                                      // filter terminator

        // ---- Scalar limits ----
        // We don't model these per-radio yet. Zero is the "no
        // capability" sentinel that netrigctl accepts and that
        // reflects our current runtime behavior (no RIT/XIT/IF
        // shift levers exposed through CATProtocol).
        lines.append("0")                                        // max_rit
        lines.append("0")                                        // max_xit
        lines.append("0")                                        // max_ifshift

        // Announces bitmask. Hamlib `RIG_ANN_NONE = 0`.
        lines.append("0")                                        // announces

        // Preamp / attenuator lists. Space-separated, terminated
        // implicitly by end-of-line (netrigctl `sscanf(..., %d %d
        // ...)` accepts blank → 0 slots).
        lines.append("")                                         // preamp list
        lines.append("")                                         // attenuator list

        // ---- Function / level / parm bitmasks ----
        // netrigctl parses each with `strtoll(buf, NULL, 0)` and copies
        // them into the client's caps; Hamlib then refuses any function
        // or level outside them before sending. Bits follow rig.h
        // RIG_FUNC_* / RIG_LEVEL_*. has_get_parm / has_set_parm list the
        // parameters served by `\get_parm` / `\set_parm`.
        // Masks are built per radio (RigctldCommandHandler+CapabilityMasks).
        let functions = await hamlibFunctionMasks()
        let levels = await hamlibLevelMasks()
        lines.append("0x" + String(functions.get, radix: 16))  // has_get_func
        lines.append("0x" + String(functions.set, radix: 16))  // has_set_func
        lines.append("0x" + String(levels.get, radix: 16))      // has_get_level
        lines.append("0x" + String(levels.set, radix: 16))      // has_set_level
        let parms = await hamlibParameterMasks()
        lines.append("0x" + String(parms.get, radix: 16))       // has_get_parm
        lines.append("0x" + String(parms.set, radix: 16))       // has_set_parm

        // Protocol 1 extension: `setting=value` lines terminated
        // by a `done` line. netrigctl skips these for `prot_ver == 0`
        // (see `netrigctl.c:628`); we advertise protocol 1 above,
        // so include the useful bits Direwolf/WSJT-X/JS8Call may
        // probe. `chk_vfo_executed` gating on the Hamlib side means
        // these are always safe to emit — the client either uses
        // them (protocol 1) or ignores them (protocol 0, but we
        // never claim that).
        let hasSetVFO = caps.hasVFOB ? 1 : 0
        // Hamlib prints caps->vfo_ops as "0x%x" (rigctl_parse.c:5383); the mask
        // comes from the operations this radio really performs.
        lines.append("vfo_ops=0x" + String(VFOOperation.hamlibMask(caps.supportedVFOOperations), radix: 16))
        lines.append("ptt_type=0x1")                             // RIG_PTT_RIG
        lines.append("targetable_vfo=0x0")
        lines.append("has_set_vfo=\(hasSetVFO)")
        lines.append("has_get_vfo=\(hasSetVFO)")
        lines.append("has_set_freq=1")
        lines.append("has_get_freq=1")
        lines.append("has_set_conf=0")
        lines.append("has_get_conf=0")
        lines.append("has_power2mW=1")
        lines.append("has_mW2power=1")
        lines.append("has_get_ant=1")
        lines.append("has_set_ant=1")
        lines.append("timeout=1000")                             // ms; matches Hamlib default
        lines.append("rig_model=2")
        lines.append("done")

        return RigctldResponse(data: lines, command: .dumpState, suppressRPRTTrailer: true)
    }

    /// A ``HamlibRangeManifest`` range in rigctld's `dump_state` line format
    /// (rigctl_parse.c:5432-5460 at ba5c3640c).
    private static func rangeLine(_ range: HamlibRangeManifest.Range) -> String {
        "\(range.start) \(range.end) 0x\(String(range.modes, radix: 16)) \(range.lowPower) \(range.highPower) "
            + "0x\(String(range.vfo, radix: 16)) 0x\(String(range.ant, radix: 16))"
    }

    /// Compact wire representation of a frequency slot.
    private struct FreqSlot {
        let startHz: UInt64
        let endHz: UInt64
    }

    private func rxFrequencyRanges(caps: RigCapabilities) -> [FreqSlot] {
        if !caps.detailedFrequencyRanges.isEmpty {
            return caps.detailedFrequencyRanges.map { FreqSlot(startHz: $0.min, endHz: $0.max) }
        }
        if let range = caps.frequencyRange {
            return [FreqSlot(startHz: range.min, endHz: range.max)]
        }
        return []
    }

    private func txFrequencyRanges(caps: RigCapabilities, fallback: [FreqSlot]) -> [FreqSlot] {
        if !caps.detailedFrequencyRanges.isEmpty {
            let tx = caps.detailedFrequencyRanges
                .filter(\.canTransmit)
                .map { FreqSlot(startHz: $0.min, endHz: $0.max) }
            return tx.isEmpty ? fallback : tx
        }
        return fallback
    }
}
