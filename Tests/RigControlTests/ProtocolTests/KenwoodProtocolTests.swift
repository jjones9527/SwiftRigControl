import Testing
@testable import RigControl

/// Protocol-level tests for Kenwood text-based CAT communication
@Suite struct KenwoodProtocolTests {
    var mockTransport: MockTransport
    var kenwoodProtocol: KenwoodProtocol

    init() async throws {
        mockTransport = MockTransport()
        kenwoodProtocol = KenwoodProtocol(
            transport: mockTransport,
            capabilities: .full
        )
    }

    /// Kenwood set commands produce no reply; KenwoodProtocol confirms
    /// each one with `ID;` (Hamlib `kenwood.c:427-443`). Answer it the
    /// way a TS-2000 does. Call after `mockTransport.reset()`, which
    /// clears stubbed responses.
    private func stubIDReply() async {
        await mockTransport.setResponse(for: "ID;".data(using: .ascii)!,
                                        response: "ID019;".data(using: .ascii)!)
    }

    private func sentCommands() async -> [String] {
        await mockTransport.recordedWrites.map { String(data: $0, encoding: .ascii) ?? "" }
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts590S, .Kenwood.ts590SG])
    func antennaSelectionAndReadback(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN210;".utf8))
        try await rig.selectAntenna(2)
        #expect(try await rig.antenna() == 2)
        #expect(await mock.recordedWrites == [Data("AN299;".utf8), Data("ID;".utf8), Data("AN;".utf8)])
        #expect(await rig.capabilities.antennaCount == 2)
    }

    @Test func rigctldTS590AntennaUsesCAT() async throws {
        let rig = try RigController(radio: .Kenwood.ts590SG, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN100;".utf8))
        let handler = RigctldCommandHandler(rigController: rig)
        let set = await handler.handle(.setAntenna(antenna: 1, option: nil))
        let get = await handler.handle(.getAntenna(antenna: 0))
        #expect(set.returnCode == .ok)
        #expect(get.returnCode == .ok)
        #expect(await mock.recordedWrites == [Data("AN199;".utf8), Data("ID;".utf8), Data("AN;".utf8)])
    }

    @Test func ts890AntennaPreservesAllRoutingOptions() async throws {
        let rig = try RigController(radio: .Kenwood.ts890S, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID024;".utf8))
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN2110;".utf8))
        try await rig.selectAntenna(2)
        #expect(try await rig.antenna() == 2)
        #expect(await mock.recordedWrites == [Data("AN2999;".utf8), Data("ID;".utf8), Data("AN;".utf8)])
        #expect(await rig.capabilities.antennaCount == 2)
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN2109;".utf8))
        await #expect(throws: RigError.self) { _ = try await rig.antenna() }
    }

    @Test(arguments: [("CB0;", "AN00499;"), ("CB1;", "AN01499;")])
    func ts990SelectsAntennaForOperatingBand(band: String, expected: String) async throws {
        let rig = try RigController(radio: .Kenwood.ts990S, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("CB;".utf8), response: Data(band.utf8))
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID022;".utf8))
        try await rig.selectAntenna(4)
        #expect(await mock.recordedWrites == [Data("CB;".utf8), Data(expected.utf8), Data("ID;".utf8)])
        #expect(await rig.capabilities.antennaCount == 4)
    }

    @Test func ts990AntennaReadAndInvalidBand() async throws {
        let rig = try RigController(radio: .Kenwood.ts990S, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN01310;".utf8))
        #expect(try await rig.antenna() == 3)
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN01419;".utf8))
        await #expect(throws: RigError.self) { _ = try await rig.antenna() }
        await mock.setResponse(for: Data("CB;".utf8), response: Data("CB2;".utf8))
        await #expect(throws: RigError.self) { try await rig.selectAntenna(2) }
        #expect(await mock.recordedWrites == [Data("AN0;".utf8), Data("AN0;".utf8), Data("CB;".utf8)])
        await #expect(throws: RigError.self) { try await rig.selectAntenna(5) }
        #expect(await mock.recordedWrites == [Data("AN0;".utf8), Data("AN0;".utf8), Data("CB;".utf8)])
    }

    @Test func antennaReadRejectsMalformedResponse() async throws {
        let rig = try RigController(radio: .Kenwood.ts590SG, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN299;".utf8))
        await #expect(throws: RigError.self) { _ = try await rig.antenna() }
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts480SAT, .Kenwood.ts480HX])
    func ts480AntennaSelection(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID020;".utf8))
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN2;".utf8))
        try await rig.selectAntenna(2)
        #expect(try await rig.antenna() == 2)
        #expect(await rig.capabilities.antennaCount == 2)
        #expect(await mock.recordedWrites == [Data("AN2;".utf8), Data("ID;".utf8), Data("AN;".utf8)])
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN20;".utf8))
        await #expect(throws: RigError.self) { _ = try await rig.antenna() }
    }

    @Test func unsupportedKenwoodAntennaDoesNotWrite() async throws {
        let rig = try RigController(radio: .Kenwood.ts850S, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await #expect(throws: RigError.self) { try await rig.selectAntenna(1) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    // MARK: - Connection Tests

    @Test func connect() async throws {
        // Mock AI0; response (auto-info disable)
        let aiCommand = "AI0;".data(using: .ascii)!
        let aiResponse = "AI0;".data(using: .ascii)!
        await mockTransport.setResponse(for: aiCommand, response: aiResponse)

        try await kenwoodProtocol.connect()

        let writes = await mockTransport.recordedWrites
        #expect(writes.count == 1)

        let command = String(data: writes[0], encoding: .ascii)
        #expect(command == "AI0;")
    }

    // MARK: - Frequency Tests

    @Test func setFrequency() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        // Expected command: FA00014230000; (14.230 MHz)

        try await kenwoodProtocol.setFrequency(14_230_000, vfo: .a)

        #expect(await sentCommands() == ["FA00014230000;", "ID;"])
    }

    @Test func getFrequency() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        let queryCommand = "FA;".data(using: .ascii)!
        let response = "FA00014230000;".data(using: .ascii)!
        await mockTransport.setResponse(for: queryCommand, response: response)

        let freq = try await kenwoodProtocol.getFrequency(vfo: .a)

        #expect(freq == 14_230_000)
    }

    @Test func setFrequencyVFOB() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
    // MARK: - Mode Tests

        try await kenwoodProtocol.setFrequency(7_100_000, vfo: .b)

        #expect(await sentCommands() == ["FB00007100000;", "ID;"])
    }

    @Test func setMode() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()

        try await kenwoodProtocol.setMode(.usb, vfo: .a)

        #expect(await sentCommands() == ["MD2;", "ID;"])
    }

    @Test func getMode() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        let queryCommand = "MD;".data(using: .ascii)!
        let response = "MD2;".data(using: .ascii)!
        await mockTransport.setResponse(for: queryCommand, response: response)

        let mode = try await kenwoodProtocol.getMode(vfo: .a)

        #expect(mode == .usb)
    }

    @Test func splitModeTemporarilySelectsAndRestoresReceiveVFO() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()

        var ifResponse = Array(repeating: Character("0"), count: 33)
        ifResponse[0] = "I"
        ifResponse[1] = "F"
        ifResponse[30] = "0"
        let ifData = String(ifResponse).data(using: .ascii)! + Data(";".utf8)
        await mockTransport.setResponse(for: Data("IF;".utf8), response: ifData)
        await mockTransport.setResponse(for: Data("MD;".utf8), response: Data("MD2;".utf8))

        try await kenwoodProtocol.setSplitMode(.usb)

        #expect(await sentCommands() == [
            "IF;", "FR1;", "ID;", "MD2;", "ID;", "FR0;", "ID;"
        ])
    }

    @Test func splitModeReadRestoresReceiveVFOAfterMalformedReply() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()

        var ifResponse = Array(repeating: Character("0"), count: 33)
        ifResponse[0] = "I"
        ifResponse[1] = "F"
        let ifData = String(ifResponse).data(using: .ascii)! + Data(";".utf8)
        await mockTransport.setResponse(for: Data("IF;".utf8), response: ifData)
        await mockTransport.setResponse(for: Data("MD;".utf8), response: Data("MDx;".utf8))

        await #expect(throws: (any Error).self) { _ = try await kenwoodProtocol.getSplitMode() }

        // The temporary FR1 must be undone even though the read failed.
        let sent = await sentCommands()
        #expect(sent.first == "IF;")
        #expect(sent.contains("FR1;"))
        #expect(sent.filter { $0 != "ID;" }.last == "FR0;")
    }

    @Test func modeMappings() async throws {
        // Shared Kenwood table, Hamlib `rigs/kenwood/kenwood.c`
        // `kenwood_mode_table` (lines 142-168). `.standard` style
        // radios have no DATA modes (see KenwoodModeStyleTests).
        try await kenwoodProtocol.connect()

        let modeMappings: [(Mode, String)] = [
            (.lsb, "MD1;"),
            (.usb, "MD2;"),
            (.cw, "MD3;"),
            (.fm, "MD4;"),
            (.am, "MD5;"),
            (.rtty, "MD6;"),
            (.cwR, "MD7;"),
            // 8 = RIG_MODE_NONE (TUNE) — no direct Mode equivalent.
            (.rttyR, "MD9;"),
        ]

        for (mode, expectedCmd) in modeMappings {
            await mockTransport.reset()
            await stubIDReply()

            try await kenwoodProtocol.setMode(mode, vfo: .a)

            #expect(await sentCommands() == [expectedCmd, "ID;"], "Mode \(mode) command mismatch")
        }
    }

    // MARK: - PTT Tests

    @Test func setPTTOn() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        // Kenwood PTT-on is bare `TX;` per Hamlib `kenwood_set_ptt`.
        // (Pre-fix code sent `TX1;` which means "PTT via data port"
        // — also a keying command, but not the canonical form.)
        let expectedCommand = "TX;".data(using: .ascii)!
        await mockTransport.setResponse(for: expectedCommand, response: Data())

        try await kenwoodProtocol.setPTT(true)

        let writes = await mockTransport.recordedWrites
        #expect(writes.count == 1)

        let command = String(data: writes[0], encoding: .ascii)
        #expect(command == "TX;")
    }

    @Test func setPTTOff() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        // Kenwood PTT-off is bare `RX;` per Hamlib `kenwood_set_ptt`.
        // (Pre-fix code sent `TX0;` which on Kenwood actually means
        // "PTT on via mic port" — the exact opposite of RX. This
        // was the most dangerous of the audited PTT bugs.)
        let expectedCommand = "RX;".data(using: .ascii)!
        await mockTransport.setResponse(for: expectedCommand, response: Data())

        try await kenwoodProtocol.setPTT(false)

        let writes = await mockTransport.recordedWrites
        #expect(writes.count == 1)

        let command = String(data: writes[0], encoding: .ascii)
        #expect(command == "RX;")
    }

    @Test func getPTT() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        // PTT is read from the `IF;` response byte 28 per Hamlib
        // `kenwood_get_ptt`. Pre-fix code queried `TX;` which on
        // Kenwood *sets* PTT — every poll would key the radio.
        let queryCommand = "IF;".data(using: .ascii)!

        // 37-char IF response with byte 28 = '1' (transmitting).
        var chars = Array(repeating: Character("0"), count: 37)
        chars[0] = "I"; chars[1] = "F"; chars[28] = "1"
        let response = (String(chars) + ";").data(using: .ascii)!
        await mockTransport.setResponse(for: queryCommand, response: response)

        let enabled = try await kenwoodProtocol.getPTT()

        #expect(enabled)
    }

    // MARK: - VFO Tests

    @Test func selectVFO() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        // Select VFO A (FR0) - Kenwood uses FR instead of FT for VFO selection

        try await kenwoodProtocol.selectVFO(.a)

        #expect(await sentCommands() == ["FR0;", "ID;"])
    }

    @Test func selectVFOB() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        // Select VFO B (FR1) - Different from Yaesu/Elecraft which use FT
    // MARK: - Power Control Tests

        try await kenwoodProtocol.selectVFO(.b)

        #expect(await sentCommands() == ["FR1;", "ID;"])
    }

    @Test func setPower() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()

        try await kenwoodProtocol.setPower(50)

        #expect(await sentCommands() == ["PC050;", "ID;"])
    }

    @Test func getPower() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        let queryCommand = "PC;".data(using: .ascii)!
        let response = "PC050;".data(using: .ascii)!
        await mockTransport.setResponse(for: queryCommand, response: response)

        let power = try await kenwoodProtocol.getPower()

        #expect(power == 50)
    }

    @Test func powerConversion() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        // Test with 200W radio (TS-990S) - 100W should be 50%
        let protocol200W = KenwoodProtocol(
            transport: mockTransport,
            capabilities: RigCapabilities(
                hasVFOB: true,
                hasSplit: true,
                powerControl: true,
                maxPower: 200,
                supportedModes: [.lsb, .usb],
                frequencyRange: FrequencyRange(min: 30_000, max: 60_000_000),
                hasDualReceiver: false,
                hasATU: true
            )
        )

        // PC is watts (kenwood.c:3459): 100 W on a 200 W radio is PC100,
        // not the PC050 (50%) sent through v1.3.1.
        await stubIDReply()

        try await protocol200W.setPower(100)

        let writes = await mockTransport.recordedWrites
        let command = String(data: writes[0], encoding: .ascii)
        #expect(command == "PC100;")
    }

    // MARK: - Split Operation Tests

    @Test func setSplitOn() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        // Kenwood uses FT1 for split on

        try await kenwoodProtocol.setSplit(true)

        #expect(await sentCommands() == ["FT1;", "ID;"])
    }

    @Test func setSplitOff() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()

        try await kenwoodProtocol.setSplit(false)

        #expect(await sentCommands() == ["FT0;", "ID;"])
    }

    @Test func getSplit() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        let queryCommand = Data("IF;".utf8)
        var status = Array(repeating: Character("0"), count: 37)
        status[0] = "I"
        status[1] = "F"
        status[32] = "1"
        let response = Data((String(status) + ";").utf8)
        await mockTransport.setResponse(for: queryCommand, response: response)

        let splitEnabled = try await kenwoodProtocol.getSplit()

        #expect(splitEnabled)
    }

    @Test func getSplitRoutingUsesIFStatus() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        var response = Array(repeating: Character("0"), count: 33)
        response[0] = "I"
        response[1] = "F"
        response[28] = "0"
        response[30] = "0"
        response[32] = "1"
        await mockTransport.setResponse(
            for: Data("IF;".utf8),
            response: Data((String(response) + ";").utf8)
        )

        let routing = try await kenwoodProtocol.getSplitRouting()

        #expect(routing.enabled)
        #expect(routing.txVFO == .b)
    }

    @Test func getSplitRoutingReportsReceiveVFOWhenSplitIsOff() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()

        var response = Array(repeating: Character("0"), count: 33)
        response[0] = "I"
        response[1] = "F"
        response[30] = "1"
        response[32] = "0"
        await mockTransport.setResponse(
            for: Data("IF;".utf8),
            response: Data((String(response) + ";").utf8)
        )

        let routing = try await kenwoodProtocol.getSplitRouting()

        #expect(!routing.enabled)
        #expect(routing.txVFO == .b)
    }

    @Test func ts990SplitRoutingUsesMainSubAndTB() async throws {
        let radio = try RigController(radio: .Kenwood.ts990S, connection: .mock)
        try await radio.connect()
        let mock = try #require(await radio.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("CB;".utf8), response: Data("CB0;".utf8))
        await mock.setResponse(for: Data("TB;".utf8), response: Data("TB1;".utf8))

        let kenwood = try #require(await radio.rawProtocol as? KenwoodProtocol)
        let routing = try await kenwood.getSplitRouting()

        #expect(routing.enabled)
        #expect(routing.txVFO == .sub)
        #expect(await mock.recordedWrites == [Data("TB;".utf8)])
    }

    @Test func rigctldGetSplitVFOReportsKenwoodTransmitVFO() async throws {
        let radio = try RigController(radio: .Kenwood.ts590SG, connection: .mock)
        try await radio.connect()
        let mock = try #require(await radio.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()

        var response = Array(repeating: Character("0"), count: 33)
        response[0] = "I"
        response[1] = "F"
        response[30] = "0"
        response[32] = "1"
        await mock.setResponse(
            for: Data("IF;".utf8),
            response: Data((String(response) + ";").utf8)
        )

        let handler = RigctldCommandHandler(rigController: radio)
        let result = await handler.handle(.getSplitVFO)

        #expect(result.returnCode == .ok)
        #expect(result.data == ["1", "VFOB"])
        #expect(await mock.recordedWrites == [Data("IF;".utf8)])
    }

    // MARK: - Integration Tests

    @Test func completeWorkflow() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()

        try await kenwoodProtocol.setFrequency(14_230_000, vfo: .a)
        try await kenwoodProtocol.setMode(.usb, vfo: .a)
        // PTT is bare `TX;` per Hamlib canonical form, without ID;
        // verification (unchanged; see setPTT).
        try await kenwoodProtocol.setPTT(true)

        #expect(await sentCommands() == [
            "FA00014230000;", "ID;",
            "MD2;", "ID;",
            "TX;",
        ])
    }

    @Test func splitOperationWorkflow() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()

        try await kenwoodProtocol.setSplit(true)
        try await kenwoodProtocol.setFrequency(14_230_000, vfo: .a)
        try await kenwoodProtocol.setFrequency(14_235_000, vfo: .b)
        // Kenwood uses FR0 to select VFO A for receive.
        try await kenwoodProtocol.selectVFO(.a)

        #expect(await sentCommands() == [
            "FT1;", "ID;",            // Split on
            "FA00014230000;", "ID;",  // RX freq
            "FB00014235000;", "ID;",  // TX freq
            "FR0;", "ID;",            // Select VFO A
        ])
    }

    @Test func dualReceiverRadio() async throws {
        // Test TS-890S which has dual receivers
        let dualRxProtocol = KenwoodProtocol(
            transport: mockTransport,
            capabilities: RigCapabilities(
                hasVFOB: true,
                hasSplit: true,
                powerControl: true,
                maxPower: 100,
                supportedModes: [.lsb, .usb, .cw, .fm, .am],
                frequencyRange: FrequencyRange(min: 30_000, max: 60_000_000),
                hasDualReceiver: true,
                hasATU: true
            )
        )

        try await dualRxProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()

        // Main receiver (VFO A) to 14.230 MHz, sub (VFO B) to 7.100 MHz.
        try await dualRxProtocol.setFrequency(14_230_000, vfo: .a)
        try await dualRxProtocol.setFrequency(7_100_000, vfo: .b)

        #expect(await sentCommands() == [
            "FA00014230000;", "ID;",
            "FB00007100000;", "ID;",
        ])
    }

    // MARK: - VFO operations (v1.1 parity)

    @Test func vfoOpStepUp() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        try await kenwoodProtocol.performVFOOperation(.stepUp)

        #expect(await sentCommands() == ["UP;", "ID;"])
    }

    @Test func vfoOpBandDown() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        try await kenwoodProtocol.performVFOOperation(.bandDown)

        let writes = await mockTransport.recordedWrites
        #expect(String(data: writes[0], encoding: .ascii) == "BD;")
    }

    @Test func vfoOpCopyVFOSendsVV() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        try await kenwoodProtocol.performVFOOperation(.copyVFO)

        // kenwood_vfo_op: RIG_OP_CPY -> "VV" (kenwood.c:6405).
        let writes = await mockTransport.recordedWrites
        #expect(String(data: writes[0], encoding: .ascii) == "VV;")
    }

    @Test(arguments: [VFOOperation.memoryToVFO, .memoryClear, .vfoToMemory, .toggle])
    func vfoOpWithoutHamlibEquivalentWritesNothing(op: VFOOperation) async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        // Hamlib returns -RIG_EINVAL; bare MC/MR were never valid set forms.
        await #expect(throws: RigError.self) { try await kenwoodProtocol.performVFOOperation(op) }
        #expect(await mockTransport.recordedWrites.isEmpty)
    }

    @Test func vfoOpTune() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        try await kenwoodProtocol.performVFOOperation(.tune)

        let writes = await mockTransport.recordedWrites
        #expect(String(data: writes[0], encoding: .ascii) == "AC111;")
    }

    @Test func vfoOpUnsupportedExchangeThrows() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await #expect(throws: RigError.self) {
            try await kenwoodProtocol.performVFOOperation(.exchange)
        }
    }

    // MARK: - Function toggles (v1.1 parity)

    @Test func setFunctionCompressorOn() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        try await kenwoodProtocol.setFunction(.compressor, enabled: true)

        #expect(String(data: await mockTransport.recordedWrites[0], encoding: .ascii) == "PR1;")
    }

    @Test func setFunctionTunerOff() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        try await kenwoodProtocol.setFunction(.tuner, enabled: false)

        // Hamlib kenwood_set_func RIG_FUNC_TUNER: "AC1%c0". Through v1.3.1
        // off sent AC110, which is Hamlib's "on", and on sent AC111,
        // which starts a tune cycle.
        #expect(String(data: await mockTransport.recordedWrites[0], encoding: .ascii) == "AC100;")
    }

    @Test func setFunctionTunerOnDoesNotStartATune() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await stubIDReply()
        try await kenwoodProtocol.setFunction(.tuner, enabled: true)

        #expect(String(data: await mockTransport.recordedWrites[0], encoding: .ascii) == "AC110;")
    }

    @Test func getFunctionLockReturnsTrue() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        let query = "LK;".data(using: .ascii)!
        let response = "LK1;".data(using: .ascii)!
        await mockTransport.setResponse(for: query, response: response)

        let on = try await kenwoodProtocol.getFunction(.lock)
        #expect(on == true)
    }

    @Test func setFunctionSatModeUnsupported() async throws {
        try await kenwoodProtocol.connect()
        await mockTransport.reset()
        await #expect(throws: RigError.self) {
            try await kenwoodProtocol.setFunction(.satelliteMode, enabled: true)
        }
    }
}
