import Foundation

// `\set_parm` / `\get_parm` (rigctl_parse.c:4584-4850). Arguments are the
// Hamlib parameter name and value; integer parameters are read with
// `sscanf("%d")`, float ones (BACKLIGHT, KEYLIGHT) print with `%f`, and
// KEYERTYPE uses the names STRAIGHT, BUG and PADDLE.

extension RigctldCommandHandler {

    private static let keyerNames = ["STRAIGHT", "BUG", "PADDLE"]

    /// `has_get_parm` and `has_set_parm` for `dump_state`.
    func hamlibParameterMasks() async -> (get: UInt64, set: UInt64) {
        let get = await rigController.readableParameters.reduce(0) { $0 | $1.hamlibMaskBit }
        let set = await rigController.writableParameters.reduce(0) { $0 | $1.hamlibMaskBit }
        return (get, set)
    }

    func setParm(name: String, value: String, command: RigctldCommand) async throws -> RigctldResponse {
        if name == "?" {
            return RigctldResponse(value: await rigController.writableParameters.map(\.rawValue).sorted().joined(separator: " "), command: command)
        }
        guard let parm = HamlibParameter(rawValue: name.uppercased()) else {
            return .error(.invalidParam, command: command)
        }
        let number: Double
        if parm == .keyerType {
            guard let index = Self.keyerNames.firstIndex(of: value) else { return .error(.invalidParam, command: command) }
            number = Double(index)
        } else if parm.isFloatInHamlib {
            guard let parsed = RigctldDecimal.parseDouble(value) else { return .error(.invalidParam, command: command) }
            number = parsed
        } else {
            guard let parsed = Int(value) else { return .error(.invalidParam, command: command) }
            number = Double(parsed)
        }
        try await rigController.setParameter(parm, value: number)
        return .ok(command: command)
    }

    func getParm(name: String, command: RigctldCommand) async throws -> RigctldResponse {
        if name == "?" {
            return RigctldResponse(value: await rigController.readableParameters.map(\.rawValue).sorted().joined(separator: " "), command: command)
        }
        guard let parm = HamlibParameter(rawValue: name.uppercased()) else {
            return .error(.invalidParam, command: command)
        }
        let number = try await rigController.parameter(parm)
        if parm == .keyerType {
            let index = Int(number)
            return RigctldResponse(value: Self.keyerNames.indices.contains(index) ? Self.keyerNames[index] : "UNKNOWN", command: command)
        }
        return RigctldResponse(value: parm.isFloatInHamlib ? String(format: "%f", number) : String(Int(number)), command: command)
    }
}
