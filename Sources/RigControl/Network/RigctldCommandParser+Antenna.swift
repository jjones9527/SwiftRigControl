import Foundation

extension RigctldCommandParser {
    func parseAntennaCommand(_ name: String, args: [String]) throws -> RigctldCommand? {
        guard name == "set_ant" || name == "get_ant" else { return nil }
        var fields = args
        let names = ["VFOA", "VFOB", "Main", "Sub", "VFOcurr", "currVFO", "VFOC", "VFO", "MEM", "None"]
        let vfo: String?
        if let first = fields.first, names.contains(first) { vfo = fields.removeFirst() } else { vfo = nil }
        let setter = name == "set_ant"
        guard fields.count >= 1, fields.count <= (setter ? 2 : 1), let antenna = Int(fields[0]) else {
            throw ParseError.malformedCommand("Antenna command requires an index and optional setter option")
        }
        let option: Int?
        if fields.count == 2 {
            guard let parsed = Int(fields[1]) else { throw ParseError.invalidParameter("antenna option", value: fields[1]) }
            option = parsed
        } else { option = nil }
        if let vfo {
            return setter ? .setAntennaForVFO(vfo: vfo, antenna: antenna, option: option)
                : .getAntennaForVFO(vfo: vfo, antenna: antenna)
        }
        return setter ? .setAntenna(antenna: antenna, option: option) : .getAntenna(antenna: antenna)
    }
}
