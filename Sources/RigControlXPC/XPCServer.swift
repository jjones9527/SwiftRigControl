import Foundation
import RigControl

/// Server implementation for the RigControl XPC helper.
///
/// XPCServer receives XPC calls from sandboxed applications and controls
/// radios using the RigControl library. This runs in the privileged helper
/// which has access to serial ports.
///
/// - Important: Experimental and unsupported. The helper accepts any local
///   client (no code-signing check), installs with the deprecated
///   `SMJobBless`, and does not unkey the radio when a client disconnects
///   while transmitting. See `Documentation/XPC_HELPER_GUIDE.md`.
///
/// Isolated to `@MainActor` to satisfy Swift 6 strict concurrency, since XPC
/// callbacks dispatch on the main queue when the helper's run loop runs there.
@MainActor
public class XPCServer: NSObject, @preconcurrency RigControlXPCProtocol {
    /// The current rig controller instance
    private var rigController: RigController?

    /// Task for async operations
    private var currentTask: Task<Void, Never>?

    public override init() {
        super.init()
    }

    // MARK: - Connection Management

    public func connectToRadio(
        radioModel: String,
        serialPort: String,
        baudRate: NSNumber?,
        withReply reply: @escaping (NSError?) -> Void
    ) {
        currentTask = Task {
            do {
                // Map radio model string to RadioDefinition
                guard let radio = radioDefinitionFromString(radioModel) else {
                    reply(createError(.invalidRadioModel, message: "Unknown radio model: \(radioModel)"))
                    return
                }

                // Create controller
                let baud = baudRate?.intValue
                let controller = try RigController(
                    radio: radio,
                    connection: .serial(path: serialPort, baudRate: baud)
                )

                // Connect
                try await controller.connect()

                rigController = controller
                reply(nil)
            } catch {
                reply(error as NSError)
            }
        }
    }

    public func disconnect(withReply reply: @escaping () -> Void) {
        currentTask = Task {
            await rigController?.disconnect()
            rigController = nil
            reply()
        }
    }

    // MARK: - Frequency Control

    public func setFrequency(
        _ hz: UInt64,
        vfo: String,
        withReply reply: @escaping (NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(createError(.notConnected, message: "Radio not connected"))
                return
            }

            guard let vfoEnum = VFO(rawValue: vfo) else {
                reply(createError(.invalidVFO, message: "Invalid VFO: \(vfo)"))
                return
            }

            do {
                try await rig.setFrequency(hz, vfo: vfoEnum)
                reply(nil)
            } catch {
                reply(error as NSError)
            }
        }
    }

    public func getFrequency(
        vfo: String,
        withReply reply: @escaping (UInt64, NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(0, createError(.notConnected, message: "Radio not connected"))
                return
            }

            guard let vfoEnum = VFO(rawValue: vfo) else {
                reply(0, createError(.invalidVFO, message: "Invalid VFO: \(vfo)"))
                return
            }

            do {
                let freq = try await rig.frequency(vfo: vfoEnum)
                reply(freq, nil)
            } catch {
                reply(0, error as NSError)
            }
        }
    }

    // MARK: - Mode Control

    public func setMode(
        _ mode: String,
        vfo: String,
        withReply reply: @escaping (NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(createError(.notConnected, message: "Radio not connected"))
                return
            }

            guard let vfoEnum = VFO(rawValue: vfo) else {
                reply(createError(.invalidVFO, message: "Invalid VFO: \(vfo)"))
                return
            }

            guard let modeEnum = Mode(rawValue: mode) else {
                reply(createError(.invalidMode, message: "Invalid mode: \(mode)"))
                return
            }

            do {
                try await rig.setMode(modeEnum, vfo: vfoEnum)
                reply(nil)
            } catch {
                reply(error as NSError)
            }
        }
    }

    public func getMode(
        vfo: String,
        withReply reply: @escaping (String?, NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(nil, createError(.notConnected, message: "Radio not connected"))
                return
            }

            guard let vfoEnum = VFO(rawValue: vfo) else {
                reply(nil, createError(.invalidVFO, message: "Invalid VFO: \(vfo)"))
                return
            }

            do {
                let mode = try await rig.mode(vfo: vfoEnum)
                reply(mode.rawValue, nil)
            } catch {
                reply(nil, error as NSError)
            }
        }
    }

    // MARK: - PTT Control

    public func setPTT(
        _ enabled: Bool,
        withReply reply: @escaping (NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(createError(.notConnected, message: "Radio not connected"))
                return
            }

            do {
                try await rig.setPTT(enabled)
                reply(nil)
            } catch {
                reply(error as NSError)
            }
        }
    }

    public func getPTT(
        withReply reply: @escaping (Bool, NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(false, createError(.notConnected, message: "Radio not connected"))
                return
            }

            do {
                let enabled = try await rig.isPTTEnabled()
                reply(enabled, nil)
            } catch {
                reply(false, error as NSError)
            }
        }
    }

    // MARK: - VFO Control

    public func selectVFO(
        _ vfo: String,
        withReply reply: @escaping (NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(createError(.notConnected, message: "Radio not connected"))
                return
            }

            guard let vfoEnum = VFO(rawValue: vfo) else {
                reply(createError(.invalidVFO, message: "Invalid VFO: \(vfo)"))
                return
            }

            do {
                try await rig.selectVFO(vfoEnum)
                reply(nil)
            } catch {
                reply(error as NSError)
            }
        }
    }

    // MARK: - Power Control

    public func setPower(
        _ watts: Int,
        withReply reply: @escaping (NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(createError(.notConnected, message: "Radio not connected"))
                return
            }

            do {
                try await rig.setPower(watts)
                reply(nil)
            } catch {
                reply(error as NSError)
            }
        }
    }

    public func getPower(
        withReply reply: @escaping (Int, NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(0, createError(.notConnected, message: "Radio not connected"))
                return
            }

            do {
                let watts = try await rig.power()
                reply(watts, nil)
            } catch {
                reply(0, error as NSError)
            }
        }
    }

    // MARK: - Split Operation

    public func setSplit(
        _ enabled: Bool,
        withReply reply: @escaping (NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(createError(.notConnected, message: "Radio not connected"))
                return
            }

            do {
                try await rig.setSplit(enabled)
                reply(nil)
            } catch {
                reply(error as NSError)
            }
        }
    }

    public func getSplit(
        withReply reply: @escaping (Bool, NSError?) -> Void
    ) {
        currentTask = Task {
            guard let rig = rigController else {
                reply(false, createError(.notConnected, message: "Radio not connected"))
                return
            }

            do {
                let enabled = try await rig.isSplitEnabled()
                reply(enabled, nil)
            } catch {
                reply(false, error as NSError)
            }
        }
    }

    // MARK: - Radio Information

    public func getCapabilities(
        withReply reply: @escaping ([String: Any]?, NSError?) -> Void
    ) {
        Task {
            guard let rig = rigController else {
                reply(nil, createError(.notConnected, message: "Radio not connected"))
                return
            }

            let caps = await rig.capabilities
            let dict: [String: Any] = [
                "hasVFOB": caps.hasVFOB,
                "hasSplit": caps.hasSplit,
                "powerControl": caps.powerControl,
                "maxPower": caps.maxPower,
                "hasDualReceiver": caps.hasDualReceiver,
                "hasATU": caps.hasATU
            ]

            reply(dict, nil)
        }
    }

    public func getRadioName(
        withReply reply: @escaping (String?, NSError?) -> Void
    ) {
        Task {
            guard let rig = rigController else {
                reply(nil, createError(.notConnected, message: "Radio not connected"))
                return
            }

            reply(await rig.radioName, nil)
        }
    }

    public func isConnected(
        withReply reply: @escaping (Bool) -> Void
    ) {
        Task {
            reply(await rigController?.isConnected ?? false)
        }
    }

    // MARK: - Private Methods

    private func createError(_ code: XPCConstants.ErrorCode, message: String) -> NSError {
        return NSError(
            domain: XPCConstants.errorDomain,
            code: code.rawValue,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }

    private func radioDefinitionFromString(_ model: String) -> RadioDefinition? {
        switch model.uppercased() {
        // Icom
        case "IC-9700", "IC9700", "9700":
            return RadioDefinition.Icom.ic9700()
        case "IC-7610", "IC7610", "7610":
            return RadioDefinition.Icom.ic7610()
        case "IC-7300", "IC7300", "7300":
            return RadioDefinition.Icom.ic7300()
        case "IC-7600", "IC7600", "7600":
            return RadioDefinition.Icom.ic7600()
        case "IC-7100", "IC7100", "7100":
            return RadioDefinition.Icom.ic7100()
        case "IC-705", "IC705", "705":
            return RadioDefinition.Icom.ic705()

        // Elecraft
        case "K2":
            return RadioDefinition.Elecraft.k2
        case "K3":
            return RadioDefinition.Elecraft.k3
        case "K3S":
            return RadioDefinition.Elecraft.k3S
        case "K4":
            return RadioDefinition.Elecraft.k4
        case "KX2":
            return RadioDefinition.Elecraft.kx2
        case "KX3":
            return RadioDefinition.Elecraft.kx3

        // Yaesu
        case "FTDX-10", "FTDX10", "FTDX 10":
            return RadioDefinition.Yaesu.ftdx10
        case "FT-991A", "FT991A", "991A":
            return RadioDefinition.Yaesu.ft991A
        case "FT-710", "FT710":
            return RadioDefinition.Yaesu.ft710
        case "FT-891", "FT891":
            return RadioDefinition.Yaesu.ft891
        case "FT-817", "FT817":
            return RadioDefinition.Yaesu.ft817
        case "FTDX-101D", "FTDX101D":
            return RadioDefinition.Yaesu.ftdx101D

        // Kenwood
        case "TS-890S", "TS890S":
            return RadioDefinition.Kenwood.ts890S
        case "TS-990S", "TS990S":
            return RadioDefinition.Kenwood.ts990S
        case "TS-590SG", "TS590SG":
            return RadioDefinition.Kenwood.ts590SG
        // TM-D710 / TM-V71 removed in v1.1.0 — KenwoodProtocol is
        // wire-incompatible with these mobiles. See v1.2 roadmap.
        case "TS-480SAT", "TS480SAT":
            return RadioDefinition.Kenwood.ts480SAT
        case "TS-2000", "TS2000":
            return RadioDefinition.Kenwood.ts2000

        default:
            return nil
        }
    }
}
