import Foundation
import Testing
@testable import RigControl

/// rigctld `h` through the handheld backends' own `get_channel`:
/// `th_get_channel` (th.c:1899) and its siblings, Hamlib `bdd8272`. Mock-tested only.
@Suite struct HandheldChannelReadTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: TH-F6A / TH-F7E

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func thFamilyReadsAMemoryChannel(radio: RadioDefinition) async throws {
        // 145.5 MHz FM, 12.5 kHz step (index 5), shift -, reverse, tone 08 (88.5 Hz), 600 kHz offset, name.
        let (handler, mock) = try await make(radio)
        await mock.setResponse(for: Self.cr("MR 0,005"),
                               response: Self.cr("MR 0,005,0145500000,5,2,1,1,0,0,08,00,000,00600000,0,0"))
        await mock.setResponse(for: Self.cr("MNA 005"), response: Self.cr("MNA 005,REPEATER"))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 5, Name: 'REPEATER'")
        #expect(response.data[1] == "VFO: MEM, Antenna: 0, Split: OFF")
        #expect(response.data[2] == "Freq:   145.5000000 MHz\tMode:   FM\tWidth:   12.0000 kHz")
        #expect(response.data[4].hasPrefix("Shift: -, Offset: -600.0000 kHz, Step: 12.5000 kHz"))
        #expect(response.data[5].hasPrefix("CTCSS: 88.5Hz, CTCSSsql: 0.0Hz"))
        #expect(response.data[6].contains("REV"))
        #expect(await writes(mock) == ["MR 0,005\r", "MNA 005\r"])
    }

    @Test func thFamilySpecialChannelsUseTheirOwnRequestsAndNames() async throws {
        let (handler, mock) = try await make(.Kenwood.thF6A)
        // EDGE 410 is the second EDGE row: U0. Simplex and not a MEM row 0..399, so no split read.
        await mock.setResponse(for: Self.cr("MR 0,U0"), response: Self.cr("MR 0,U0,0144000000,5,0,0,0,0,0,00,00,000,00000000,0"))
        var response = await handler.handle(.getChannel(target: "410", readOnly: 1))
        #expect(response.data[0] == "Channel: 410, Name: 'U0'")
        // CALL 434 is the last of three: "Call U"; simplex, so the transmit side is read with band 1.
        await mock.setResponse(for: Self.cr("CR 0,2"), response: Self.cr("CR 0,2,0433500000,5,0,0,0,0,0,00,00,000,00000000,0"))
        await mock.setResponse(for: Self.cr("CR 1,2"), response: Self.cr("CR 1,2,0433000000,5"))
        response = await handler.handle(.getChannel(target: "434", readOnly: 1))
        #expect(response.data[0] == "Channel: 434, Name: 'Call U'")
        #expect(response.data[1] == "VFO: MEM, Antenna: 0, Split: ON")
        #expect(response.data[3].hasPrefix("txFreq: 433.0000000 MHz"))
        // BAND 437 is band 2, requested as `VR 2`; priority 431 is PR2 and named Pr2.
        await mock.setResponse(for: Self.cr("VR 2"), response: Self.cr("VR 2,0222000000,5,0,0,0,0,0,00,00,000,00000000,2"))
        response = await handler.handle(.getChannel(target: "437", readOnly: 1))
        #expect(response.data[0] == "Channel: 437, Name: 'BAND 2'")
        #expect(response.data[2].contains("Mode:   AM"))
        await mock.setResponse(for: Self.cr("MR 0,PR2"), response: Self.cr("MR 0,PR2,0146000000,5,0,0,0,0,0,00,00,000,00000000,0,1"))
        response = await handler.handle(.getChannel(target: "431", readOnly: 1))
        #expect(response.data[0] == "Channel: 431, Name: 'Pr2'")
    }

    @Test func thFamilyRefusalsMatchHamlib() async throws {
        let (handler, mock) = try await make(.Kenwood.thF6A)
        #expect(await handler.handle(.getChannel(target: "VFOA", readOnly: 1)).returnCode == .notImplemented)
        #expect(await handler.handle(.getChannel(target: "500", readOnly: 1)).returnCode == .invalidConfig)
        #expect(await handler.handle(.getChannel(target: "5", readOnly: 0)).returnCode == .notImplemented)
        #expect(await mock.recordedWrites.isEmpty)
    }
}

// MARK: - TM-D710 / TM-V71

extension HandheldChannelReadTests {

    @Test(arguments: [RadioDefinition.Kenwood.tmD710, .Kenwood.tmV71])
    func tmReadsMEAndTheName(radio: RadioDefinition) async throws {
        // 145.5 MHz FM-N, 12.5 kHz (index 4), shift +, tone on at index 8, DCS off, 600 kHz offset, tx 145.5 MHz.
        let (handler, mock) = try await make(radio)
        await mock.setResponse(for: Self.cr("ME 005"),
                               response: Self.cr("ME 005,0145500000,4,1,0,1,0,0,08,08,000,00600000,1,0145500000,0,0"))
        await mock.setResponse(for: Self.cr("MN 005"), response: Self.cr("MN 005,REPEATER"))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 5, Name: 'REPEATER'")
        #expect(response.data[1] == "VFO: currVFO, Antenna: 0, Split: OFF")
        #expect(response.data[2] == "Freq:   145.5000000 MHz\tMode:   FMN\tWidth:   5.0000 kHz")
        #expect(response.data[3].hasPrefix("txFreq: 145.5000000 MHz"))
        #expect(response.data[4].hasPrefix("Shift: +, Offset: +600.0000 kHz, Step: 12.5000 kHz"))
        #expect(response.data[5].hasPrefix("CTCSS: 88.5Hz, CTCSSsql: 88.5Hz"))
        #expect(response.data[6].contains("TONE"))
        // `h <ch> 0` is read like any other: tmd710_get_channel ignores read_only.
        #expect(await handler.handle(.getChannel(target: "5", readOnly: 0)).returnCode == .ok)
    }

    @Test func tmFailsTheWholeReadOnAnEmptyNameOrShortReply() async throws {
        let (handler, mock) = try await make(.Kenwood.tmD710)
        await mock.setResponse(for: Self.cr("ME 007"),
                               response: Self.cr("ME 007,0145500000,4,0,0,0,0,0,00,00,000,00000000,0,0145500000,0,0"))
        await mock.setResponse(for: Self.cr("MN 007"), response: Self.cr("MN 007,"))
        #expect(await handler.handle(.getChannel(target: "7", readOnly: 1)).returnCode == .rejected)
        await mock.setResponse(for: Self.cr("ME 008"), response: Self.cr("ME 008,0145500000,4"))
        #expect(await handler.handle(.getChannel(target: "8", readOnly: 1)).returnCode == .rejected)
    }
}
