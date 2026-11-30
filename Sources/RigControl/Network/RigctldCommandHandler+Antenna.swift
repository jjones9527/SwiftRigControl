import Foundation

extension RigctldCommandHandler {
    func getAntennaResponse(command: RigctldCommand) async throws -> RigctldResponse {
        // Hamlib's get_ant returns four fields:
        //   <AntCurr> <Option> <AntTx> <AntRx>
        // Mapped Icom models expose RX options. Kenwood reports unknown
        // separate routes; other adapters retain their existing fallback.
        if let icom = await rigController.rawProtocol as? IcomCIVProtocol,
           icom.hasRXAntennaOption {
            let routing = try await rigController.icomAntennaRoutingWithRXOption()
            let line = "\(routing.index)\n\(routing.option)\n\(routing.index)\n\(Int(routing.option) + 1)"
            return RigctldResponse(value: line, command: command)
        }
        if let yaesu = await rigController.rawProtocol as? YaesuCATProtocol,
           yaesu.receiverSettingsModel == .ftdx3000 || yaesu.receiverSettingsModel == .ft2000 {
            let routing = try await rigController.yaesuAntennaRouting()
            return RigctldResponse(value: "ANT\(routing.current)\n0\nANT\(routing.tx)\nANT\(routing.rx)", command: command)
        }
        let ant = try await rigController.antenna()
        if await rigController.rawProtocol is KenwoodProtocol {
            // kenwood_get_ant sets only ant_curr; rig_get_ant initializes
            // the other routes to UNKNOWN. rig_sprintf_ant names ANTn.
            return RigctldResponse(value: "ANT\(ant)\n0\nANT_UNKNOWN\nANT_UNKNOWN", command: command)
        }
        if await rigController.rawProtocol is YaesuCATProtocol {
            // Hamlib newcat.c:4090 mirrors the selection, not menu routing.
            return RigctldResponse(value: "ANT\(ant)\n0\nANT\(ant)\nANT\(ant)", command: command)
        }
        let line = "\(ant)\n0\n\(ant)\n\(ant)"
        return RigctldResponse(value: line, command: command)
    }
}
