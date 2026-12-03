import Foundation

// MARK: - Function toggles (Hamlib thd72/thd74/thd75 set_func, get_func)
//
// Hamlib 49d0aeb: TONE and TSQL are flags in the FO record of the current
// band — thd72_set_freq_item items 22/24 on the TH-D72, tone_enabled and
// ctcss_enabled on the TH-D74/D75 (thd74_set_func). The TH-D75 adds VOX
// as `VX n`, echoed back (thd75_set_func, thd75_get_func).

extension THD72Protocol: SupportsFunctions {

    private var functionLayout: KenwoodFOLayout { family == .thd72 ? .thd72 : .thd74 }

    /// Sets TONE, TSQL or (TH-D75) VOX on the current band.
    /// - Parameters:
    ///   - function: `.ctcssTone`, `.ctcssSquelch` or `.vox`.
    ///   - enabled: Whether to turn it on.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   rejection, malformed-response or transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        try await withCATTransaction {
            if function == .vox, capabilities.supportedFunctions.contains(.vox) {
                let command = enabled ? "VX 1" : "VX 0"
                try await sendCommand(command)
                guard try await receiveResponse() == command else { throw RigError.commandFailed("VX rejected") }
                return
            }
            guard let flag = functionLayout.flagIndex(for: function) else {
                throw RigError.unsupportedOperation("\(function.rawValue) is not a TH-D7x function")
            }
            try await sendCommand("FO \(selectedBand == .b ? 1 : 0)")
            var fields = try functionLayout.parse(try await receiveResponse(), vfo: selectedBand)
            fields[flag] = enabled ? "1" : "0"
            let command = "FO " + fields.joined(separator: ",")
            try await sendCommand(command)
            guard try await receiveResponse() == command else { throw RigError.commandFailed("FO update rejected or mismatched") }
        }
    }

    /// Reads TONE, TSQL or (TH-D75) VOX on the current band.
    /// - Parameter function: `.ctcssTone`, `.ctcssSquelch` or `.vox`.
    /// - Returns: Whether the function is on.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   malformed-response or transport error.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        try await withCATTransaction {
            if function == .vox, capabilities.supportedFunctions.contains(.vox) {
                try await sendCommand("VX")
                switch try await receiveResponse() {
                case "VX 0": return false
                case "VX 1": return true
                default: throw RigError.invalidResponse
                }
            }
            guard let flag = functionLayout.flagIndex(for: function) else {
                throw RigError.unsupportedOperation("\(function.rawValue) is not a TH-D7x function")
            }
            try await sendCommand("FO \(selectedBand == .b ? 1 : 0)")
            return try functionLayout.parse(try await receiveResponse(), vfo: selectedBand)[flag] == "1"
        }
    }
}
