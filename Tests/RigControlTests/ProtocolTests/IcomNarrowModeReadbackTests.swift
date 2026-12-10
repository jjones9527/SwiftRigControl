import Foundation
import Testing
@testable import RigControl

/// AM / FM on filter FIL2 read back as plain AM / FM on transceivers, where
/// FIL1-3 is an IF passband, and as AM-N / FM-N only on the radios whose
/// filter byte is a mode selector (IC-R30, ID-5100, ID-52 PLUS).
///
/// Hamlib (upstream master `8e7062d`): `frame.c:955-985` (`icom2rig`)
/// returns AMN / FMN for pd `0x02` only on the IC-R30; `id5100.c:198-240`
/// does the same in its own get_mode. Found on an IC-7100 on 2026-12-09:
/// `setMode(.am)` read back as AM-N because the radio was on FIL2.
@Suite struct IcomNarrowModeReadbackTests {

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

    /// HF / VHF transceivers that read the DATA flag with `0x1A 0x06`.
    @Test(arguments: [RadioDefinition.Icom.ic7100(), .Icom.ic7600(), .Icom.ic9700()])
    func transceiverFilterTwoIsPlainAMAndFM(radio: RadioDefinition) async throws {
        let (handler, proto, mock, address) = try await make(radio)
        await mock.setResponse(for: frame(address, [0x1A, 0x06]), response: reply(address, [0x1A, 0x06, 0x00, 0x00]))

        for (code, mode, name) in [(UInt8(0x02), Mode.am, "AM"), (0x05, .fm, "FM")] {
            for filter: UInt8 in [0x01, 0x02, 0x03] {
                await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, code, filter]))
                // The IC-9700 reads VFO A with `26 00` (selected band).
                await mock.setResponse(for: frame(address, [0x26, 0x00]),
                                       response: reply(address, [0x26, 0x00, code, 0x00, filter]))
                #expect(try await proto.getMode(vfo: .a) == mode, "\(radio.model) \(name) FIL\(filter)")
                #expect(await handler.handle(.getMode).data.first == name, "\(radio.model) \(name) FIL\(filter)")
            }
        }
    }

    /// The pure decoder, for a transceiver: FIL2 with the DATA flag is
    /// DATA-FM, not DATA-FM-N.
    @Test func transceiverDecoderIgnoresFilterTwo() async throws {
        let proto = IcomCIVProtocol(
            transport: MockTransport(), civAddress: 0x88,
            radioModel: .ic7100, commandSet: IC7100CommandSet.ic7100,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7100
        )
        #expect(try await proto.icomCodeToMode(CIVFrame.ModeCode.am, filter: 0x02) == .am)
        #expect(try await proto.icomCodeToMode(CIVFrame.ModeCode.fm, filter: 0x02) == .fm)
        #expect(try await proto.icomCodeToMode(CIVFrame.ModeCode.fm, filter: 0x02, isData: true) == .dataFM)
    }

    /// IC-R30, ID-5100 and ID-52 PLUS: `02 02` is AM-N and `05 02` FM-N.
    @Test(arguments: [RadioDefinition.Icom.icR30(), .Icom.id5100(), .Icom.id52Plus()])
    func narrowModeRadiosReadFilterTwoAsNarrow(radio: RadioDefinition) async throws {
        let (handler, proto, mock, address) = try await make(radio)
        for (code, filter, mode, name) in [
            (UInt8(0x02), UInt8(0x01), Mode.am, "AM"), (0x02, 0x02, .amN, "AMN"),
            (0x05, 0x01, .fm, "FM"), (0x05, 0x02, .fmN, "FMN"),
        ] {
            await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, code, filter]))
            #expect(try await proto.getMode(vfo: .a) == mode, "\(radio.model) \(name)")
            #expect(await handler.handle(.getMode).data.first == name, "\(radio.model) \(name)")
        }
    }

    /// The narrow set, as Hamlib's ID-5100 backend sends it
    /// (`id5100.c:196-202`): `06 05 02`, and `06 05 01` for plain FM.
    @Test func id5100SetsNarrowWithFilterTwo() async throws {
        let (_, proto, mock, address) = try await make(.Icom.id5100())
        let narrow = frame(address, [0x06, 0x05, 0x02])
        let plain = frame(address, [0x06, 0x05, 0x01])
        await mock.setResponse(for: narrow, response: reply(address, [0xFB]))
        await mock.setResponse(for: plain, response: reply(address, [0xFB]))
        try await proto.setMode(.fmN, vfo: .a)
        try await proto.setMode(.fm, vfo: .a)
        let writes = await mock.recordedWrites
        #expect(writes.contains(narrow))
        #expect(writes.last == plain)
    }
}
