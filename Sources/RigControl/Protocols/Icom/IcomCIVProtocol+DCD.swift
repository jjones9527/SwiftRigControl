import Foundation

extension IcomCIVProtocol: SupportsDCD {
    // Hamlib 49d0aeb model get_dcd registrations, icom.c:5578-5610.
    // Original ID-52 is independently verified by Icom's CI-V guide, page 4.
    private static let dcdModels: Set<IcomRadioModel> = [
        .xieguG90, .xieguX6100, .xieguX6200, .id52,
        .ic7600, .ic7760, .ic7610, .ic7300, .ic7300mk2, .ic7851, .ic7850, .ic7800, .ic756proIII, .ic756proII, .ic756pro, .ic756, .ic746pro, .ic746, .ic7700, .ic7410, .ic7400, .ic7200, .ic718, .ic706mkiig, .ic7100, .ic9700, .ic905, .ic9100, .ic705, .ic703, .ic910h, .ic2730, .ic7000, .id5100, .id4100, .id31, .id51, .id52Plus, .icr8600, .icr75, .icr30, .icr9500, .icr6, .icr20, .icr7100, .icf8101, .id1, .icrx7
    ]

    /// Whether this model has a registered CI-V squelch-status query.
    public var supportsDCD: Bool { Self.dcdModels.contains(radioModel) }

    /// Reads CI-V 15 01 carrier/squelch status for the selected receiver.
    /// - Parameter vfo: Receiver selection, using this model's VFO routing.
    /// - Returns: True for an exact 01 squelch-open status byte.
    /// - Throws: Unsupported, rejected, malformed-response or transport errors.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            guard supportsDCD else { throw RigError.unsupportedOperation("DCD is not mapped for this Icom model") }
            // Receiver B is reachable without a select when it already is
            // the selected VFO: Hamlib's `rig_get_dcd` calls the backend
            // with no `set_vfo` for `RIG_VFO_CURR` or the current VFO
            // (`rig.c:5034-5038` at `ba5c3640c`) and `icom_get_dcd` sends a
            // bare `15 01`. Same rule as `requireReachableReceiver` in
            // IcomCIVProtocol+ReceiverSettings.
            let selects = capabilities.requiresVFOSelection && vfoSelectCommand(vfo) != nil
            if !selects, vfo == .b || vfo == .sub, !selectsSameVFO(vfo, currentVFO) {
                throw RigError.unsupportedOperation("DCD cannot target receiver B on this model")
            }
            // Select, read, select the current VFO again (IcomCIVProtocol+VFORestore).
            return try await withVFOSelected(vfo) {
                try await sendFrame(CIVFrame(to: civAddress, command: [0x15, 0x01], data: []))
                let reply = try await receiveFrame()
                guard reply.command == [0x15, 0x01], reply.data.count == 1,
                      reply.data[0] <= 1 else { throw RigError.invalidResponse }
                return reply.data[0] == 1
            }
        }
    }
}
