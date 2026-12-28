import Foundation

/// RigctldEmulator's command line.
///
/// Any argument it doesn't recognise is refused before a port is opened, as
/// Hamlib's `rigctld` refuses an unknown option (`short_usage(stderr);
/// exit(1);`, `tests/rigctld.c:685-688` at ba5c3640c). Through 2026-12-27
/// unknown arguments were skipped: `--stop-bits 1` (Bench170's spelling) was
/// ignored and the bench K2 ran at 8-N-2, garbling every reply on its
/// adapter. `--stop-bits N` is now accepted as an alias of `-C stop_bits=N`.
struct EmulatorOptions {
    var port: UInt16 = 4532
    var serialPort: String?
    var baudRate: UInt32 = 19200
    var radioModel = "IC-7600"
    var vfoMode = false
    var allowsRawCommands = false
    var icomLANHost: String?
    var autoReconnect = false
    var stopBitsOverride: Int?
    var trace = false
    var showHelp = false

    /// A command-line mistake, printed with a pointer to `-h`.
    struct UsageError: Error, CustomStringConvertible {
        let description: String
    }

    static func parse(_ arguments: [String]) throws -> EmulatorOptions {
        var o = EmulatorOptions()
        var i = 0
        func value(for option: String) throws -> String {
            guard i + 1 < arguments.count else { throw UsageError(description: "\(option) needs a value") }
            i += 1
            return arguments[i]
        }
        while i < arguments.count {
            let option = arguments[i]
            switch option {
            case "-p", "--port":
                let text = try value(for: option)
                guard let p = UInt16(text), p > 0 else { throw UsageError(description: "bad \(option) \(text)") }
                o.port = p
            case "-s", "--serial":
                o.serialPort = try value(for: option)
            case "-b", "--baud":
                let text = try value(for: option)
                guard let b = UInt32(text), b > 0 else { throw UsageError(description: "bad \(option) \(text)") }
                o.baudRate = b
            case "-r", "--radio":
                o.radioModel = try value(for: option)
            case "-l", "--icom-lan":
                o.icomLANHost = try value(for: option)
            case "--auto-reconnect":
                // IcomLANConfiguration.autoReconnect: re-establish a lost
                // LAN session in the background (bench check for review I5).
                o.autoReconnect = true
            case "-C", "--set-conf":
                // Hamlib rigctld syntax, `-C stop_bits=1`. Only stop_bits is
                // supported: some USB-serial adapters garble the K2's 8-N-2.
                for setting in try value(for: option).split(separator: ",") {
                    let pair = setting.split(separator: "=", maxSplits: 1).map(String.init)
                    guard pair.count == 2, pair[0] == "stop_bits" else {
                        throw UsageError(description: "unsupported -C setting '\(setting)'; only stop_bits=1|2 is supported")
                    }
                    o.stopBitsOverride = try stopBits(pair[1], option: "-C stop_bits")
                }
            case "--stop-bits":
                // Bench170's spelling of `-C stop_bits=N`.
                o.stopBitsOverride = try stopBits(try value(for: option), option: option)
            case "-o", "--vfo":
                // Like rigctld -o: clients send a VFO with each command.
                o.vfoMode = true
            case "--trace":
                // Print every byte written and read (TracingTransport, stderr).
                o.trace = true
            case "--allow-raw":
                // Serve w / W (raw CAT bytes); off by default in the library.
                o.allowsRawCommands = true
            case "-h", "--help":
                o.showHelp = true
            default:
                throw UsageError(description: option.hasPrefix("-")
                                 ? "unknown option \(option)" : "unexpected argument \(option)")
            }
            i += 1
        }
        return o
    }

    private static func stopBits(_ text: String, option: String) throws -> Int {
        guard let bits = Int(text), bits == 1 || bits == 2 else {
            throw UsageError(description: "\(option) must be 1 or 2, not '\(text)'")
        }
        return bits
    }
}
