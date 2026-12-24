import Testing
@testable import RigControl

/// Protocol-level tests for Elecraft text-based CAT communication
@Suite struct ElecraftProtocolTests {
    /// K3/K4/KX set commands are confirmed with `ID;` (v1.2.19, Hamlib
    /// `kenwood_transaction`); K-series radios answer `ID017;`.
    static let idQuery = "ID;".data(using: .ascii)!
    static let idReply = "ID017;".data(using: .ascii)!

    var mockTransport: MockTransport
    var elecraftProtocol: ElecraftProtocol

    init() async throws {
        mockTransport = MockTransport()
        elecraftProtocol = ElecraftProtocol(
            transport: mockTransport,
            capabilities: .full
        )
    }

    // MARK: - Connection Tests

    // MARK: - K2 / K3 family wire differences

    @Test func k2SignalStrengthSendsSMNotSM0() async throws {
        // Real-hardware testing 2026-05-29 showed `SM0;` to the K2 hangs
        // the response (timeout). Per Hamlib `kenwood_get_level` switch
        // on RIG_LEVEL_STRENGTH (kenwood.c), only TS-590/480/2000 use
        // `SM0`; all other Kenwood-derived radios (including the K2) use
        // plain `SM`.
        let k2Mock = MockTransport()
        let k2 = ElecraftProtocol(
            transport: k2Mock,
            capabilities: RadioCapabilitiesDatabase.Elecraft.k2
        )
        let smCommand = "SM;".data(using: .ascii)!
        let smReply   = "SM0010;".data(using: .ascii)!
        await k2Mock.setResponse(for: smCommand, response: smReply)

        try await k2.connectAnsweringK2()
        _ = try await k2.getSignalStrength()

        let writes = await k2Mock.recordedWrites
        let lastWrite = String(data: writes.last!, encoding: .ascii)
        #expect(lastWrite == "SM;")
    }

    @Test func k3SignalStrengthSendsSM() async throws {
        // The K3 family reads the S-meter with `SM;` too (Hamlib
        // `k3_get_level` RIG_LEVEL_STRENGTH, k3.c:2059-2080). Through
        // v1.3.1 it sent `SM0;`.
        let k3Mock = MockTransport()
        let k3 = ElecraftProtocol(
            transport: k3Mock,
            capabilities: RadioCapabilitiesDatabase.Elecraft.k3
        )
        let smCommand = "SM;".data(using: .ascii)!
        let smReply   = "SM0010;".data(using: .ascii)!
        await k3Mock.setResponse(for: smCommand, response: smReply)
        await k3Mock.setResponse(for: Data("RVM;".utf8), response: Data("RVM04.36;".utf8))

        try await k3.connectAnsweringK2()
        let strength = try await k3.getSignalStrength()

        let writes = await k3Mock.recordedWrites
        let lastWrite = String(data: writes.last!, encoding: .ascii)
        #expect(lastWrite == "SM;")
        #expect(strength.raw == 10)
    }

    @Test func connect() async throws {
        // Mock AI0; response
        let aiCommand = "AI0;".data(using: .ascii)!
        let aiResponse = "AI0;".data(using: .ascii)!
        await mockTransport.setResponse(for: aiCommand, response: aiResponse)

        try await elecraftProtocol.connectAnsweringK2()

        // The auto-info mode is read first so disconnect can restore it
        // (elecraft.c:380-393 at ba5c3640c); unanswered, nothing is restored.
        // `AI0;` is verified with `ID;` (kenwood.c:5938). The K3 family then
        // saves the K2 extension level and selects K22 (elecraft.c:170-190).
        let writes = await mockTransport.recordedWrites.map { String(data: $0, encoding: .ascii) }
        #expect(writes == ["AI;", "AI0;", "ID;", "K2;", "K22;"])
    }

    @Test func disconnectRestoresTheAutoInfoModeReadAtConnect() async throws {
        await mockTransport.setResponse(for: Data("AI;".utf8), response: Data("AI2;".utf8))
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)
        try await elecraftProtocol.connectAnsweringK2("K20;")
        await elecraftProtocol.disconnect()
        // K2 level first, then AI, as elecraft_close orders them
        // (elecraft.c:411-431); each restore verified with `ID;`.
        let writes = await mockTransport.recordedWrites.map { String(data: $0, encoding: .ascii) }
        #expect(writes == ["AI;", "AI0;", "ID;", "K2;", "K22;", "K20;", "ID;", "AI2;", "ID;"])
    }

    @Test(arguments: ["", "AI;", "AIx;", "AI12;", "?;"])
    func disconnectRestoresNothingWithoutAnAutoInfoDigit(reply: String) async throws {
        if !reply.isEmpty {
            await mockTransport.setResponse(for: Data("AI;".utf8), response: Data(reply.utf8))
        }
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)
        try await elecraftProtocol.connectAnsweringK2()
        await elecraftProtocol.disconnect()
        let writes = await mockTransport.recordedWrites.map { String(data: $0, encoding: .ascii) }
        #expect(writes == ["AI;", "AI0;", "ID;", "K2;", "K22;", "K20;", "ID;"])
    }

    // MARK: - Frequency Tests

    @Test func setFrequency() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        // K3 writes are verified (Hamlib e49e472 k3_set_freq): read the
        // current value, send once, then read back.
        await mockTransport.setChunkedResponse([
            Data("FA00014074000;".utf8), Self.idReply, Data("FA00014230000;".utf8),
        ])

        try await elecraftProtocol.setFrequency(14_230_000, vfo: .a)

        let writes = await mockTransport.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(writes == ["FA;", "FA00014230000;", "ID;", "FA;"])
    }

    @Test func getFrequency() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        // Query: FA;
        // Response: FA00014230000;
        let queryCommand = "FA;".data(using: .ascii)!
        let response = "FA00014230000;".data(using: .ascii)!
        await mockTransport.setResponse(for: queryCommand, response: response)

        let freq = try await elecraftProtocol.getFrequency(vfo: .a)

        #expect(freq == 14_230_000)
    }

    @Test func setFrequencyVFOB() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setChunkedResponse([
            Data("FB00007000000;".utf8), Self.idReply, Data("FB00007100000;".utf8),
        ])

        try await elecraftProtocol.setFrequency(7_100_000, vfo: .b)

        let writes = await mockTransport.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(writes == ["FB;", "FB00007100000;", "ID;", "FB;"])
    }

    // MARK: - Mode Tests

    @Test func setMode() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        // Set mode to USB (code 2)
        let expectedCommand = "MD2;".data(using: .ascii)!
        let response = "MD2;".data(using: .ascii)!
        await mockTransport.setResponse(for: expectedCommand, response: response)

        try await elecraftProtocol.setMode(.usb, vfo: .a)

        let writes = await mockTransport.recordedWrites
        #expect(writes.count == 2)   // command + ID;

        let command = String(data: writes[0], encoding: .ascii)
        #expect(command == "MD2;")
    }

    @Test func getMode() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        // Query: MD;
        // Response: MD2; (USB)
        let queryCommand = "MD;".data(using: .ascii)!
        let response = "MD2;".data(using: .ascii)!
        await mockTransport.setResponse(for: queryCommand, response: response)

        let mode = try await elecraftProtocol.getMode(vfo: .a)

        #expect(mode == .usb)
    }

    @Test func modeMappings() async throws {
        try await elecraftProtocol.connectAnsweringK2()

        let modeMappings: [(Mode, String)] = [
            (.lsb, "MD1;"),
            (.usb, "MD2;"),
            (.cw, "MD3;"),
            (.fm, "MD4;"),
            (.am, "MD5;"),
            (.cwR, "MD7;"),
        ]
        // DATA / RTTY modes add a DT sub-mode command; see
        // DataModeWireFormatTests.

        for (mode, expectedCmd) in modeMappings {
            await mockTransport.reset()
            await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

            let expectedCommand = expectedCmd.data(using: .ascii)!
            let response = expectedCmd.data(using: .ascii)!
            await mockTransport.setResponse(for: expectedCommand, response: response)

            try await elecraftProtocol.setMode(mode, vfo: .a)

            let writes = await mockTransport.recordedWrites
            #expect(writes.count == 2, "Mode \(mode) failed")

            let command = String(data: writes[0], encoding: .ascii)
            #expect(command == expectedCmd, "Mode \(mode) command mismatch")
        }
    }

    // MARK: - PTT Tests

    @Test func setPTTOn() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        // PTT commands may not get a response
        let expectedCommand = "TX;".data(using: .ascii)!
        await mockTransport.setResponse(for: expectedCommand, response: Data())

        try await elecraftProtocol.setPTT(true)

        let writes = await mockTransport.recordedWrites
        #expect(writes.count == 1)

        let command = String(data: writes[0], encoding: .ascii)
        #expect(command == "TX;")
    }

    @Test func setPTTOff() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        let expectedCommand = "RX;".data(using: .ascii)!
        await mockTransport.setResponse(for: expectedCommand, response: Data())

        try await elecraftProtocol.setPTT(false)

        let writes = await mockTransport.recordedWrites
        #expect(writes.count == 1)

        let command = String(data: writes[0], encoding: .ascii)
        #expect(command == "RX;")
    }

    // MARK: - VFO Tests

    @Test func selectVFO() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        // Select VFO A (FR0 and FT0)
        let frCommand = "FR0;".data(using: .ascii)!
        let frResponse = "FR0;".data(using: .ascii)!
        let ftCommand = "FT0;".data(using: .ascii)!
        let ftResponse = "FT0;".data(using: .ascii)!
        await mockTransport.setResponse(for: frCommand, response: frResponse)
        await mockTransport.setResponse(for: ftCommand, response: ftResponse)

        try await elecraftProtocol.selectVFO(.a)

        let writes = await mockTransport.recordedWrites
        #expect(writes.count == 4)   // FR, ID, FT, ID

        let cmd1 = String(data: writes[0], encoding: .ascii)
        let cmd2 = String(data: writes[2], encoding: .ascii)
        #expect(cmd1 == "FR0;")
        #expect(cmd2 == "FT0;")
    }

    // MARK: - Power Control Tests

    @Test func setPower() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        // 50 W in the K22 form PCnnnr (k3.c:2673-2676): whole watts, r = 1.
        let expectedCommand = "PC0501;".data(using: .ascii)!
        let response = "PC0501;".data(using: .ascii)!
        await mockTransport.setResponse(for: expectedCommand, response: response)

        try await elecraftProtocol.setPower(50)

        let writes = await mockTransport.recordedWrites
        #expect(writes.count == 2)   // command + ID;

        let command = String(data: writes[0], encoding: .ascii)
        #expect(command == "PC0501;")
    }

    @Test func getPower() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        // Query: PC;
        // Response: PC050; (50%)
        let queryCommand = "PC;".data(using: .ascii)!
        let response = "PC050;".data(using: .ascii)!
        await mockTransport.setResponse(for: queryCommand, response: response)

        let power = try await elecraftProtocol.getPower()

        // Full scale is 100W, so 50% = 50W
        #expect(power == 50)
    }

    // MARK: - Split Operation Tests

    @Test func setSplitOn() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        // K3: read FT, enable with FT1 alone, confirm (Hamlib e49e472).
        await mockTransport.setChunkedResponse([
            Data("FT0;".utf8), Self.idReply, Data("FT1;".utf8),
        ])

        try await elecraftProtocol.setSplit(true)

        let writes = await mockTransport.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(writes == ["FT;", "FT1;", "ID;", "FT;"])
    }

    @Test func getSplit() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(for: Self.idQuery, response: Self.idReply)

        // Query: FT;
        // Response: FT1; (split on)
        let queryCommand = "FT;".data(using: .ascii)!
        let response = "FT1;".data(using: .ascii)!
        await mockTransport.setResponse(for: queryCommand, response: response)

        let splitEnabled = try await elecraftProtocol.getSplit()

        #expect(splitEnabled)
    }

    @Test(arguments: [("FT0;", false, "VFOA"), ("FT1;", true, "VFOB")])
    func getSplitRoutingPreservesTransmitVFO(reply: String, enabled: Bool, expectedVFO: String) async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()
        await mockTransport.setResponse(
            for: "FT;".data(using: .ascii)!,
            response: reply.data(using: .ascii)!
        )

        let routing = try await elecraftProtocol.getSplitRouting()

        #expect(routing.enabled == enabled)
        #expect(routing.txVFO == (expectedVFO == "VFOB" ? .b : .a))
    }

    // MARK: - Integration Tests

    @Test func completeWorkflow() async throws {
        try await elecraftProtocol.connectAnsweringK2()
        await mockTransport.reset()

        // Frequency (verified), mode, then PTT (not verified).
        await mockTransport.setChunkedResponse([
            Data("FA00014074000;".utf8), Self.idReply, Data("FA00014230000;".utf8), Self.idReply,
        ])
        try await elecraftProtocol.setFrequency(14_230_000, vfo: .a)
        try await elecraftProtocol.setMode(.usb, vfo: .a)
        await mockTransport.setResponse(for: Data("TX;".utf8), response: Data())
        try await elecraftProtocol.setPTT(true)

        let writes = await mockTransport.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(writes == ["FA;", "FA00014230000;", "ID;", "FA;", "MD2;", "ID;", "TX;"])
    }
}
