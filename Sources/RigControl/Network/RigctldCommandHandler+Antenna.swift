import Foundation

extension RigctldCommandHandler {
    private func antennaTarget(_ name: String?) throws -> VFO? {
        switch name {
        case nil, "VFOcurr", "currVFO": return nil
        case "VFOA", "Main": return .main
        case "VFOB", "Sub": return .sub
        default: throw RigError.unsupportedOperation("Antenna receiver alias is not mapped")
        }
    }

    /// Hamlib c615128f2 checks the antenna number before the rig sees it:
    /// `parse_antenna_number` (rigctl_parse.c:218@c615128f2) accepts
    /// 1...RIGCTL_ANT_MAX (32, the bits of `ant_t`) for `set_ant` (:5665)
    /// and 0...32 for `get_ant` (:5687), and answers -RIG_EINVAL otherwise,
    /// even on a rig with no antenna switching.
    static let maxAntennaNumber = 32

    func setAntennaResponse(antenna: Int, option: Int?, vfo: String?, command: RigctldCommand) async throws -> RigctldResponse {
        guard (1...Self.maxAntennaNumber).contains(antenna) else { return .error(.invalidParam, command: command) }
        let target = try antennaTarget(vfo)
        if let target {
            guard option == nil || option == 0 else { return .error(.notSupported, command: command) }
            try await rigController.selectAntenna(antenna, vfo: target)
        } else if let option, let icom = await rigController.rawProtocol as? IcomCIVProtocol,
                  icom.hasRXAntennaOption {
            guard (0...1).contains(option) else { throw RigError.invalidParameter("Antenna option must be 0 or 1") }
            try await rigController.selectIcomAntennaWithRXOption(antenna, rxOption: UInt8(option))
        } else {
            guard option == nil || option == 0 else { return .error(.notSupported, command: command) }
            if await rigController.rawProtocol is YaesuCATProtocol {
                try await rigController.selectCurrentYaesuAntenna(antenna)
            } else { try await rigController.selectAntenna(antenna) }
        }
        return .ok(command: command)
    }

    func getAntennaResponse(antenna: Int, vfo: String?, command: RigctldCommand) async throws -> RigctldResponse {
        guard (0...Self.maxAntennaNumber).contains(antenna) else { return .error(.invalidParam, command: command) }
        let target = try antennaTarget(vfo)
        // Non-current per-port option queries need model-specific menu paths.
        let caps = await rigController.capabilities
        // rig_get_ant answers -RIG_ENAVAIL for a backend without get_ant before
        // it looks at the antenna number (rig.c:7319-7322 at ba5c3640c). The
        // Icom and Kenwood HF models with one selectable antenna have none
        // (IC-7300, IC-9700, TS-450S ...); the IC-7100's two band-assigned
        // jacks are deliberately not selectable here (ROADMAP 5.10.4).
        let proto = await rigController.rawProtocol
        if caps.antennaCount <= 1, proto is IcomCIVProtocol || proto is KenwoodProtocol {
            throw RigError.unsupportedOperation("Antenna selection not supported by this radio")
        }
        guard (0...caps.antennaCount).contains(antenna) else { throw RigError.invalidParameter("Invalid antenna query") }
        if antenna != 0, caps.antennaCount > 2, let icom = proto as? IcomCIVProtocol {
            // icom_get_ant reads a named port only on the IC-785x and answers
            // -RIG_EINVAL on every other Icom with more than two
            // (icom.c:8891-8917 at ba5c3640c).
            guard icom.radioModel == .ic7850 || icom.radioModel == .ic7851 else {
                return .error(.invalidParam, command: command)
            }
            let option = try await rigController.icomAntennaOption(for: antenna)
            return RigctldResponse(value: "ANT\(antenna)\n\(option)\nANT_UNKNOWN\nANT_UNKNOWN", command: command)
        }
        if let target {
            return routingResponse(try await rigController.antennaRouting(vfo: target), command: command)
        }
        if await rigController.rawProtocol is YaesuPortableCAT {
            let ant = try await rigController.antenna()
            return RigctldResponse(value: "ANT\(ant)\n0\nANT_UNKNOWN\nANT_UNKNOWN", command: command)
        }
        if await rigController.rawProtocol is any SupportsAntennaRouting {
            let route: AntennaRouting
            if await rigController.rawProtocol is YaesuCATProtocol {
                route = try await rigController.currentYaesuAntennaRouting()
            } else { route = try await rigController.antennaRouting() }
            // FTDX-3000's bridge current points at its known transmit route.
            if let yaesu = await rigController.rawProtocol as? YaesuCATProtocol,
               yaesu.receiverSettingsModel == .ftdx3000 {
                return routingResponse(.init(selected: route.transmit ?? route.selected,
                                             transmit: route.transmit, receive: route.receive), command: command)
            }
            return routingResponse(route, command: command)
        }
        if let icom = await rigController.rawProtocol as? IcomCIVProtocol, icom.hasRXAntennaOption {
            let route = try await rigController.icomAntennaRoutingWithRXOption()
            return RigctldResponse(value: "ANT\(route.index)\n\(route.option)\nANT\(route.index)\nANT\(Int(route.option) + 1)", command: command)
        }
        let ant = try await rigController.antenna()
        if proto is KenwoodProtocol || proto is ElecraftProtocol || proto is YaesuPortableCAT || proto is THFamilyCAT {
            return RigctldResponse(value: "ANT\(ant)\n0\nANT_UNKNOWN\nANT_UNKNOWN", command: command)
        }
        return RigctldResponse(value: "ANT\(ant)\n0\nANT\(ant)\nANT\(ant)", command: command)
    }

    private func routingResponse(_ route: AntennaRouting, command: RigctldCommand) -> RigctldResponse {
        let tx = route.transmit.map { "ANT\($0)" } ?? "ANT_UNKNOWN"
        let rx = route.receive.map { "ANT\($0)" } ?? "ANT_UNKNOWN"
        return RigctldResponse(value: "ANT\(route.selected)\n0\n\(tx)\n\(rx)", command: command)
    }
}
