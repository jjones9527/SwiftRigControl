import Foundation

// Jupiter (TT-538) SWR, `tt538_get_level` (jupiter.c:771-818). `?F` answers
// `F<forward byte>\r` and `?R` answers `R<reflected byte>\r`; the SWR is
// `1 / (1 - reflected / forward)`, 10 once the ratio passes 0.9.
//
// **Divergence:** with no forward power Hamlib divides by zero, which gives 10 for any
// reflected power and NaN for none. NaN is reported as 1 here. Hamlib's `tt538_transaction`
// also tries a DSP reset (`XX`) after a failed read; that resync is not ported.
//
// The Pegasus, RX-320 and RX-340 have no SWR path in Hamlib (`tt550_get_level` has no
// SWR case), so they stay unsupported. Mock-tested only.

extension TenTecLegacyProtocol {

    public func getSWR() async throws -> MeterReading {
        try await withCATTransaction { try await getSWRInTransaction() }
    }

    func getSWRInTransaction() async throws -> MeterReading {
        guard isJupiter, capabilities.supportsSWRMeter else {
            throw RigError.unsupportedOperation("SWR meter is not available on this radio")
        }
        let forward = try await jupiterPowerByte(query: 0x46)     // `?F`
        let reflected = try await jupiterPowerByte(query: 0x52)   // `?R`
        let ratio: Double
        if forward == 0 {
            ratio = reflected == 0 ? 1 : 10
        } else {
            let fraction = Double(reflected) / Double(forward)
            ratio = fraction > 0.9 ? 10 : 1 / (1 - fraction)
        }
        return MeterReading(kind: .swr, raw: Int(reflected),
                            normalized: min(max((ratio - 1) / 9, 0), 1), physicalValue: ratio)
    }

    private func jupiterPowerByte(query: UInt8) async throws -> UInt8 {
        try await transport.write(Data([0x3F, query, Self.cr]))
        let reply = [UInt8](try await transport.readExact(count: 3, timeout: responseTimeout))
        guard reply.count == 3, reply[0] == query, reply[2] == Self.cr else { throw RigError.invalidResponse }
        return reply[1]
    }

    public func getRFPowerOut() async throws -> MeterReading {
        throw RigError.unsupportedOperation("RF power meter is not implemented for this radio")
    }
    public func getALC() async throws -> MeterReading {
        throw RigError.unsupportedOperation("ALC meter is not available on this radio")
    }
    public func getComp() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Compressor meter is not available on this radio")
    }
    public func getVoltage() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Voltage meter is not available on this radio")
    }
    public func getCurrent() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Current meter is not available on this radio")
    }
}
