import Foundation
import Testing
@testable import RigControl

/// `currVFO` / `otherVFO` while Hamlib `ba5c3640c` has no current VFO
/// (RigctldCommandHandler+HamlibCurrentVFO). Expected answers are one rigctl
/// process each against a CI-V fake answering `0F` with split off or on
/// (2026-12-27).
@Suite struct RigctldHamlibCurrentVFOTests {

    private let parser = RigctldCommandParser()

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    /// A handler whose `s` always reads the radio, which answers `0F` with
    /// `split` and satellite mode off.
    private func make(_ radio: RadioDefinition, split: Bool) async throws -> (RigctldCommandHandler, MockTransport) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        try await rig.connect()
        await mock.reset()
        let address = try #require(await (rig.rawProtocol as? IcomCIVProtocol)?.civAddress)
        await mock.setResponse(for: Data([0xFE, 0xFE, address, 0xE0, 0x0F, 0xFD]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x0F, split ? 0x01 : 0x00, 0xFD]))
        await mock.setResponse(for: Data([0xFE, 0xFE, address, 0xE0, 0x16, 0x5A, 0xFD]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x5A, 0x00, 0xFD]))
        let handler = RigctldCommandHandler(rigController: rig)
        await handler.setSplitRoutingWindow(.zero)
        return (handler, mock)
    }

    /// Before any `V` / `S`: `0 currVFO`, `1 otherVFO` (IC-7300, IC-7300MK2,
    /// IC-705, IC-905, IC-9700; the audit's IC-7300 `s` rows).
    @Test(arguments: [RadioDefinition.Icom.ic7300(), .Icom.ic7300MK2(), .Icom.ic705(), .Icom.ic905(), .Icom.ic9700()])
    func coldSplitReadNamesNoVFO(radio: RadioDefinition) async throws {
        let (off, _) = try await make(radio, split: false)
        #expect(try await run("s", off).data == ["0", "currVFO"])
        let (on, _) = try await make(radio, split: true)
        #expect(try await run("s", on).data == ["1", "otherVFO"])
    }

    /// Radios that know their VFO after open keep our names (IC-7100: `25`
    /// refused, so Hamlib selects VFO A at open; IC-7600: `get_vfo`).
    @Test func radiosThatKnowTheVFOKeepTheirNames() async throws {
        let (ic7100, _) = try await make(.Icom.ic7100(), split: false)
        #expect(try await run("s", ic7100).data == ["0", "VFOA"])
        let (ic7100On, _) = try await make(.Icom.ic7100(), split: true)
        #expect(try await run("s", ic7100On).data == ["1", "VFOB"])
    }

    /// `V`, `S` and `I` make it known on the IC-7300; `X` does not.
    @Test func selectionsMakeTheVFOKnown() async throws {
        let (afterV, _) = try await make(.Icom.ic7300(), split: false)
        #expect(try await run("V VFOB", afterV).returnCode == .ok)
        #expect(try await run("s", afterV).data == ["0", "VFOB"])

        let (afterS, _) = try await make(.Icom.ic7300(), split: false)
        #expect(try await run("S 1 VFOB", afterS).returnCode == .ok)
        #expect(try await run("s", afterS).data == ["0", "VFOA"])

        let (afterI, _) = try await make(.Icom.ic7300(), split: false)
        #expect(try await run("I 14100000", afterI).returnCode == .ok)
        #expect(try await run("s", afterI).data == ["0", "VFOA"])

        let (afterX, _) = try await make(.Icom.ic7300(), split: false)
        #expect(try await run("X USB 0", afterX).returnCode == .ok)
        #expect(try await run("s", afterX).data == ["0", "currVFO"])
    }

    /// `I` / `X` publish `otherVFO`, which `s` repeats with split read on.
    @Test(arguments: ["I 14100000", "X USB 0"])
    func splitOnPublishesOtherVFO(line: String) async throws {
        let (handler, _) = try await make(.Icom.ic7300(), split: true)
        #expect(try await run(line, handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["1", "otherVFO"])
        await handler.setSplitRoutingWindow(.milliseconds(1000))
        #expect(try await run(line, handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["1", "otherVFO"])
    }

    /// IC-9700: `I` publishes `otherVFO` even after `V VFOA`, and leaves the
    /// current VFO `Main` when it was unknown.
    @Test func ic9700OtherVFOAndMainAfterI() async throws {
        let (on, _) = try await make(.Icom.ic9700(), split: true)
        #expect(try await run("V VFOA", on).returnCode == .ok)
        #expect(try await run("I 14100000", on).returnCode == .ok)
        #expect(try await run("s", on).data == ["1", "otherVFO"])
        let (off, _) = try await make(.Icom.ic9700(), split: false)
        #expect(try await run("I 14100000", off).returnCode == .ok)
        #expect(try await run("s", off).data == ["0", "Main"])
    }

    /// Satellite-mode Icoms publish the current VFO for `S 0`: IC-9700
    /// `currVFO`, `VFOB` after `V VFOB`, `Sub` after `V Sub`; IC-9100 `MainA`,
    /// `VFOA` after `V Main`.
    @Test(arguments: [(RadioDefinition.Icom.ic9700(), nil, "currVFO"),
                      (.Icom.ic9700(), "V VFOB", "VFOB"),
                      (.Icom.ic9700(), "V Sub", "Sub"),
                      (.Icom.ic9100(), nil, "MainA"),
                      (.Icom.ic9100(), "V Main", "VFOA")])
    func satelliteModelsPublishTheCurrentVFOWithSplitOff(radio: RadioDefinition, select: String?,
                                                         expected: String) async throws {
        let (handler, _) = try await make(radio, split: false)
        await handler.setSplitRoutingWindow(.milliseconds(1000))
        if let select { #expect(try await run(select, handler).returnCode == .ok) }
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["0", expected])
    }

    /// IC-9100 before any `V`: `0 MainA`, and `1 otherVFO` with split on,
    /// which sticks after `V VFOB` (the published TX VFO); `V VFOB` first
    /// gives `1 VFOA`.
    @Test func ic9100ReadsMainAAtOpen() async throws {
        let (off, _) = try await make(.Icom.ic9100(), split: false)
        #expect(try await run("s", off).data == ["0", "MainA"])
        let (on, _) = try await make(.Icom.ic9100(), split: true)
        #expect(try await run("s", on).data == ["1", "otherVFO"])
        #expect(try await run("V VFOB", on).returnCode == .ok)
        #expect(try await run("s", on).data == ["1", "otherVFO"])
        let (selected, _) = try await make(.Icom.ic9100(), split: true)
        #expect(try await run("V VFOB", selected).returnCode == .ok)
        #expect(try await run("s", selected).data == ["1", "VFOA"])
    }

    /// The published TX VFO sticks across reads: `V VFOA`, `s` read off is
    /// `0 VFOA`, then read on `1 VFOA` (IC-7300 and IC-7100 alike).
    @Test(arguments: [RadioDefinition.Icom.ic7300(), .Icom.ic7100()])
    func publishedTransmitVFOSticks(radio: RadioDefinition) async throws {
        let (handler, mock) = try await make(radio, split: false)
        #expect(try await run("V VFOA", handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["0", "VFOA"])
        let address = try #require(await (handler.rigController.rawProtocol as? IcomCIVProtocol)?.civAddress)
        await mock.setResponse(for: Data([0xFE, 0xFE, address, 0xE0, 0x0F, 0xFD]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x0F, 0x01, 0xFD]))
        #expect(try await run("s", handler).data == ["1", "VFOA"])
    }
}
