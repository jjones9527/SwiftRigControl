import Foundation

// rigctld RFPOWER on the newcat radios other than the FTX-1.
//
// `newcat_set_level` (newcat.c:4174-4183 at 814b01163) writes
// `PC%03d` of `(int)((val.f / level_gran[RFPOWER].step.f) + 0.5f)`: the
// nearest step, computed in `float`. Until v1.6.0 the bridge truncated
// `fraction * maxPower` watts, so `L RFPOWER 0.505` sent PC050 where Hamlib
// sends PC051.
//
// The step is 1/maxPower watts here. That is Hamlib's step on the FT-450D
// (yaesu.c:73), FT-710, FT-891, FT-950, FT-991/A, FTDX-10, FTDX-101D,
// FTDX-1200 and FTDX-3000 (1/100) and the FTDX-101MP (1/200,
// ftdx101mp.c:121). Divergence, kept from v1.3.2: the FT-450, FT-2000,
// FTDX-5000 and FTDX-9000 caps use the generic 1/255 step
// (level_gran_yaesu.h:47), so Hamlib sends PC128 for 0.5. Their CAT manuals
// take PC in watts (005-100 or 005-200), and Hamlib's own newcat_power2mW
// treats them as 100 / 200 / 400 W (newcat.c:3555-3623).
//
// Reads are unchanged: `newcat_get_level` gives `atoi(PC) * step.f`
// (newcat.c:5767-5777), which prints with `%f` the same as watts / maxPower
// for a 1/100 or 1/200 step.

extension YaesuCATProtocol {

    /// The `PC` code `newcat_set_level` writes for `fraction`, over a step of
    /// 1/`maxPower`.
    static func newcatPowerCode(fraction: Double, maxPower: Int) -> Int {
        let step = Float(1) / Float(maxPower)
        return Int((Float(fraction) / step) + Float(0.5))
    }

    /// Sets newcat RFPOWER from a 0–1 fraction as `newcat_set_level` rounds
    /// it. Nil on radios without `PC` power control.
    ///
    /// - Returns: The watts written.
    func setNewcatPowerFractionInTransaction(_ fraction: Double) async throws -> Int? {
        guard capabilities.powerControl, capabilities.maxPower > 0 else { return nil }
        guard fraction.isFinite, (0...1).contains(fraction) else {
            throw RigError.invalidParameter("Power fraction must be between 0 and 1")
        }
        let watts = Self.newcatPowerCode(fraction: fraction, maxPower: capabilities.maxPower)
        try await sendSetCommand(String(format: "PC%03d", watts))
        return watts
    }

    /// `newcat_get_rigid` (newcat.c:10187-10214): `atoi` of the `ID` reply
    /// after `ID`, which `newcat_power2mW` / `newcat_mW2power` switch on.
    /// Hamlib reads it once and caches it; we read it per call.
    ///
    /// - Returns: The radio's ID number, or nil (`NC_RIGID_NONE`) when the
    ///   reply can't be read, which Hamlib's switch treats as 100 W.
    func newcatRigID() async throws -> Int? {
        try await withCATTransaction { () async throws -> Int? in
            do {
                try await sendCommand("ID")
                let reply = try await receiveResponse()
                guard reply.hasPrefix("ID") else { return nil }
                let digits = reply.dropFirst(2).prefix { $0.isASCII && $0.isNumber }
                return Int(digits)
            } catch let error as RigError {
                if case .notConnected = error { throw error }
                return nil
            }
        }
    }
}
