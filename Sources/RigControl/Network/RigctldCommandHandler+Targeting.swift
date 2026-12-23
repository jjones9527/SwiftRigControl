import Foundation

// MARK: - VFO targeting for rigctld requests
//
// Hamlib applies an untargeted command to the current VFO and, in VFO
// mode, a targeted one to the named VFO (rigctl_parse.c passes `vfo` to
// every non-ARG_NOVFO action). Through v1.4.1 the bridge discarded the
// token and always used VFO A for frequency and mode, so `V VFOB` then
// `F <hz>` retuned VFO A.
//
// Frequency and mode are targetable through the controller. Levels,
// functions, RIT/XIT and VFO operations act on the current VFO; an
// explicit other target is rejected rather than applied to the wrong
// VFO. Hamlib's core would temporarily switch VFOs there, which on Yaesu
// newcat would move the transmit VFO (`FT`), so it is not generalised.

extension RigctldCommandHandler {

    /// The VFO a request names, for the duration of its handling.
    @TaskLocal static var requestedVFO: VFO?

    /// Handles a parsed request, honouring its VFO token.
    ///
    /// ```swift
    /// let request = try RigctldRequest.parse("F VFOB 7074000", parser: RigctldCommandParser())
    /// let response = await handler.handle(request)   // tunes VFO B
    /// ```
    /// - Parameter request: The parsed request.
    /// - Returns: The response.
    public func handle(_ request: RigctldRequest) async -> RigctldResponse {
        let target: VFO?
        do {
            target = try Self.resolveToken(request.vfo)
        } catch {
            return .error(.invalidParam, command: request.command)
        }
        return await Self.$requestSeparator.withValue(request.separator) {
            await Self.$requestedVFO.withValue(target) {
                await handle(request.command)
            }
        }
    }

    /// The request's reply separator, for the few actions whose text
    /// depends on it (`get_modes`, rigctl_parse.c:3566 at 814b01163).
    @TaskLocal static var requestSeparator: Character = "\n"

    /// `currVFO`, `RX` and no token mean the current VFO (nil).
    static func resolveToken(_ token: String?) throws -> VFO? {
        switch token?.uppercased() {
        case nil, "CURRVFO", "VFO", "RX": return nil
        case "VFOA", "A": return .a
        case "VFOB", "B": return .b
        case "MAIN": return .main
        case "SUB": return .sub
        default: throw RigError.invalidParameter("Unsupported VFO target \(token ?? "")")
        }
    }

    /// The VFO frequency and mode commands act on: the request's target,
    /// else the last known selection without radio I/O, as Hamlib's
    /// backends use the cached current_vfo (`kenwood.c:2672`, 49d0aeb).
    /// Clients refresh it with `v`, which reads the radio.
    func targetVFO() async -> VFO {
        if let requested = Self.requestedVFO { return requested }
        return await rigController.lastSelectedVFO()
    }

    /// Rejects an explicit target other than the current VFO for commands
    /// that can only act on the current one.
    func requireCurrentVFOTarget() async throws {
        guard let requested = Self.requestedVFO else { return }
        let current = await rigController.lastSelectedVFO()
        guard requested.isSameReceiver(as: current) else {
            throw VFONotTargetable()
        }
    }
}

/// A request named a VFO the command cannot target (Hamlib RIG_ENTARGET).
struct VFONotTargetable: Error {}

extension VFO {
    /// A/Main and B/Sub name the same receiver on radios that use either.
    func isSameReceiver(as other: VFO) -> Bool {
        let first = (self == .a || self == .main)
        let second = (other == .a || other == .main)
        return first == second
    }
}
