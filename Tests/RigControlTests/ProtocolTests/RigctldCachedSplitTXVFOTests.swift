import Foundation
import Testing
@testable import RigControl

/// FT-857 / FT-897 / FT-100 / TT-550: Hamlib `ba5c3640c` reads split and
/// prints the cached TX VFO (RigctldCommandHandler+SplitVFOName). Expected
/// answers are one rigctl process against simft897 (2026-12-27).
@Suite struct RigctldCachedSplitTXVFOTests {

    private let parser = RigctldCommandParser()

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    /// An FT-897 in receive with the EEPROM split bit (0x8D) `split`.
    private func makeFT897(split: Bool) async throws -> (RigctldCommandHandler, MockTransport) {
        let mock = MockTransport()
        let base = RadioDefinition.Yaesu.ft897
        let radio = try #require(base.createProtocol(transport: mock) as? YaesuPortableCAT)
        let definition = RadioDefinition(manufacturer: .yaesu, model: base.model, defaultBaudRate: base.defaultBaudRate,
                                         capabilities: base.capabilities, protocolFactory: { _ in radio })
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        await mock.reset()
        await mock.setResponse(for: Data([0, 0, 0, 0, 0xF7]), response: Data([0xFF]))
        await mock.setResponse(for: Data([0x00, 0x8C, 0, 0, 0xBB]), response: Data([0x00, split ? 0x80 : 0x00]))
        for frame: [UInt8] in [[0, 0, 0, 0, 0x02], [0, 0, 0, 0, 0x82]] {
            await mock.setResponse(for: Data(frame), response: Data([0]))
        }
        let handler = RigctldCommandHandler(rigController: rig)
        await handler.setSplitRoutingWindow(.zero)
        return (handler, mock)
    }

    /// `None` before anything published, whatever the split read.
    @Test(arguments: [false, true])
    func noneBeforeAnySplitCommand(split: Bool) async throws {
        let (handler, _) = try await makeFT897(split: split)
        #expect(try await run("s", handler).data == [split ? "1" : "0", "None"])
    }

    /// The split read with the TX VFO `S` published: after `S 1 VFOB` a
    /// radio reading split off prints `0 VFOB`; after `S 0 VFOA`, `0 VFOA`.
    @Test func splitReadKeepsThePublishedTXVFO() async throws {
        let (handler, _) = try await makeFT897(split: false)
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["0", "VFOB"])
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["0", "VFOA"])
    }

    @Test func modelsAreTheFourBackends() {
        #expect(RigctldCommandHandler.cachedSplitTXVFOModels.contains(RadioDefinition.Yaesu.ft857.fullName))
        #expect(RigctldCommandHandler.cachedSplitTXVFOModels.contains(RadioDefinition.Yaesu.ft100.fullName))
        #expect(RigctldCommandHandler.cachedSplitTXVFOModels.contains(RadioDefinition.TenTec.pegasus.fullName))
    }
}
