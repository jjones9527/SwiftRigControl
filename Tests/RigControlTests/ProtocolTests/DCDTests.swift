import Foundation
import Testing
@testable import RigControl

@Suite struct DCDTests {
    @Test(arguments: [THD72Protocol.Family.thd72, .thd74], [VFO.a, .b, .main, .sub])
    func selectedBandAndBothStates(family: THD72Protocol.Family, vfo: VFO) async throws {
        let (radio, transport) = try await makeRadio(family: family)
        let band = (vfo == .b || vfo == .sub) ? "1" : "0"
        await transport.load(["BY \(band),0", "BY \(band),1"])
        #expect(try await radio.getDCD(vfo: vfo) == false)
        #expect(try await radio.getDCD(vfo: vfo))
        #expect(await transport.writes == ["BY \(band)\r", "BY \(band)\r"])
    }

    @Test(arguments: ["BY 0,2", "BY 0,10", "BY 0,01", "BY 0,1x", "BY 0,", "BY 0, 1"])
    func malformedSelectedBandFlagIsRejected(reply: String) async throws {
        let (radio, transport) = try await makeRadio()
        await transport.load([reply])
        await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: .a) }
        #expect(await transport.readCount == 1)
        await transport.load([reply])
        await #expect(throws: RigError.self) { _ = try await radio.getBusy(vfo: .a) }
    }

    @Test func unsolicitedAndOtherBandLinesCannotSupplyStatus() async throws {
        let (radio, transport) = try await makeRadio()
        await transport.load(["$GPGGA,unrelated", "noise BY 0,1", "BY 1,1", "BY 0,0"])
        #expect(try await radio.getDCD(vfo: .a) == false)
        #expect(await transport.readCount == 4)
        #expect(await transport.writes == ["BY 0\r"])
    }

    @Test func unsolicitedReadBudgetIsBounded() async throws {
        let (radio, transport) = try await makeRadio()
        await transport.load(Array(repeating: "BY 1,1", count: 33))
        await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: .a) }
        #expect(await transport.readCount == 32)
    }

    @Test(arguments: ["?", "N"])
    func rejectedQueryFailsWithoutFurtherReads(reply: String) async throws {
        let (radio, transport) = try await makeRadio()
        await transport.load([reply])
        await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: .a) }
        #expect(await transport.readCount == 1)
    }

    @Test(arguments: ["BY 0,1", "BY 0,2", "?"])
    func commonAndLegacyBusyCallsShareTransactionOwnership(firstReply: String) async throws {
        let (radio, transport) = try await makeRadio(pause: true)
        await transport.load([firstReply, "BY 1,0"])
        let first = Task { try await radio.getDCD(vfo: .a) }
        let paused = await transport.waitForPause()
        let second = Task { try await radio.getBusy(vfo: .b) }
        let queued = await waitForQueue(radio)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        if firstReply == "BY 0,1" { #expect(try await first.value) }
        else { await #expect(throws: RigError.self) { _ = try await first.value } }
        #expect(try await second.value == false)
        #expect(paused && queued)
        #expect(writesWhilePaused == ["BY 0\r"])
        #expect(await transport.writes == ["BY 0\r", "BY 1\r"])
    }

    @Test func cancelledQueuedDCDCallDoesNotWrite() async throws {
        let (radio, transport) = try await makeRadio(pause: true)
        await transport.load(["BY 0,1", "BY 1,0"])
        let first = Task { try await radio.getDCD(vfo: .a) }
        let paused = await transport.waitForPause()
        let cancelled = Task { try await radio.getDCD(vfo: .b) }
        let queued = await waitForQueue(radio)
        cancelled.cancel()
        await transport.resume()
        #expect(try await first.value)
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
        #expect(paused && queued)
        #expect(await transport.writes == ["BY 0\r"])
        #expect(try await radio.getDCD(vfo: .b) == false)
    }

    @Test func controllerRequiresConnectionAndQueriesSelectedBandWithoutCache() async throws {
        let transport = DCDTransport()
        let proto = THD72Protocol(transport: transport, capabilities: .full)
        let rig = try makeController(proto)
        #expect(await rig.supportsDCD)
        await #expect(throws: RigError.notConnected) { _ = try await rig.dcd() }
        #expect(await transport.writes.isEmpty)
        await transport.load(["BC 0"])  // thd72_open's BC 0 at connect
        try await rig.connect()
        await transport.load(["BY 1,1", "BY 1,0"])
        #expect(try await rig.dcd(vfo: .b))
        #expect(try await rig.dcd(vfo: .b) == false)
        #expect(await transport.writes == ["BC 0\r", "BY 1\r", "BY 1\r"])
    }

    @Test(arguments: [false, true], ["\\get_dcd", "\\get_dcd VFOA"])
    func bridgeParsesFormatsAndAdvertisesDCD(active: Bool, request: String) async throws {
        let transport = DCDTransport()
        let proto = THD72Protocol(transport: transport, capabilities: .full)
        let rig = try makeController(proto)
        await transport.load(["BC 0"])  // thd72_open's BC 0 at connect
        try await rig.connect()
        await transport.resetWrites()
        await transport.load(["BY 0,\(active ? 1 : 0)"])
        let parser = RigctldCommandParser()
        let command = try parser.parse(request)
        #expect(command == .getDCD)
        let handler = RigctldCommandHandler(rigController: rig)
        let response = await handler.handle(command)
        let flag = active ? "1" : "0"
        #expect(response.returnCode == .ok)
        #expect(response.data == [flag])
        #expect(response.formatDefault() == "\(flag)\n")
        #expect(response.formatExtended() == "get_dcd:\nDCD: \(flag)\nRPRT 0\n")
        #expect(await transport.writes == ["BY 0\r"])
        let caps = await handler.handle(.dumpCapabilities)
        #expect(caps.data.contains("Can get DCD: Y"))
    }

    @Test(arguments: ["\\get_dcd VFOB", "\\get_dcd junk"])
    func bridgeRejectsArguments(command: String) throws {
        #expect(throws: RigctldCommandParser.ParseError.self) {
            _ = try RigctldCommandParser().parse(command)
        }
    }

    @Test func unsupportedProtocolDoesNotIssueDCDCommands() async throws {
        let transport = DCDTransport()
        let proto = KenwoodProtocol(transport: transport, capabilities: .full)
        let rig = try makeController(proto)
        try await rig.connect()
        await transport.resetWrites()
        #expect(await rig.supportsDCD == false)
        await #expect(throws: RigError.self) { _ = try await rig.dcd() }
        let handler = RigctldCommandHandler(rigController: rig)
        let response = await handler.handle(.getDCD)
        #expect(response.returnCode == .notSupported)
        #expect(response.formatDefault() == "RPRT -11\n")
        #expect(response.formatExtended() == "get_dcd:\nRPRT -11\n")
        let caps = await handler.handle(.dumpCapabilities)
        #expect(caps.data.contains("Can get DCD: N"))
        #expect(await transport.writes.isEmpty)
    }

    private func makeController(_ proto: any CATProtocol) throws -> RigController {
        let definition = RadioDefinition(manufacturer: .kenwood, model: "DCD Test",
            defaultBaudRate: 9600, capabilities: .full, protocolFactory: { _ in proto })
        return try RigController(radio: definition, connection: .mock)
    }

    private func makeRadio(family: THD72Protocol.Family = .thd72, pause: Bool = false) async throws
        -> (THD72Protocol, DCDTransport) {
        let transport = DCDTransport(pause: pause)
        let radio = THD72Protocol(transport: transport, capabilities: .full, family: family)
        try await radio.connect()
        return (radio, transport)
    }

    private func waitForQueue(_ radio: THD72Protocol) async -> Bool {
        // Sleeps rather than yields, with a wide window: dozens of yield-spinning
        // waits in parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if await radio.transactionGate.waitingCount > 0 { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
}

private actor DCDTransport: SerialTransport {
    var isOpen = false
    var writes: [String] = []
    var readCount = 0
    private var replies: [String] = []
    private let pause: Bool
    private var didPause = false
    private var paused: CheckedContinuation<Void, Never>?
    init(pause: Bool = false) { self.pause = pause }
    func open() { isOpen = true }
    func close() { isOpen = false }
    func flush() {}
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func resetWrites() { writes.removeAll() }
    func load(_ replies: [String]) { self.replies = replies }
    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        writes.append(String(decoding: data, as: UTF8.self))
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0x0D, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        readCount += 1
        if pause, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
        }
        guard !replies.isEmpty else { throw RigError.timeout }
        return Data((replies.removeFirst() + "\r").utf8)
    }
    func waitForPause() async -> Bool {
        // Sleeps rather than yields, with a wide window: dozens of yield-spinning
        // waits in parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if paused != nil { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
    func resume() { paused?.resume(); paused = nil }
}
