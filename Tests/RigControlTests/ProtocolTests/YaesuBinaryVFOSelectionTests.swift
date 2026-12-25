import Foundation
import Testing
@testable import RigControl

/// Select-operate-restore for frequency and mode on the non-targetable
/// binary-CAT Yaesus (FT-817/818/857/897, FT-100), as Hamlib's `src/rig.c`
/// generic path (upstream `ba5c3640c`, rig.c:2977-3017, 3332-3381,
/// 3640-3708, 3866-3900). Definition-only radios: mock-tested only.
@Suite struct YaesuBinaryVFOSelectionTests {

    static let eeprom55 = Data([0x00, 0x55, 0x00, 0x00, 0xBB])
    static let eeprom68 = Data([0x00, 0x68, 0x00, 0x00, 0xBB])
    static let toggle = Data([0x00, 0x00, 0x00, 0x00, 0x81])
    static let readFreqMode = Data([0x00, 0x00, 0x00, 0x00, 0x03])
    /// 14.230 MHz, `01 42 30 00 01` (ft817_set_freq, BCD-BE 10 Hz units).
    static let set14230 = Data([0x01, 0x42, 0x30, 0x00, 0x01])

    private func makePortable(_ selection: YaesuPortableVFOSelection, on vfo: VFO = .a,
                              eepromFails: Bool = false) async throws -> (FakePortableYaesu, YaesuPortableCAT) {
        let radio = FakePortableYaesu(vfo: vfo, eepromFails: eepromFails)
        let proto = YaesuPortableCAT(transport: radio, capabilities: .full, vfoSelection: selection)
        try await proto.connect()
        return (radio, proto)
    }

    // MARK: - FT-817 / FT-818 (EEPROM 0x55)

    @Test func ft817SetFrequencyOnOtherVFOSelectsWritesAndRestores() async throws {
        let (radio, proto) = try await makePortable(.ft817)
        try await proto.setFrequency(14_230_000, vfo: .b)
        // ft817_set_vfo (ft817.c:1474-1499) twice: read, toggle; write; read, toggle.
        #expect(await radio.writes == [Self.eeprom55, Self.toggle, Self.set14230, Self.eeprom55, Self.toggle])
        #expect(await radio.vfo == .a)
        #expect(await radio.frequency[.b] == 14_230_000)
        #expect(await radio.frequency[.a] == 7_074_000)
    }

    @Test func ft817SetFrequencyOnSelectedVFOOnlyReads() async throws {
        let (radio, proto) = try await makePortable(.ft817, on: .b)
        try await proto.setFrequency(14_230_000, vfo: .sub)
        #expect(await radio.writes == [Self.eeprom55, Self.set14230])
        #expect(await radio.frequency[.b] == 14_230_000)
    }

    @Test func ft817ReadsOtherVFOFrequencyAndMode() async throws {
        let (radio, proto) = try await makePortable(.ft817)
        #expect(try await proto.getFrequency(vfo: .b) == 14_074_000)
        #expect(try await proto.getMode(vfo: .b) == .cw)
        #expect(try await proto.getMode(vfo: .a) == .usb)
        #expect(await radio.vfo == .a)
        #expect(await radio.writes.prefix(5) == [Self.eeprom55, Self.toggle, Self.readFreqMode, Self.eeprom55, Self.toggle])
    }

    @Test func ft817SetModeOnOtherVFO() async throws {
        let (radio, proto) = try await makePortable(.ft817, on: .b)
        try await proto.setMode(.lsb, vfo: .a)
        #expect(await radio.writes == [Self.eeprom55, Self.toggle, Data([0x00, 0, 0, 0, 0x07]), Self.eeprom55, Self.toggle])
        #expect(await radio.mode[.a] == 0x00)
        #expect(await radio.vfo == .b)
    }

    @Test func ft817RestoresAfterAFailedWriteAndReportsTheWriteError() async throws {
        let (radio, proto) = try await makePortable(.ft817)
        await radio.setFailFrequencyWrite(true)
        await #expect(throws: RigError.timeout) { try await proto.setFrequency(14_230_000, vfo: .b) }
        #expect(await radio.vfo == .a)
        #expect(await radio.writes == [Self.eeprom55, Self.toggle, Self.set14230, Self.eeprom55, Self.toggle])
    }

    @Test func ft817FailedVFOReadWritesNothing() async throws {
        // ft817_get_vfo returns -RIG_EPROTO (ft817.c:1457-1460).
        let (radio, proto) = try await makePortable(.ft817, eepromFails: true)
        await #expect(throws: RigError.self) { try await proto.setFrequency(14_230_000, vfo: .b) }
        #expect(await radio.writes == [Self.eeprom55])
    }

    @Test func ft817SelectVFOTogglesOnlyWhenNeeded() async throws {
        let (radio, proto) = try await makePortable(.ft817)
        try await proto.selectVFO(.b)
        try await proto.selectVFO(.b)
        #expect(await radio.writes == [Self.eeprom55, Self.toggle, Self.eeprom55])
        #expect(await radio.vfo == .b)
        #expect(try await proto.selectedVFO() == .b)
    }

    @Test func rigctldCurrentVFORequestSkipsSelection() async throws {
        // No VFO token = RIG_VFO_CURR: straight to the backend.
        let (radio, proto) = try await makePortable(.ft817, on: .b)
        try await IcomCIVProtocol.$requestTargetsCurrentVFO.withValue(true) {
            try await proto.setFrequency(14_230_000, vfo: .a)
        }
        #expect(await radio.writes == [Self.set14230])
        #expect(await radio.frequency[.b] == 14_230_000)
    }

    @Test func splitFrequencyStillWritesTheToggledVFO() async throws {
        // rig_set_split_freq: toggle, set_freq(RIG_VFO_CURR), toggle.
        let (radio, proto) = try await makePortable(.ft817)
        try await proto.setSplitFrequencyByToggling(14_230_000)
        #expect(await radio.writes == [Data([0, 0, 0, 0, 0x02]), Self.toggle, Self.set14230, Self.toggle])
        #expect(await radio.frequency[.b] == 14_230_000)
        #expect(await radio.vfo == .a)
    }

    // MARK: - FT-857 / FT-897D (EEPROM 0x68)

    @Test func ft857UsesEEPROM68() async throws {
        let (radio, proto) = try await makePortable(.ft857)
        try await proto.setFrequency(14_230_000, vfo: .b)
        #expect(await radio.writes == [Self.eeprom68, Self.toggle, Self.set14230, Self.eeprom68, Self.toggle])
        #expect(await radio.vfo == .a)
    }

    @Test func ft857FallsBackToLastKnownVFOWhenEEPROMIsUnreadable() async throws {
        // ft857_get_vfo (ft857.c:697-709): after a failed read, answer the
        // cached VFO and stop reading.
        let (radio, proto) = try await makePortable(.ft857, eepromFails: true)
        try await proto.setFrequency(14_230_000, vfo: .b)
        try await proto.setFrequency(14_230_000, vfo: .a)
        #expect(await radio.writes == [Self.eeprom68, Self.toggle, Self.set14230, Self.toggle, Self.set14230])
        #expect(await radio.frequency[.b] == 14_230_000)
        #expect(await radio.vfo == .a)
    }

    // MARK: - FT-897 (no VFO read)

    @Test func ft897ActsOnSelectedVFOForAAndRefusesB() async throws {
        let (radio, proto) = try await makePortable(.currentOnly)
        try await proto.setFrequency(14_230_000, vfo: .a)
        await #expect(throws: RigError.self) { _ = try await proto.getFrequency(vfo: .b) }
        await #expect(throws: RigError.self) { try await proto.setMode(.usb, vfo: .sub) }
        await #expect(throws: RigError.self) { _ = try await proto.selectedVFO() }
        #expect(await radio.writes == [Self.set14230])
    }

    @Test func factoriesUseHamlibsVFOAccess() async throws {
        let expected: [(RadioDefinition, YaesuPortableVFOSelection)] = [
            (RadioDefinition.Yaesu.ft817, .ft817), (RadioDefinition.Yaesu.ft818, .ft817), (RadioDefinition.Yaesu.ft857, .ft857),
            (RadioDefinition.Yaesu.ft857D, .ft857), (RadioDefinition.Yaesu.ft897D, .ft857), (RadioDefinition.Yaesu.ft897, .currentOnly),
        ]
        for (definition, selection) in expected {
            let proto = try #require(definition.protocolFactory(MockTransport()) as? YaesuPortableCAT)
            #expect(await proto.vfoSelection == selection, "\(definition.model)")
        }
    }

    // MARK: - FT-100

    static let ft100Flags = Data([0x00, 0x00, 0x00, 0x01, 0xFA])
    static let ft100SelectA = Data([0x00, 0x00, 0x00, 0x00, 0x05])
    static let ft100SelectB = Data([0x00, 0x00, 0x00, 0x01, 0x05])
    static let ft100Status = Data([0x00, 0x00, 0x00, 0x00, 0x10])

    private func makeFT100(on vfo: VFO = .a) async throws -> (FakeFT100, YaesuFT100CAT) {
        let radio = FakeFT100(vfo: vfo)
        let proto = YaesuFT100CAT(transport: radio, capabilities: .full)
        try await proto.connect()
        return (radio, proto)
    }

    @Test func ft100SetFrequencyOnOtherVFOSelectsWritesAndRestores() async throws {
        let (radio, proto) = try await makeFT100()
        try await proto.setFrequency(14_230_000, vfo: .b)
        // ft100_get_vfo (flags), ft100_set_vfo(B), set_freq, ft100_set_vfo(A).
        #expect(await radio.writes == [Self.ft100Flags, Self.ft100SelectB, Data([0x00, 0x30, 0x42, 0x01, 0x0A]), Self.ft100SelectA])
        #expect(await radio.frequency[.b] == 14_230_000)
        #expect(await radio.vfo == .a)
    }

    @Test func ft100ReadsOtherVFOAndRestores() async throws {
        let (radio, proto) = try await makeFT100(on: .b)
        #expect(try await proto.getFrequency(vfo: .a) == 7_074_000)
        #expect(await radio.writes == [Self.ft100Flags, Self.ft100SelectA, Self.ft100Status, Self.ft100SelectB])
        #expect(await radio.vfo == .b)
        #expect(try await proto.selectedVFO() == .b)
    }

    @Test func ft100SelectedVFOSendsNoSelect() async throws {
        let (radio, proto) = try await makeFT100()
        #expect(try await proto.getFrequency(vfo: .a) == 7_074_000)
        #expect(await radio.writes == [Self.ft100Flags, Self.ft100Status])
    }
}

// MARK: - Fakes

/// FT-817/857-style radio: EEPROM VFO bit, `81` toggle, ACKed sets, `03` reads.
actor FakePortableYaesu: SerialTransport {
    private(set) var vfo: VFO
    private(set) var frequency: [VFO: UInt64] = [.a: 7_074_000, .b: 14_074_000]
    private(set) var mode: [VFO: UInt8] = [.a: 0x01, .b: 0x02]
    private(set) var writes: [Data] = []
    private let eepromFails: Bool
    private var failFrequencyWrite = false
    private var buffer = Data()
    private var opened = false

    init(vfo: VFO, eepromFails: Bool) {
        self.vfo = vfo
        self.eepromFails = eepromFails
    }

    func setFailFrequencyWrite(_ fail: Bool) { failFrequencyWrite = fail }

    var isOpen: Bool { opened }
    func open() async throws { opened = true }
    func close() async { opened = false }
    func flush() async throws { buffer.removeAll() }
    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}

    func write(_ data: Data) async throws {
        writes.append(data)
        let bytes = [UInt8](data)
        switch bytes[4] {
        case 0xBB:
            if !eepromFails { buffer.append(contentsOf: [vfo == .b ? 0x01 : 0x00, 0x00]) }
        case 0x81:
            vfo = vfo == .a ? .b : .a
            buffer.append(0x00)
        case 0x01:
            guard !failFrequencyWrite else { return }
            let bcd = try YaesuBinaryFrame.decodeBCDBigEndian8(data[0..<4])
            frequency[vfo] = bcd * 10
            buffer.append(0x00)
        case 0x07:
            mode[vfo] = bytes[0]
            buffer.append(0x00)
        case 0x03:
            buffer.append(contentsOf: YaesuBinaryFrame.encodeBCDBigEndian8(frequency[vfo]! / 10))
            buffer.append(mode[vfo]!)
        default:
            buffer.append(0x00)
        }
    }

    func read(timeout: TimeInterval) async throws -> Data {
        guard !buffer.isEmpty else { throw RigError.timeout }
        defer { buffer.removeAll() }
        return buffer
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await read(timeout: timeout)
    }
}

/// FT-100: direct VFO selects (`05`), flags block (`FA`), status block (`10`).
actor FakeFT100: SerialTransport {
    private(set) var vfo: VFO
    private(set) var frequency: [VFO: UInt64] = [.a: 7_074_000, .b: 14_074_000]
    private(set) var writes: [Data] = []
    private var buffer = Data()
    private var opened = false

    init(vfo: VFO) { self.vfo = vfo }

    var isOpen: Bool { opened }
    func open() async throws { opened = true }
    func close() async { opened = false }
    func flush() async throws { buffer.removeAll() }
    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}

    func write(_ data: Data) async throws {
        writes.append(data)
        let bytes = [UInt8](data)
        switch bytes[4] {
        case 0x05:
            vfo = bytes[3] == 0x01 ? .b : .a
        case 0x0A:
            // Little-endian BCD, 10 Hz units.
            var units: UInt64 = 0
            for byte in bytes[0..<4].reversed() {
                units = units * 100 + UInt64(byte >> 4) * 10 + UInt64(byte & 0x0F)
            }
            frequency[vfo] = units * 10
        case 0xFA:
            var flags = [UInt8](repeating: 0, count: 8)
            flags[1] = vfo == .b ? 0x04 : 0x00
            buffer.append(contentsOf: flags)
        case 0x10:
            var status = [UInt8](repeating: 0, count: YaesuFT100CAT.statusLength)
            let raw = frequency[vfo]! * 4 / 5
            for i in 0..<4 { status[1 + i] = UInt8((raw >> ((3 - i) * 8)) & 0xFF) }
            status[5] = 0x01
            buffer.append(contentsOf: status)
        default:
            break
        }
    }

    func read(timeout: TimeInterval) async throws -> Data {
        guard !buffer.isEmpty else { throw RigError.timeout }
        defer { buffer.removeAll() }
        return buffer
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await read(timeout: timeout)
    }
}
