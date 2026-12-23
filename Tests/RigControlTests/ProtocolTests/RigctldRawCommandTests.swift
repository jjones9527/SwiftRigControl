import Foundation
import Testing
@testable import RigControl

/// `w` / `W` (Hamlib send_cmd, rigctl_parse.c:5882-6483 at 814b01163).
/// Expected bytes were captured from Hamlib rigctld at SHA=814b01163:
/// `-m 1` (dummy), `-m 2031` (TS-590S) and `-m 3073` (IC-7300) on its
/// simulators.
@Suite struct RigctldRawCommandTests {

    // MARK: - Parser

    @Test func parserTakesTheRestOfTheLineForLowercaseW() throws {
        let parser = RigctldCommandParser()
        #expect(try parser.parse("w FA;") == .sendCommand(command: "FA;", reply: nil))
        #expect(try parser.parse("w xFE xFE x94 xE0 x03 xFD")
                == .sendCommand(command: "xFE xFE x94 xE0 x03 xFD", reply: nil))
        #expect(try parser.parse("\\send_cmd FA;MD;") == .sendCommand(command: "FA;MD;", reply: nil))
        #expect(try parser.parse("W FA; 14") == .sendCommand(command: "FA;", reply: "14"))
        #expect(try parser.parse("\\send_cmd_rx ID; ;") == .sendCommand(command: "ID;", reply: ";"))
        #expect(throws: RigctldCommandParser.ParseError.self) { try parser.parse("w") }
        #expect(throws: RigctldCommandParser.ParseError.self) { try parser.parse("W FA;") }
    }

    @Test func extendedHeaderEchoesTheWholeLine() throws {
        let request = try RigctldRequest.parse("+w xFE xFE x94 xE0 x03 xFD", parser: RigctldCommandParser())
        #expect(request.arguments == ["xFE xFE x94 xE0 x03 xFD"])
    }

    // MARK: - Preparation

    @Test func textGetsRigctldsCarriageReturnExceptOnKenwoodAndYaesu() throws {
        #expect(try RigctldRawCommand(command: "FA;", reply: nil, family: .kenwoodOrYaesu).bytes == Array("FA;".utf8))
        #expect(try RigctldRawCommand(command: "*", reply: nil, family: .text).bytes == [0x2A, 0x0D])
    }

    @Test func icomCommandsAreHexWithFDAppended() throws {
        let command = try RigctldRawCommand(command: "xFExFEx94xE0x03", reply: nil, family: .icom)
        #expect(command.bytes == [0xFE, 0xFE, 0x94, 0xE0, 0x03, 0xFD])
        #expect(command.icomController == 0xE0)
        #expect(try RigctldRawCommand(command: "\\0xFE\\0xFE x94 xE0 x03 xFD", reply: nil, family: .icom).bytes
                == [0xFE, 0xFE, 0x94, 0xE0, 0x03, 0xFD])
        // Bare hex without x is refused (RPRT -1 from rigctld -m 3073).
        #expect(throws: RigctldRawCommandError.self) {
            try RigctldRawCommand(command: "FE FE 94 E0 03 FD", reply: nil, family: .icom)
        }
    }

    @Test func replyLengthMustBeInRange() throws {
        #expect(throws: RigctldRawCommandError.self) { try RigctldRawCommand(command: "FE", reply: "-1", family: .text) }
        #expect(throws: RigctldRawCommandError.self) { try RigctldRawCommand(command: "FE", reply: "600", family: .text) }
        #expect(throws: RigctldRawCommandError.self) { try RigctldRawCommand(command: "FE", reply: "4x", family: .text) }
        #expect(try RigctldRawCommand(command: "FE", reply: ";", family: .text).requestedBytes == nil)
    }

    // MARK: - Replies

    private func reply(_ command: String, _ reply: String? = nil, family: RawCommandFamily,
                       reads: [RigctldRawRead]) async throws -> (String, RigctldProtocol.ReturnCode) {
        let prepared = try RigctldRawCommand(command: command, reply: reply, family: family)
        let result = await prepared.collectReply(family: family, reader: ScriptedReader(reads))
        return (result.text, result.code)
    }

    @Test func kenwoodRepliesEndWithANulPerSemicolon() async throws {
        let one = try await reply("FA;", family: .kenwoodOrYaesu, reads: [.bytes(Array("FA00014074000;".utf8))])
        #expect(one.0 == "FA00014074000;\u{0}")
        let two = try await reply("FA;MD;", family: .kenwoodOrYaesu,
                                  reads: [.bytes(Array("FA00014074000;".utf8)), .bytes(Array("MD1;".utf8))])
        #expect(two.0 == "FA00014074000;\u{0}MD1;\u{0}")
    }

    @Test func unansweredCommandPrintsNothing() async throws {
        let silent = try await reply("ID", family: .kenwoodOrYaesu, reads: [.timeout])
        #expect(silent.0 == "" && silent.1 == .ok)
    }

    @Test func readErrorIsReported() async throws {
        let failed = try await reply("FA;", family: .kenwoodOrYaesu, reads: [.failure(.ioError)])
        #expect(failed.0 == "" && failed.1 == .ioError)
    }

    @Test func textLinesAreReadUntilTheRadioGoesQuiet() async throws {
        let lines = try await reply("?", family: .text,
                                    reads: [.bytes(Array("A\r".utf8)), .bytes(Array("B\r".utf8)), .timeout])
        #expect(lines.0 == "A\r\nB\r\n")
    }

    @Test func aHighByteSwitchesToHex() async throws {
        let binary = try await reply("x00x00x00x00x03", family: .kenwoodOrYaesu, reads: [.bytes([0x01, 0x40, 0x70, 0x00, 0x82])])
        #expect(binary.0 == "\\0x01\\0x40\\0x70\\0x00\\0x82 5\n")
    }

    @Test func icomRepliesAreCollectedForTheControllerAndTheEchoIsDropped() async throws {
        let echo: [UInt8] = [0xFE, 0xFE, 0x94, 0xE0, 0x03, 0xFD]
        let answer: [UInt8] = [0xFE, 0xFE, 0xE0, 0x94, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD]
        let result = try await reply("xFE xFE x94 xE0 x03 xFD", family: .icom, reads: [.bytes(echo), .bytes(answer)])
        #expect(result.0 == "\\0xFE\\0xFE\\0xE0\\0x94\\0x03\\0x00\\0x40\\0x07\\0x14\\0x00\\0xFD 11\n")
    }

    @Test func icomReplyIsCutAtTheRequestedLength() async throws {
        let answer: [UInt8] = [0xFE, 0xFE, 0xE0, 0x94, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD]
        let result = try await reply("xFExFEx94xE0x03xFD", "6", family: .icom, reads: [.bytes(answer)])
        #expect(result.0 == "\\0xFE\\0xFE\\0xE0\\0x94\\0x03\\0x00 6\n")
    }

    // MARK: - Through the handler

    /// `allowsRaw` nil uses the initializer's default (refused).
    private func handler(_ radio: RadioDefinition, allowsRaw: Bool?)
        async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        try await mock.open()
        let handler = allowsRaw.map { RigctldCommandHandler(rigController: rig, allowsRawCommands: $0) }
            ?? RigctldCommandHandler(rigController: rig)
        return (handler, mock)
    }

    private func send(_ line: String, to handler: RigctldCommandHandler) async throws -> String {
        let request = try RigctldRequest.parse(line, parser: RigctldCommandParser())
        return await handler.handle(request).format(request: request, vfoMode: false)
    }

    @Test func dummyEchoesLikeHamlibsDummy() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig, allowsRawCommands: true)
        #expect(try await send("w FE", to: handler) == "FE\r\n\n")
        #expect(try await send("+w FE", to: handler) == "send_cmd: FE\nReply: FE\r\n\nRPRT 0\n")
        #expect(try await send("W FE 1", to: handler) == "FE\r\n")
        #expect(try await send("w FA;", to: handler) == "FA;\r\u{0}")
        #expect(try await send(";w FA;", to: handler) == "send_cmd: FA;;Reply: FA;\r\u{0}RPRT 0\n")
        // Hamlib -m 1 echoes text it cannot decode, too.
        #expect(try await send("w x", to: handler) == "x\r\n\n")
        #expect(try await send("W FE -1", to: handler) == "RPRT -1\n")
    }

    @Test func icomFrameGoesOutAndTheReplyComesBack() async throws {
        let (handler, mock) = try await handler(.Icom.ic7600(), allowsRaw: true)
        let command = Data([0xFE, 0xFE, 0x7A, 0xE0, 0x03, 0xFD])
        await mock.setResponse(for: command, response: Data([0xFE, 0xFE, 0xE0, 0x7A, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD]))
        #expect(try await send("+w xFE xFE x7A xE0 x03", to: handler)
                == "send_cmd: xFE xFE x7A xE0 x03\nReply: \\0xFE\\0xFE\\0xE0\\0x7A\\0x03\\0x00\\0x40\\0x07\\0x14\\0x00\\0xFD 11\nRPRT 0\n")
        #expect(await mock.recordedWrites == [command])
    }

    @Test func kenwoodTextGoesOutAsTyped() async throws {
        let (handler, mock) = try await handler(.Kenwood.ts590SG, allowsRaw: true)
        await mock.setResponse(for: Data("FA;".utf8), response: Data("FA00014074000;".utf8))
        #expect(try await send("w FA;", to: handler) == "FA00014074000;\u{0}")
        #expect(await mock.recordedWrites == [Data("FA;".utf8)])
    }

    @Test func writeFailureIsReportedWithoutAReply() async throws {
        let (handler, mock) = try await handler(.Kenwood.ts590SG, allowsRaw: true)
        await mock.setShouldThrowOnWrite(true)
        #expect(try await send("+w FA;", to: handler) == "send_cmd: FA;\nRPRT -6\n")
    }

    /// Deliberate divergence from rigctld (which always serves w/W): refused
    /// unless the app opts in, and nothing reaches the radio.
    @Test func rawCommandsAreRefusedByDefault() async throws {
        let (handler, mock) = try await handler(.Kenwood.ts590SG, allowsRaw: nil)
        #expect(!handler.allowsRawCommands)
        #expect(try await send("w TX;", to: handler) == "RPRT -11\n")
        #expect(try await send("W FA; 14", to: handler) == "RPRT -11\n")
        #expect(try await send("+w TX;", to: handler) == "send_cmd: TX;\nRPRT -11\n")
        #expect(try await send("\\send_cmd_rx FA; ;", to: handler) == "RPRT -11\n")
        #expect(await mock.recordedWrites.isEmpty)

        let rig = try RigController(radio: .Kenwood.ts590SG, connection: .mock)
        #expect(!RigControlServer(rigController: rig).allowsRawCommands)
    }

    @Test func rawCommandsCanBeRefusedExplicitly() async throws {
        let (handler, mock) = try await handler(.Kenwood.ts590SG, allowsRaw: false)
        #expect(try await send("w TX;", to: handler) == "RPRT -11\n")
        #expect(await mock.recordedWrites.isEmpty)
    }
}

/// Plays back `read_string` results in order, then times out.
private actor ScriptedReader: RigctldRawReader {
    private var reads: [RigctldRawRead]
    init(_ reads: [RigctldRawRead]) { self.reads = reads }
    func readString(max: Int, stopset: [UInt8]) async -> RigctldRawRead {
        reads.isEmpty ? .timeout : reads.removeFirst()
    }
}
