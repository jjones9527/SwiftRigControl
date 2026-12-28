import Foundation
import Testing
@testable import RigControl

#if os(macOS)
import Darwin

/// A read whose deadline has passed still reads what the driver has buffered
/// before it times out. On a loaded Mac a task can resume from the read loop's
/// 1 ms pause after the whole timeout; the loop used to check the clock first
/// and time out with the reply unread, so the next command took that reply as
/// its own (CI run 52198943952 hit the same loop in a test fake). Hamlib waits
/// with `select(2)`, which reports data that arrived during a stall
/// (`port_wait_for_data_direct`, iofunc.c:742-758 at ba5c3640c).
///
/// A zero timeout stands in for the stall: the deadline has passed before the
/// first look, with the reply already buffered. Uses an `openpty(3)` pair, as
/// `IOKitSerialPortModemLineTests` does.
@Suite struct IOKitSerialPortDeadlineTests {

    private static func makePty() throws -> (masterFD: Int32, slavePath: String) {
        var master: Int32 = -1
        var slave: Int32 = -1
        var name = [CChar](repeating: 0, count: 1024)
        guard openpty(&master, &slave, &name, nil, nil) == 0 else {
            throw RigError.serialPortError("openpty failed")
        }
        Darwin.close(slave)
        return (master, String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    /// Opens the slave side and writes `reply` from the master side, then
    /// waits until it has reached the slave.
    private static func openPort(withBuffered reply: [UInt8]) async throws
        -> (port: IOKitSerialPort, masterFD: Int32) {
        let pty = try makePty()
        let port = IOKitSerialPort(configuration: SerialConfiguration(path: pty.slavePath, baudRate: 9600))
        try await port.open()
        _ = reply.withUnsafeBytes { Darwin.write(pty.masterFD, $0.baseAddress, reply.count) }
        try await Task.sleep(for: .milliseconds(50))
        return (port, pty.masterFD)
    }

    private static let reply = Array("FA00014074000;".utf8)

    @Test func readUntilTakesABufferedReplyAfterItsDeadline() async throws {
        let (port, masterFD) = try await Self.openPort(withBuffered: Self.reply)
        defer { Darwin.close(masterFD) }

        let frame = try await port.readUntil(terminator: UInt8(ascii: ";"), timeout: 0)
        #expect(Array(frame) == Self.reply)
        await port.close()
    }

    @Test func readExactTakesABufferedReplyAfterItsDeadline() async throws {
        let (port, masterFD) = try await Self.openPort(withBuffered: Self.reply)
        defer { Darwin.close(masterFD) }

        let frame = try await port.readExact(count: Self.reply.count, timeout: 0)
        #expect(Array(frame) == Self.reply)
        await port.close()
    }

    @Test func readTakesABufferedReplyAfterItsDeadline() async throws {
        let (port, masterFD) = try await Self.openPort(withBuffered: Self.reply)
        defer { Darwin.close(masterFD) }

        let data = try await port.read(timeout: 0)
        #expect(Array(data) == Self.reply)
        await port.close()
    }

    @Test func readUntilStillTimesOutWithoutATerminator() async throws {
        let (port, masterFD) = try await Self.openPort(withBuffered: Array("FA000".utf8))
        defer { Darwin.close(masterFD) }

        await #expect(throws: RigError.timeout) {
            try await port.readUntil(terminator: UInt8(ascii: ";"), timeout: 0.05)
        }
        await port.close()
    }
}
#endif
