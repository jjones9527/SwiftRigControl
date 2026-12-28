import Foundation

// MARK: - Pegasus (TT-550) RAWSTR
//
// Hamlib reads the two Pegasus S-meter levels with different queries
// (`tt550_get_level`, `rigs/tentec/tt550.c` at ba5c3640c): STRENGTH with
// `?S` (`tt550.c:1209-1234`, `pegasusSignalStrength`) and RAWSTR with `?X`
// (`tt550.c:1236-1255`). `tt550_transaction` flushes, writes `?X\r` and
// reads up to five bytes with no stop character; anything but five is
// rejected, and the value is `(lvlbuf[1] << 8) + lvlbuf[2]`. Through wave 6
// the bridge's `l RAWSTR` printed the `?S` S digit instead.
//
// `lvlbuf` is `char`, which is signed on the macOS builds (x86-64 and
// arm64) the parity harness runs against, so a byte of 0x80 or more is
// negative there. The same sign extension is applied here so `l RAWSTR`
// prints what that `rigctl` prints.

extension TenTecLegacyProtocol {

    /// Whether this is the Pegasus (TT-550), the only legacy Ten-Tec whose
    /// RAWSTR is a separate `?X` read.
    var readsRawStrengthSeparately: Bool { supportsLocalTuningStep && !isJupiter }

    /// The Pegasus `?X` raw signal level, as Hamlib's RAWSTR.
    ///
    /// - Returns: `(reply[1] << 8) + reply[2]`, each byte read as a signed
    ///   C `char`.
    /// - Throws: `RigError.unsupportedOperation` on any radio but the
    ///   Pegasus, `RigError.invalidResponse` unless five bytes arrive, or
    ///   the transport's error.
    func pegasusRawSignalStrength() async throws -> Int {
        guard readsRawStrengthSeparately else {
            throw RigError.unsupportedOperation("Pegasus ?X raw signal strength")
        }
        return try await withCATTransaction {
            try await writeCommand(Data([0x3F, 0x58, Self.cr]), flushingInput: true)
            let reply = [UInt8](try await transport.readExact(count: 5, timeout: responseTimeout))
            guard reply.count == 5 else { throw RigError.invalidResponse }
            let high = Int(Int8(bitPattern: reply[1]))
            let low = Int(Int8(bitPattern: reply[2]))
            return high * 256 + low
        }
    }
}
