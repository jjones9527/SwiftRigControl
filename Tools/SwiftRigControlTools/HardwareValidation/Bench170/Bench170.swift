import Foundation
import RigControl
import ValidationHelpers

/// Everything a subcommand needs: the options, the radio, the controller and
/// the wire trace.
@MainActor
final class Bench {
    let options: Options
    let radio: RadioDefinition
    let rig: RigController
    let wire: TracingTransport
    private(set) var failures = 0

    /// Set by SIGINT / SIGTERM; ``pause(_:)`` throws once it is set so the
    /// subcommand unwinds through its restore path.
    static var interrupted = false

    init(options: Options, radio: RadioDefinition, rig: RigController, wire: TracingTransport) {
        self.options = options
        self.radio = radio
        self.rig = rig
        self.wire = wire
    }

    func pass(_ message: String) { line("PASS", message) }
    func fail(_ message: String) { failures += 1; line("FAIL", message) }
    func record(_ message: String) { line("RECORD", message) }
    func note(_ message: String) { line("NOTE", message) }
    func check(_ ok: Bool, _ message: String) { ok ? pass(message) : fail(message) }

    private func line(_ tag: String, _ message: String) {
        print("\(TracingTransport.timestamp()) \(tag) \(message)")
    }

    /// Sleeps in short steps, throwing `CancellationError` on Ctrl-C.
    func pause(_ seconds: Double) async throws {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if Bench.interrupted { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(min(100, max(1, Int(end.timeIntervalSinceNow * 1000)))))
        }
        if Bench.interrupted { throw CancellationError() }
    }

    /// The Icom protocol actor, for the banked-memory reads.
    func icom() async -> IcomCIVProtocol? {
        await rig.rawProtocol as? IcomCIVProtocol
    }

    var isIcom: Bool { radio.manufacturer == .icom }
}

/// Short name of an error's case, e.g. `invalidResponse`.
func errorKind(_ error: any Error) -> String {
    if error is CancellationError { return "cancelled" }
    let text = String(describing: error)
    return String(text.prefix { $0 != "(" })
}

func isUnsupported(_ error: any Error) -> Bool {
    if case RigError.unsupportedOperation = error { return true }
    return false
}

func mhz(_ hz: UInt64) -> String { String(format: "%.6f MHz", Double(hz) / 1_000_000) }

@main
struct Bench170Main {
    @MainActor
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let options: Options
        do {
            options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
        } catch {
            print("\(error)\n\n\(usageText)")
            exit(2)
        }
        if options.has("--help") || options.has("-h") || options.subcommand.isEmpty {
            print(usageText)
            exit(options.subcommand.isEmpty && !options.has("--help") && !options.has("-h") ? 2 : 0)
        }
        guard let radioName = options.radioName, var radio = resolveRadio(radioName) else {
            print("FAIL --radio missing or unknown (\(options.radioName ?? "none")); see --help")
            exit(2)
        }
        // `--stop-bits 1`: the bench K2's USB adapter garbles 8-N-2 (v1.6.0
        // bench), as `RigctldEmulator -C stop_bits=1`.
        if let text = options.values["--stop-bits"] {
            guard let bits = Int(text), bits == 1 || bits == 2 else {
                print("FAIL --stop-bits must be 1 or 2")
                exit(2)
            }
            let d = radio.serialDefaults
            radio = radio.withSerialDefaults(.init(
                stopBits: bits, parity: d.parity,
                hardwareFlowControl: d.hardwareFlowControl,
                softwareFlowControl: d.softwareFlowControl))
        }

        // Gates that need no I/O come before any port is opened.
        do {
            try gate(options.subcommand, options: options, radio: radio)
        } catch {
            print("FAIL \(error)")
            exit(3)
        }

        let inner: any SerialTransport
        do {
            if let lan = options.lan {
                inner = try TracingTransport.icomLAN(for: radio, hostAndPort: lan)
            } else if let serial = options.serial {
                inner = TracingTransport.serialPort(for: radio, path: serial, baudRate: options.baud)
            } else {
                print("FAIL give --serial <PORT> or --lan <host[:port]>")
                exit(2)
            }
        } catch {
            print("FAIL cannot build the transport: \(error)")
            exit(2)
        }
        let wire = TracingTransport(wrapping: inner, tracing: !options.quiet)
        let rig: RigController
        do {
            rig = try RigController(radio: radio, transport: wire)
        } catch {
            print("FAIL \(error)")
            exit(2)
        }
        let bench = Bench(options: options, radio: radio, rig: rig, wire: wire)
        watchSignals()

        print("\(TracingTransport.timestamp()) INFO \(radio.fullName) via \(options.lan.map { "LAN \($0)" } ?? options.serial ?? "?"), subcommand \(options.subcommand)")
        do {
            try await rig.connect()
            print("\(TracingTransport.timestamp()) INFO connected")
            try await run(options.subcommand, bench)
        } catch {
            bench.fail("\(options.subcommand): \(error)")
        }
        // A subcommand may already have disconnected (scope --end disconnect).
        await rig.disconnect()
        print("\(TracingTransport.timestamp()) INFO disconnected; \(bench.failures == 0 ? "no failures" : "\(bench.failures) FAILED")")
        exit(bench.failures == 0 ? 0 : 1)
    }

    /// Refusals decided before the port is opened.
    @MainActor
    static func gate(_ subcommand: String, options: Options, radio: RadioDefinition) throws {
        switch subcommand {
        case "ptt-latency", "sat-tx":
            let value = ProcessInfo.processInfo.environment[ValidationHelpers.pttConfirmKey]
            guard ValidationHelpers.environmentNames(radio.model, in: value) else {
                throw BenchError.refused(
                    "\(subcommand) keys the transmitter; set \(ValidationHelpers.pttConfirmKey)=\(radio.model) (dummy load, 10 W or less, operator present)")
            }
            if subcommand == "sat-tx" { _ = try options.uplinkBand() }
        case "mem-import":
            guard options.has("--confirm-write") else {
                throw BenchError.refused("mem-import WRITES memory channels; add --confirm-write")
            }
            guard options.string("--in") != nil else { throw BenchError.usage("mem-import needs --in <file.json>") }
        case "mem-cross":
            guard options.has("--confirm-write") else {
                throw BenchError.refused("mem-cross WRITES one memory channel (and puts it back); add --confirm-write")
            }
            guard options.string("--channel") != nil, options.string("--band") != nil else {
                throw BenchError.usage("mem-cross needs --channel N --band vhf144|uhf430|shf1200")
            }
        case "mem-export":
            _ = try options.range("--channels")
        case "mem-read":
            guard options.string("--channel") != nil else { throw BenchError.usage("mem-read needs --channel N") }
        case "id", "ifshift", "refusals", "health", "listen", "scope", "doppler":
            break
        default:
            throw BenchError.usage("unknown subcommand \(subcommand); see --help")
        }
    }

    @MainActor
    static func run(_ subcommand: String, _ bench: Bench) async throws {
        switch subcommand {
        case "id": try await bench.identify()
        case "ifshift": try await bench.ifShift()
        case "refusals": try await bench.refusals()
        case "health": try await bench.health()
        case "mem-export": try await bench.memoryExport()
        case "mem-import": try await bench.memoryImport()
        case "mem-read": try await bench.memoryRead()
        case "mem-cross": try await bench.memoryCrossTone()
        case "listen": try await bench.listen()
        case "scope": try await bench.scope()
        case "doppler": try await bench.doppler()
        case "ptt-latency": try await bench.pttLatency()
        case "sat-tx": try await bench.satelliteTransmit()
        default: throw BenchError.usage("unknown subcommand \(subcommand)")
        }
    }

    /// Ctrl-C and SIGTERM set ``Bench/interrupted`` instead of killing the
    /// process, so an interrupted run still unkeys, restores and disconnects.
    @MainActor
    static func watchSignals() {
        for number in [SIGINT, SIGTERM] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated {
                    if Bench.interrupted { exit(130) }  // second Ctrl-C: give up
                    Bench.interrupted = true
                    print("\(TracingTransport.timestamp()) INFO interrupted; restoring and disconnecting (Ctrl-C again to abort)")
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    @MainActor static var signalSources: [any DispatchSourceSignal] = []
}
