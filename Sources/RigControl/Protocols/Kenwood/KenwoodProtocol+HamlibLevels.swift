import Foundation

// MARK: - Hamlib-unit levels (kenwood_set_level and model overrides)
//
// Ported from Hamlib 49d0aeb, only where Hamlib sends a frame for the model
// (captured with hamlib-set-matrix.py):
// - VOXDELAY `VDnnnn`: tenths 0-30 -> ms; read back as ms / 100
//   (kenwood.c set/get). TS-2000, TS-480SAT/HX, TS-590S/SG, TS-990S,
//   SDR-Console and TX-500.
// - METER `RMn`: SWR 1, COMP 2, ALC 3 (ts2000.c, ts480.c); TS-2000, TS-480
//   and SDR-Console. Hamlib refuses METER on the TS-590, TS-990S, TS-450S,
//   TS-690S and TX-500, so it is not offered there.
// - USB_AF: TS-590S `EX065` / TS-590SG `EX072` one-digit menu,
//   round((v + 0.045) * 9) (ts590.c); TS-890S `EX00708 nnn` in 0.01 steps
//   (ts890s.c).
// - USB_AF_INPUT: the same encodings through TS-590S `EX064`, TS-590SG `EX071`
//   and TS-890S `EX00706` (ts590.c, ts890s.c).
// - IF `ZZIT%+05d` in Hz on PowerSDR and Thetis (flex6xxx.c).
// - PiHPSDR reads VOXDELAY, BKINDL and METER but cannot set them.
// - SLOPE_LOW/HIGH: per-model slope tables, see KenwoodProtocol+Slope.swift.
//   Hamlib refuses them on the TS-570 and TS-850, so they are not offered.

extension KenwoodProtocol: SupportsHamlibLevels {

    private static func levels(for model: String) -> Set<HamlibLevel> {
        var levels: Set<HamlibLevel> = []
        let voxDelayModels = ["Kenwood TS-2000", "Kenwood TS-480SAT", "Kenwood TS-480HX", "Kenwood TS-590S",
                              "Kenwood TS-590SG", "Kenwood TS-990S", "FlexRadio SDR-Console", "Lab599 TX-500"]
        if voxDelayModels.contains(model) { levels.insert(.voxDelay) }
        // SDR-Console shares TS2000_LEVEL_SET, BKIN_DLYMS included (ts2000.c:45).
        if ["Kenwood TS-2000", "Kenwood TS-480SAT", "Kenwood TS-480HX", "Kenwood TS-590S", "Kenwood TS-590SG",
            "FlexRadio SDR-Console"].contains(model) {
            levels.insert(.breakInDelayMilliseconds)
        }
        if ["Kenwood TS-2000", "Kenwood TS-480SAT", "Kenwood TS-480HX", "FlexRadio SDR-Console"].contains(model) {
            levels.insert(.meter)
        }
        if ["Kenwood TS-590S", "Kenwood TS-590SG", "Kenwood TS-890S"].contains(model) { levels.formUnion([.usbAF, .usbAFInput]) }
        if ["FlexRadio PowerSDR", "FlexRadio Thetis"].contains(model) { levels.insert(.ifShift) }
        if let profile = slopeProfile(for: model) {
            levels.insert(.slopeLow)
            // The Flex 6000 range (1000-5000) never meets the raw 0-20
            // fallback, so Hamlib refuses every SLOPE_HIGH write there.
            if profile.high != nil || (profile.highRange?.lowerBound ?? 0) <= 20 { levels.insert(.slopeHigh) }
        }
        return levels
    }

    public func readableHamlibLevels(model: String) -> Set<HamlibLevel> {
        // A Flex 6000 SLOPE_HIGH read is a raw index that Hamlib returns.
        var levels = Self.levels(for: model)
        if Self.slopeProfile(for: model) != nil { levels.insert(.slopeHigh) }
        // pihpsdr_get_level reads VD, SD and RM; pihpsdr_set_level refuses
        // them (pihpsdr.c:948, 1036-1290).
        if model == Self.piHPSDR { levels.formUnion([.voxDelay, .breakInDelay, .meter]) }
        return levels
    }

    private static let piHPSDR = "FlexRadio PiHPSDR"
    public func writableHamlibLevels(model: String) -> Set<HamlibLevel> { Self.levels(for: model) }

    /// Hamlib meter_level_e -> RM selector.
    private static let meterSelectors: [Int: Int] = [1: 1, 2: 2, 4: 3]

    public func setHamlibLevel(_ level: HamlibLevel, value: Double, model: String) async throws {
        try await withCATTransaction {
            guard Self.levels(for: model).contains(level) else {
                throw RigError.unsupportedOperation("\(level.rawValue) is not mapped for \(model)")
            }
            guard value.isFinite, (-1_000_000_000...1_000_000_000).contains(value) else {
                throw RigError.invalidParameter("Level must be finite and representable")
            }
            let integer = Int(value.rounded())
            if level == .slopeLow || level == .slopeHigh, let profile = Self.slopeProfile(for: model) {
                try await setSlope(level, hz: integer, profile: profile)
                return
            }
            switch level {
            case .voxDelay:
                guard (0...30).contains(integer) else { throw RigError.invalidParameter("VOXDELAY must be 0 ... 30") }
                try await sendSetCommand(String(format: "VD%04d", integer * 100))
            case .breakInDelayMilliseconds:
                guard value.isFinite, value == value.rounded(), (0...1000).contains(value) else {
                    throw RigError.invalidParameter("BKIN_DLYMS must be 0 ... 1000 ms")
                }
                try await sendSetCommand(String(format: "SD%04d", integer))
            case .meter:
                guard let selector = Self.meterSelectors[integer] else {
                    throw RigError.invalidParameter("Unsupported METER \(integer)")
                }
                try await sendSetCommand("RM\(selector)")
            case .usbAF, .usbAFInput:
                if model == "Kenwood TS-890S" {
                    let menu = level == .usbAF ? "EX00708" : "EX00706"
                    try await sendSetCommand(String(format: "\(menu) %03d", Int(value / 0.01 + 0.5)))
                } else {
                    let menu = Self.ts590USBMenu(level, model: model)
                    let step = Int(((value + 0.045) * 9).rounded())
                    try await sendSetCommand(String(format: "EX%03d0000%d", menu, step))
                }
            case .ifShift:
                guard (-9999...9999).contains(integer) else { throw RigError.invalidParameter("IF out of range") }
                try await sendSetCommand(String(format: "ZZIT%+05d", integer))
            default:
                throw RigError.unsupportedOperation("\(level.rawValue) is not mapped for \(model)")
            }
        }
    }

    public func hamlibLevel(_ level: HamlibLevel, model: String) async throws -> Double {
        try await withCATTransaction {
            guard readableHamlibLevels(model: model).contains(level) else {
                throw RigError.unsupportedOperation("\(level.rawValue) is not mapped for \(model)")
            }
            if level == .slopeLow || level == .slopeHigh, let profile = Self.slopeProfile(for: model) {
                return try await slope(level, profile: profile)
            }
            if model == Self.piHPSDR {
                // VD and SD as nnnn / 100; RM as nnnnn / 10000 (pihpsdr.c).
                switch level {
                case .voxDelay: return Double(try await readHamlibNumber("VD", digits: 4) / 100)
                case .breakInDelay: return Double(try await readHamlibNumber("SD", digits: 4) / 100)
                default: return Double(try await readHamlibNumber("RM", digits: 5) / 10000)
                }
            }
            switch level {
            case .voxDelay:
                return Double(try await readHamlibNumber("VD", digits: 4) / 100)
            case .breakInDelayMilliseconds:
                let value = try await readHamlibNumber("SD", digits: 4)
                guard (0...1000).contains(value) else { throw RigError.invalidResponse }
                return Double(value)
            case .meter:
                try await sendCommand("RM")
                let reply = try await receiveResponse()
                guard reply.hasPrefix("RM"), reply.count >= 3, let selector = Array(reply)[2].wholeNumberValue else {
                    throw RigError.invalidResponse
                }
                // ts2000_get_level: an unknown selector reads as RIG_METER_NONE.
                return Double(Self.meterSelectors.first { $0.value == selector }?.key ?? 0)
            case .usbAF, .usbAFInput:
                if model == "Kenwood TS-890S" {
                    let menu = level == .usbAF ? "EX00708" : "EX00706"
                    try await sendCommand(menu)
                    let reply = try await receiveResponse()
                    guard reply.hasPrefix(menu + " "), let raw = Int(reply.dropFirst(8)) else {
                        throw RigError.invalidResponse
                    }
                    return Double(raw) * 0.01
                }
                let menu = String(format: "EX%03d0000", Self.ts590USBMenu(level, model: model))
                try await sendCommand(menu)
                let reply = try await receiveResponse()
                guard reply.hasPrefix(menu), reply.count == menu.count + 1,
                      let step = reply.last?.wholeNumberValue else { throw RigError.invalidResponse }
                return step == 9 ? 1.0 : Double(step) / 10
            case .ifShift:
                try await sendCommand("ZZIT")
                let reply = try await receiveResponse()
                guard reply.hasPrefix("ZZIT"), reply.count == 9, let hz = Int(reply.dropFirst(4)) else {
                    throw RigError.invalidResponse
                }
                return Double(hz)
            default:
                throw RigError.unsupportedOperation("\(level.rawValue) is not mapped for \(model)")
            }
        }
    }

    /// EX menu numbers for the USB audio output and input levels (ts590.c).
    private static func ts590USBMenu(_ level: HamlibLevel, model: String) -> Int {
        let isSG = model == "Kenwood TS-590SG"
        if level == .usbAF { return isSG ? 72 : 65 }
        return isSG ? 71 : 64
    }

    private func readHamlibNumber(_ query: String, digits: Int) async throws -> Int {
        try await sendCommand(query)
        let reply = try await receiveResponse()
        let tail = reply.dropFirst(query.count)
        guard reply.hasPrefix(query), tail.count == digits, let value = Int(tail) else {
            throw RigError.invalidResponse
        }
        return value
    }
}
