import Foundation
import Testing
@testable import RigControl

/// `m` reports the radio's actual filter width on Icom, read with
/// `0x1A 0x03`, instead of a nominal per-mode width.
///
/// Hamlib (upstream master `8e7062d`): `icom_get_dsp_flt`
/// (`icom.c:1946-2051`) maps the BCD index through `filtericom[]` for
/// SSB / CW / RTTY / PKT and `(i + 1) * 200` for AM;
/// `icom_get_mode_without_data` reports it (`icom.c:2804-2823`). Found on
/// an IC-7600 on 2026-12-09: Hamlib read `PKTUSB 3000`, the bridge
/// `PKTUSB 2400`.
@Suite struct IcomPassbandReadbackTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, IcomCIVProtocol, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), proto, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    /// Mode `code` on filter FIL1, DATA flag `data`, `0x1A 0x03` index `bcd`.
    private func setRadio(_ mock: MockSerialTransport, _ address: UInt8, code: UInt8, data: UInt8 = 0, bcd: UInt8?) async {
        await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, code, 0x01]))
        await mock.setResponse(for: frame(address, [0x1A, 0x06]), response: reply(address, [0x1A, 0x06, data, data == 0 ? 0 : 1]))
        if let bcd {
            await mock.setResponse(for: frame(address, [0x1A, 0x03]), response: reply(address, [0x1A, 0x03, bcd]))
        }
    }

    private func widthReads(_ mock: MockSerialTransport, _ address: UInt8, sub: UInt8 = 0x03) async -> Int {
        await mock.recordedWrites.filter { $0 == frame(address, [0x1A, sub]) }.count
    }

    /// The hardware case: DATA-USB on a 3.0 kHz filter (index 34).
    @Test func ic7600DataUSBReportsFilterWidth() async throws {
        let (handler, _, mock, address) = try await make(.Icom.ic7600())
        await setRadio(mock, address, code: 0x01, data: 0x01, bcd: 0x34)
        let response = await handler.handle(.getMode)
        #expect(response.data == ["PKTUSB", "3000"])
        #expect(await widthReads(mock, address) == 1)
    }

    /// `filtericom[]` for SSB / CW / RTTY, `(i + 1) * 200` for AM.
    @Test(arguments: [
        (UInt8(0x01), UInt8(0x28), "USB", "2400"),
        (0x00, 0x22, "LSB", "1800"),
        (0x03, 0x09, "CW", "500"),
        (0x03, 0x11, "CW", "700"),
        (0x04, 0x00, "RTTY", "50"),
        (0x01, 0x40, "USB", "3600"),
        (0x02, 0x29, "AM", "6000"),
        (0x02, 0x49, "AM", "10000"),
    ])
    func widthTables(code: UInt8, bcd: UInt8, mode: String, width: String) async throws {
        let (handler, _, mock, address) = try await make(.Icom.ic7600())
        await setRadio(mock, address, code: code, bcd: bcd)
        #expect(await handler.handle(.getMode).data == [mode, width])
    }

    /// Out-of-range or malformed replies fall back to the nominal width.
    @Test(arguments: [
        (UInt8(0x02), UInt8(0x50), "AM", "6000"),   // AM index > 49 (icom.c:2027-2032)
        (0x01, 0x4A, "USB", "2400"),                 // not BCD
        (0x01, 0x45, "USB", "3600"),                 // clamped to the last entry
    ])
    func outOfRangeIndex(code: UInt8, bcd: UInt8, mode: String, width: String) async throws {
        let (handler, _, mock, address) = try await make(.Icom.ic7600())
        await setRadio(mock, address, code: code, bcd: bcd)
        #expect(await handler.handle(.getMode).data == [mode, width])
    }

    /// A refused `0x1A 0x03` falls back to the nominal width and is not
    /// asked again until reconnect (Hamlib `no_1a_03_cmd`).
    @Test func nakFallsBackAndStopsAsking() async throws {
        let (handler, _, mock, address) = try await make(.Icom.ic7600())
        await setRadio(mock, address, code: 0x01, bcd: nil)
        await mock.setResponse(for: frame(address, [0x1A, 0x03]), response: reply(address, [0xFA]))
        #expect(await handler.handle(.getMode).data == ["USB", "2400"])
        #expect(await handler.handle(.getMode).data == ["USB", "2400"])
        #expect(await widthReads(mock, address) == 1)
    }

    /// FM, PSK and DATA-AM are outside Hamlib's width tables: no query.
    @Test(arguments: [(UInt8(0x05), UInt8(0), "FM"), (0x12, 0, "PSK"), (0x02, 1, "PKTAM")])
    func modesWithoutTableAreNotQueried(code: UInt8, data: UInt8, mode: String) async throws {
        let (handler, _, mock, address) = try await make(.Icom.ic7600())
        await setRadio(mock, address, code: code, data: data, bcd: 0x34)
        let response = await handler.handle(.getMode)
        #expect(response.data.first == mode)
        #expect(response.data.last != "3000")
        #expect(await widthReads(mock, address) == 0)
    }

    /// The IC-7200 reads the width with `0x1A 0x02` (`icom.c:1954`).
    @Test func ic7200UsesSubCommandTwo() async throws {
        let (handler, _, mock, address) = try await make(.Icom.ic7200())
        await setRadio(mock, address, code: 0x01, bcd: nil)
        await mock.setResponse(for: frame(address, [0x1A, 0x02]), response: reply(address, [0x1A, 0x02, 0x34]))
        #expect(await handler.handle(.getMode).data.last == "3000")
        #expect(await widthReads(mock, address, sub: 0x02) == 1)
        #expect(await widthReads(mock, address) == 0)
    }

    /// Radios Hamlib never asks (`icom.c:2780-2791`) keep the nominal width.
    @Test func ic756ProIIIIsNotQueried() async throws {
        let (handler, _, mock, address) = try await make(.Icom.ic756PROIII())
        await setRadio(mock, address, code: 0x01, bcd: 0x34)
        #expect(await handler.handle(.getMode).data.last == "2400")
        #expect(await widthReads(mock, address) == 0)
    }
}
