import Foundation
import RigControl
import ValidationHelpers

/// Simple test tool for rigctld server
///
/// This tool starts a rigctld-compatible server on port 4532 and waits for connections.
/// You can test it with:
///   telnet localhost 4532
///   nc localhost 4532
///   rigctl -m 2 -r localhost:4532
@main
struct RigctldTest {
    static func main() async {
        // Line-buffered, so a log redirected to a file shows each line at once.
        setvbuf(stdout, nil, _IOLBF, 0)
        print("SwiftRigControl rigctld Server Test")
        print("=====================================\n")

        // Parse command line arguments
        let arguments = CommandLine.arguments
        var port: UInt16 = 4532
        var serialPort: String?
        var baudRate: UInt32 = 19200
        var radioModel: String = "IC-7600"
        var vfoMode = false
        var allowsRawCommands = false
        var icomLANHost: String?
        var autoReconnect = false
        var stopBitsOverride: Int?
        var trace = false

        var i = 1
        while i < arguments.count {
            switch arguments[i] {
            case "-p", "--port":
                if i + 1 < arguments.count, let p = UInt16(arguments[i + 1]) {
                    port = p
                    i += 1
                }
            case "-s", "--serial":
                if i + 1 < arguments.count {
                    serialPort = arguments[i + 1]
                    i += 1
                }
            case "-b", "--baud":
                if i + 1 < arguments.count, let b = UInt32(arguments[i + 1]) {
                    baudRate = b
                    i += 1
                }
            case "-r", "--radio":
                if i + 1 < arguments.count {
                    radioModel = arguments[i + 1]
                    i += 1
                }
            case "-l", "--icom-lan":
                if i + 1 < arguments.count {
                    icomLANHost = arguments[i + 1]
                    i += 1
                }
            case "--auto-reconnect":
                // IcomLANConfiguration.autoReconnect: re-establish a lost
                // LAN session in the background (bench check for review I5).
                autoReconnect = true
            case "-C", "--set-conf":
                // Hamlib rigctld syntax, `-C stop_bits=1`. Only stop_bits is
                // supported: some USB-serial adapters garble the K2's 8-N-2.
                guard i + 1 < arguments.count else { break }
                for setting in arguments[i + 1].split(separator: ",") {
                    let pair = setting.split(separator: "=", maxSplits: 1).map(String.init)
                    guard pair.count == 2, pair[0] == "stop_bits",
                          let bits = Int(pair[1]), bits == 1 || bits == 2 else {
                        print("Unsupported -C setting '\(setting)'; only stop_bits=1|2 is supported")
                        return
                    }
                    stopBitsOverride = bits
                }
                i += 1
            case "-o", "--vfo":
                // Like rigctld -o: clients send a VFO with each command.
                vfoMode = true
            case "--trace":
                // Print every byte written and read (TracingTransport, stderr).
                trace = true
            case "--allow-raw":
                // Serve w / W (raw CAT bytes); off by default in the library.
                allowsRawCommands = true
            case "-h", "--help":
                printUsage()
                return
            default:
                break
            }
            i += 1
        }

        // Determine radio type
        var radio: RadioDefinition
        let useDummy = radioModel.uppercased() == "DUMMY"
        switch radioModel.uppercased() {
        case "DUMMY":
            // In-memory DummyCATProtocol: lets Hamlib's own client
            // (`rigctl -m 2 -r localhost:4532`) exercise the bridge with
            // no radio attached.
            radio = RadioDefinition.dummy()
        case "IC-9700", "IC9700", "9700":
            radio = RadioDefinition.Icom.ic9700()
        case "IC-7610", "IC7610", "7610":
            radio = RadioDefinition.Icom.ic7610()
        case "IC-7300", "IC7300", "7300":
            radio = RadioDefinition.Icom.ic7300()
        case "IC-7600", "IC7600", "7600":
            radio = RadioDefinition.Icom.ic7600()
        case "IC-7100", "IC7100", "7100":
            radio = RadioDefinition.Icom.ic7100()
        case "IC-705", "IC705", "705":
            radio = RadioDefinition.Icom.ic705()
        case "IC-7300MK2", "IC7300MK2", "7300MK2":
            radio = RadioDefinition.Icom.ic7300MK2()
        case "IC-7760", "IC7760", "7760":
            radio = RadioDefinition.Icom.ic7760()
        case "IC-905", "IC905", "905":
            radio = RadioDefinition.Icom.ic905()
        case "ID-51", "ID51", "51":
            // ID-51A Plus through the DATA jack (9600 baud, address 86h):
            // v1.6.0 bench run sheet step 7.4 (`\dump_state` TX ranges).
            radio = RadioDefinition.Icom.id51()
        case "K2":
            // Serial only (4800 baud by default on the K2): bench run sheet
            // step 5, e.g. `G TUNE` (SW20, KIO2 rev E; keys the transmitter).
            radio = RadioDefinition.Elecraft.k2
        case "TH-D72A", "THD72A", "TH-D72", "THD72", "D72":
            // v1.7.0 bench run sheet steps 3.2, 4.1 and 7.3 (PC PORT on,
            // Menu 350).
            radio = RadioDefinition.Kenwood.thd72A
        default:
            // Refuse rather than fall back: an IC-7600 definition on another
            // radio's port sends the wrong CI-V address (and, through
            // v1.6.0 bench prep, `-r ID-51` silently became an IC-7600).
            print("Unknown radio model: \(radioModel). Run with -h for the supported names.")
            Foundation.exit(2)
        }

        if let stopBitsOverride {
            let d = radio.serialDefaults
            radio = radio.withSerialDefaults(.init(
                stopBits: stopBitsOverride, parity: d.parity,
                hardwareFlowControl: d.hardwareFlowControl,
                softwareFlowControl: d.softwareFlowControl))
        }

        print("Configuration:")
        print("  Radio:       \(radioModel)")
        print("  Port:        \(port)")
        if let icomLANHost {
            print("  Icom LAN:    \(icomLANHost)")
        } else if let serialPort = serialPort {
            print("  Serial Port: \(serialPort)")
            print("  Baud Rate:   \(baudRate)")
            print("  Stop Bits:   \(radio.serialDefaults.stopBits)")
        } else {
            print("  Mode:        Simulation (no serial port)")
        }
        print("")

        // Create rig controller
        let rig: RigController
        do {
            if let icomLANHost {
                // Credentials: ICOM_LAN_USER / ICOM_LAN_PASSWORD, so they stay
                // out of the process list. Only the six LAN-capable models work.
                let parts = icomLANHost.split(separator: ":", maxSplits: 1).map(String.init)
                let environment = ProcessInfo.processInfo.environment
                let configuration = try IcomLANConfiguration(
                    host: parts[0], controlPort: parts.count == 2 ? (UInt16(parts[1]) ?? 50001) : 50001,
                    username: environment["ICOM_LAN_USER"] ?? "",
                    password: environment["ICOM_LAN_PASSWORD"] ?? "",
                    autoReconnect: autoReconnect)
                let lanTransport = try IcomLANTransport(configuration: configuration, for: radio)
                rig = try RigController(
                    radio: radio,
                    transport: trace ? TracingTransport(wrapping: lanTransport) : lanTransport)
                watchLink(lanTransport)
                print("Connecting to radio over the LAN...")
                try await rig.connect()
                print("✓ Connected to radio")
                print("")
            } else if let serialPort = serialPort {
                if trace {
                    // Same configuration as `.serial(path:baudRate:)`, wrapped.
                    let port = TracingTransport.serialPort(for: radio, path: serialPort, baudRate: Int(baudRate))
                    rig = try RigController(radio: radio, transport: TracingTransport(wrapping: port))
                } else {
                    rig = try RigController(
                        radio: radio,
                        connection: .serial(path: serialPort, baudRate: Int(baudRate))
                    )
                }

                print("Connecting to radio...")
                do {
                    try await rig.connect()
                    print("✓ Connected to radio")

                    // Test basic communication. Skipped with --trace: this
                    // is an explicit VFO A read, which selects VFO A (`07 00`)
                    // and so moved a bench IC-7100 off VFO B before the
                    // current-VFO rows ran (2026-12-25). With --trace the tool
                    // sends nothing of its own.
                    if !trace, let freq = try? await rig.frequency(vfo: .a, cached: false) {
                        print("  Current frequency: \(Double(freq) / 1_000_000.0) MHz")
                    }
                    if !trace, let mode = try? await rig.mode(vfo: .a, cached: false) {
                        print("  Current mode: \(mode.rawValue)")
                    }
                    print("")
                } catch {
                    print("✗ Failed to connect: \(error)")
                    print("  Continuing in simulation mode...")
                    print("")
                }
            } else if useDummy {
                rig = try RigController(radio: radio, connection: .mock)
                try await rig.connect()
                print("✓ Connected to in-memory dummy radio")
                print("")
            } else {
                rig = try RigController(
                    radio: radio,
                    connection: .serial(path: "/dev/null", baudRate: 19200)
                )
            }
        } catch {
            print("✗ Failed to create rig controller: \(error)")
            Foundation.exit(1)
        }

        // Start rigctld server
        let server = RigControlServer(rigController: rig, vfoMode: vfoMode,
                                      allowsRawCommands: allowsRawCommands)

        do {
            try await server.start(port: port)
            print("✓ rigctld server started on port \(port)")
            print("")
            print("Test commands:")
            print("  telnet localhost \(port)")
            print("  nc localhost \(port)")
            print("  rigctl -m 2 -r localhost:\(port)")
            print("")
            print("Example rigctld commands:")
            print("  f              # Get frequency")
            print("  F 14230000     # Set frequency to 14.230 MHz")
            print("  m              # Get mode")
            print("  M USB 2400     # Set mode to USB")
            print("  \\dump_state    # Get radio capabilities")
            print("  q              # Quit")
            print("")
            print("Press Ctrl+C to stop server")
            print("")

            // Run until Ctrl-C or SIGTERM, then close the radio as rigctld
            // does. An Icom LAN session killed without its teardown keeps the
            // radio's session slot and token, and the radio refuses the next
            // connect (status error 0xFFFFFFFF) for tens of seconds (Hamlib
            // `network_session.c:2343-2347`); found on the 2026-12-09 bench.
            let signal = await shutdownSignal()
            print("\nReceived \(signal), closing the radio...")
            await server.stop()
            await rig.disconnect()
            print("✓ Disconnected")
            Foundation.exit(0)
        } catch {
            print("✗ Failed to start server: \(error)")
            // Close the radio properly even so: connect may have changed it
            // (the K2's AI mode is restored only by disconnect). The usual
            // cause is another bridge still holding the TCP port.
            await rig.disconnect()
            Foundation.exit(1)
        }
    }

    /// Prints each loss, recovery and background reconnect attempt of an Icom
    /// LAN session as it happens, with the local time.
    static func watchLink(_ transport: IcomLANTransport) {
        Task {
            let stamp = DateFormatter()
            stamp.dateFormat = "HH:mm:ss"
            var lastLoss: IcomLANError.LossReason?
            var printed = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let loss = await transport.lossReason
                if loss != lastLoss {
                    print("[\(stamp.string(from: Date()))] link: \(loss.map { "lost (\($0))" } ?? "healthy")")
                    lastLoss = loss
                }
                let attempts = await transport.reconnectAttempts
                if attempts.count < printed { printed = 0 }
                for attempt in attempts.dropFirst(printed) {
                    print("[\(stamp.string(from: attempt.started))] reconnect attempt (\(attempt.duration)): \(attempt.failure ?? "succeeded")")
                }
                printed = attempts.count
            }
        }
    }

    /// Waits for SIGINT or SIGTERM and returns its name. The default actions
    /// are ignored so the process can close the radio before exiting.
    static func shutdownSignal() async -> String {
        let (names, continuation) = AsyncStream<String>.makeStream()
        var sources: [DispatchSourceSignal] = []
        for (number, name) in [(SIGINT, "SIGINT"), (SIGTERM, "SIGTERM")] {
            Foundation.signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number)
            source.setEventHandler { continuation.yield(name) }
            source.resume()
            sources.append(source)
        }
        var iterator = names.makeAsyncIterator()
        let name = await iterator.next() ?? "SIGTERM"
        sources.forEach { $0.cancel() }
        return name
    }

    static func printUsage() {
        print("""
        Usage: RigctldTest [options]

        Options:
          -p, --port <port>        TCP port to listen on (default: 4532)
          -s, --serial <path>      Serial port path (e.g., /dev/cu.usbserial-0)
          -b, --baud <rate>        Baud rate (default: 19200)
          -l, --icom-lan <host[:port]>
                                   Connect over an Icom radio's network server instead of serial
                                   (IC-705, IC-7300MK2, IC-7610, IC-7760, IC-905, IC-9700).
                                   Credentials: ICOM_LAN_USER and ICOM_LAN_PASSWORD
          --auto-reconnect         With --icom-lan: re-establish a lost session in the background
          -C, --set-conf stop_bits=<1|2>
                                   Override the radio's serial stop bits, as rigctld -C
          -o, --vfo                VFO-argument mode, as rigctld -o
          --trace                  Print every byte on the wire to stderr (TX / RX, hex and ASCII)
          --allow-raw              Serve w / W raw CAT commands (rigctld always does; off by default here)
          -r, --radio <model>      Radio model (default: IC-7600)
                                   Supported: IC-9700, IC-7610, IC-7300, IC-7300MK2, IC-7600, IC-7100, IC-705, IC-7760, IC-905, ID-51, K2, DUMMY (in-memory)
          -h, --help               Show this help message

        Examples:
          # Run with simulated radio (no serial port)
          RigctldTest

          # Connect to IC-7600 on serial port
          RigctldTest -s /dev/cu.usbserial-0 -b 19200 -r IC-7600

          # K2 behind a USB-serial adapter that garbles 8-N-2
          RigctldTest -s /dev/cu.usbserial-14240 -b 4800 -r K2 -C stop_bits=1

          # Use custom port
          RigctldTest -p 4533
        """)
    }
}
