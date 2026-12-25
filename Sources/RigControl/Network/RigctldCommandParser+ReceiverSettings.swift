extension RigctldCommandParser {
    // Parse before the legacy VFO-stripping path so explicit receiver selection
    // survives all the way to the CAT transaction.
    func parseReceiverSetting(_ name: String, args original: [String]) throws -> RigctldCommand? {
        let writing = name.hasPrefix("set_")
        guard writing || name.hasPrefix("get_"),
              let setting = ReceiverSetting(rawValue: String(name.dropFirst(4))) else { return nil }
        var args = original
        var vfo = VFO.a
        if let first = args.first, ["VFOA", "VFOB", "Main", "Sub", "currVFO"].contains(first) {
            switch args.removeFirst() {
            case "VFOB": vfo = .b
            case "Main": vfo = .main
            case "Sub": vfo = .sub
            default: break   // VFOA, or currVFO (RIG_VFO_CURR): the handler resolves it
            }
        }
        guard args.count == (writing ? 1 : 0) else {
            throw ParseError.invalidParameter(name, value: args.joined(separator: " "))
        }
        guard writing else { return .getReceiverSetting(setting, vfo: vfo) }
        let token = args[0]
        let value: Int
        if setting == .repeaterShift {
            switch token {
            case "None": value = 0
            case "-": value = -1
            case "+": value = 1
            default: throw ParseError.invalidParameter(name, value: token)
            }
        } else {
            guard let number = Int(token), number >= 0 else {
                throw ParseError.invalidParameter(name, value: token)
            }
            value = number
        }
        return .setReceiverSetting(setting, value: value, vfo: vfo)
    }
}
