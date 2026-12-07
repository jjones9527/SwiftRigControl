import Foundation

// MARK: - Clock (icom_set_clock / icom_get_clock, icom.c:9161-9290)
//
// Each field group is a `1A 05` menu item whose two-byte address comes from
// the backend's icom_clock_cmds (generated into IcomParameterManifest):
//   offset  addr + hh mm sign   (BCD; sign 00 = +, 01 = -)
//   time    addr + hh mm
//   date    addr + yy hi, yy lo, mm, dd   (BCD)
// Set order matches Hamlib: offset, time, date. Hamlib ignores the result of
// all but the last of those writes and does not validate replies on read; this
// port checks every acknowledgement and reply. The radio has no seconds field:
// writes drop it and reads report 0, as in Hamlib.

extension IcomCIVProtocol: SupportsClock {

    /// Whether this model's clock can be set and read.
    ///
    /// - Parameter model: The radio's full catalog name.
    public func supportsClock(model: String) async -> Bool {
        IcomParameterManifest.clockAddresses(for: radioModel) != nil
    }

    /// Sets the radio's clock (Hamlib `set_clock`).
    ///
    /// - Parameter clock: Date, time and UTC offset to write.
    /// - Throws: ``RigError`` if unsupported, out of range or rejected.
    public func setClock(_ clock: RigClock) async throws {
        guard let addr = IcomParameterManifest.clockAddresses(for: radioModel) else {
            throw RigError.unsupportedOperation("\(radioModel.rawValue) has no clock command")
        }
        let magnitude = abs(clock.utcOffset)
        let items: [(String, [UInt8])] = [
            ("UTC offset", addr.offset + Self.encodeBCD(magnitude / 100, digits: 2) + Self.encodeBCD(magnitude % 100, digits: 2)
                + [clock.utcOffset >= 0 ? 0x00 : 0x01]),
            ("time", addr.time + Self.encodeBCD(clock.hour, digits: 2) + Self.encodeBCD(clock.minute, digits: 2)),
            ("date", addr.date + Self.encodeBCD(clock.year / 100, digits: 2) + Self.encodeBCD(clock.year % 100, digits: 2)
                + Self.encodeBCD(clock.month, digits: 2) + Self.encodeBCD(clock.day, digits: 2)),
        ]
        try await withCATTransaction {
            for (name, payload) in items {
                try await sendFrame(CIVFrame(to: civAddress, command: [0x1A], data: [0x05] + payload))
                guard try await receiveFrame().isAck else { throw RigError.commandFailed("Radio rejected clock \(name)") }
            }
        }
    }

    /// Reads the radio's clock (Hamlib `get_clock`).
    ///
    /// - Returns: The date, time and UTC offset the radio reports.
    /// - Throws: ``RigError`` if unsupported or the reply is invalid.
    public func readClock() async throws -> RigClock {
        guard let addr = IcomParameterManifest.clockAddresses(for: radioModel) else {
            throw RigError.unsupportedOperation("\(radioModel.rawValue) has no clock command")
        }
        return try await withCATTransaction {
            func read(_ address: [UInt8], length: Int) async throws -> [Int] {
                let prefix = [0x05] + address
                try await sendFrame(CIVFrame(to: civAddress, command: [0x1A], data: prefix))
                let response = try await receiveFrame()
                guard response.command == [0x1A], response.data.count == prefix.count + length,
                      Array(response.data.prefix(prefix.count)) == prefix else { throw RigError.invalidResponse }
                return try response.data.dropFirst(prefix.count).map { try Self.decodeBCD([$0]) }
            }
            let date = try await read(addr.date, length: 4)
            let time = try await read(addr.time, length: 2)
            let offset = try await read(addr.offset, length: 3)
            let magnitude = offset[0] * 100 + offset[1]
            guard offset[2] <= 1 else { throw RigError.invalidResponse }
            let clock = RigClock(year: date[0] * 100 + date[1], month: date[2], day: date[3],
                                 hour: time[0], minute: time[1], second: 0,
                                 utcOffset: offset[2] == 0 ? magnitude : -magnitude)
            do { try clock.validate() } catch { throw RigError.invalidResponse }
            return clock
        }
    }
}
