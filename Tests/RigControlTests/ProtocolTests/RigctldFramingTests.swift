import Foundation
import Testing
@testable import RigControl

/// rigctld reply framing and per-connection VFO mode, matching Hamlib
/// rigctld (rigctl_parse.c:1556-1590, 2587-2631, 2757-2777; rigctld.c:1286).
/// Shapes were captured from Hamlib 49d0aeb with Scripts/hamlib-bridge-diff.py.
@Suite struct RigctldFramingTests {

    private func session() async throws -> (RigctldCommandHandler, RigctldCommandParser) {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        return (RigctldCommandHandler(rigController: rig), RigctldCommandParser())
    }

    private func reply(_ line: String, vfoMode: Bool = false) async throws -> String {
        let (handler, parser) = try await session()
        let request = try RigctldRequest.parse(line, parser: parser)
        return await handler.handle(request.command).format(request: request, vfoMode: vfoMode)
    }

    @Test func gettersPrintValuesWithoutRPRT() async throws {
        for line in ["f", "m", "\\get_powerstat"] {
            let text = try await reply(line)
            #expect(!text.isEmpty && !text.contains("RPRT"), "\(line)")
        }
    }

    @Test func settersAndNonOutputCommandsEndWithRPRT() async throws {
        #expect(try await reply("F 14074000") == "RPRT 0\n")
        #expect(try await reply("\\get_lock_mode") == "0\nRPRT 0\n")
    }

    @Test func plusPrefixGivesLabeledExtendedReply() async throws {
        let text = try await reply("+m")
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.first == "get_mode:")
        #expect(lines.count == 4)
        #expect(lines[1].hasPrefix("Mode: "))
        #expect(lines[2].hasPrefix("Passband: "))
        #expect(lines[3] == "RPRT 0")
        #expect(try await reply("+F 14074000") == "set_freq: 14074000\nRPRT 0\n")
    }

    @Test func punctuationPrefixIsTheSeparator() async throws {
        #expect(try await reply(";F 14074000") == "set_freq: 14074000;RPRT 0\n")
        let text = try await reply("|f")
        #expect(text.hasPrefix("get_freq:|Frequency: "))
        #expect(text.hasSuffix("|RPRT 0\n"))
    }

    @Test func levelValuesAreUnlabeledInExtendedMode() async throws {
        let text = try await reply("+l AF")
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.first == "get_level: AF")
        #expect(lines.count == 3 && !lines[1].contains(":"))
    }

    @Test func errorsPrintTheHeaderThenTheCode() async throws {
        let text = try await reply("+\\get_dcd")
        #expect(text == "get_dcd:\nRPRT -11\n")
    }

    @Test func vfoModeHeaderNamesTheVFO() async throws {
        #expect(try await reply("+F VFOA 14074000", vfoMode: true) == "set_freq: VFOA:14074000\nRPRT 0\n")
    }

    @Test func setVFOKeepsItsArgument() async throws {
        #expect(try await reply("+V VFOB") == "set_vfo: VFOB\nRPRT 0\n")
    }

    // MARK: - Per-connection vfo_opt over the network

    @Test func chkVFODefaultsOffAndSetVFOOptIsPerConnection() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        let first = try await TestClient.connect(port: port)
        let second = try await TestClient.connect(port: port)
        #expect(try await first.request("\\chk_vfo", lines: 1) == "0\n")
        #expect(try await first.request("\\set_vfo_opt 1") == "RPRT 0\n")
        #expect(try await first.request("\\chk_vfo", lines: 1) == "1\n")
        #expect(try await first.request("+\\chk_vfo", lines: 1) == "ChkVFO: 1\n")
        // The other client keeps the server default.
        #expect(try await second.request("\\chk_vfo", lines: 1) == "0\n")
        first.close()
        second.close()
    }

    @Test func vfoModeServerStartsConnectionsInVFOMode() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig, vfoMode: true)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        #expect(try await client.request("\\chk_vfo", lines: 1) == "1\n")
        client.close()
    }

    // MARK: - dump_state masks

    @Test func functionMaskFollowsTheRadio() async throws {
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let mask = await handler.hamlibFunctionMasks().set
        #expect(mask & (1 << 1) != 0)      // NB: IcomCIVProtocol serves it
        #expect(mask != 0x1000)            // no longer the fixed placeholder
        let caps = await rig.capabilities
        for function in caps.supportedFunctions {
            let bit = try #require(RigctldCommandHandler.hamlibFunctionBit(function))
            #expect(mask & (UInt64(1) << UInt64(bit)) != 0, "\(function)")
        }
    }

    @Test func levelMaskOmitsMetersFromSetAndUnsupportedFromGet() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let masks = await RigctldCommandHandler(rigController: rig).hamlibLevelMasks()
        #expect(masks.set & (1 << 30) == 0)                    // STRENGTH is read-only
        #expect(masks.get != 0xffffffff)
        #expect(masks.set & ~masks.get == 0)                   // every settable level is readable
    }

    /// `\get_vfo_list` as Hamlib c615128f2 prints it: each name followed by
    /// a space, then only the separator (`rigctl_parse.c:3490@c615128f2`, `"%s%c"`
    /// since `11a3d065b`, which dropped the extra `\n` `67fb464` had added).
    /// Bytes captured from `rigctld -m 1` at c615128f2: plain `… MEM \n`,
    /// `+` `VFOs: … MEM \nRPRT 0\n`, `;` `… MEM ;RPRT 0\n`, `,` `… MEM ,RPRT 0\n`.
    @Test func vfoListEndsLikeHamlib() async throws {
        #expect(try await reply("\\get_vfo_list") == "VFOA VFOB \n")
        #expect(try await reply("+\\get_vfo_list") == "get_vfo_list:\nVFOs: VFOA VFOB \nRPRT 0\n")
        #expect(try await reply(";\\get_vfo_list") == "get_vfo_list:;VFOs: VFOA VFOB ;RPRT 0\n")
        #expect(try await reply(",\\get_vfo_list") == "get_vfo_list:,VFOs: VFOA VFOB ,RPRT 0\n")
    }
}
