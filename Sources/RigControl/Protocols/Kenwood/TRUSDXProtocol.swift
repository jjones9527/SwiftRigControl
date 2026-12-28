import Foundation

/// The (tr)uSDX's small Kenwood-framed CAT subset.
///
/// Wire behaviour follows Hamlib's `trusdx.c` backend over `kenwood.c`, traced
/// from `rigctl -m 2055`:
///
/// - open reads `ID;` and requires `ID020`;
/// - a set command is followed by `ID;`, whose reply confirms it was accepted
///   (`?;` is a refusal);
/// - `RX;` and `PS1;` are not followed by `ID;`; they get 200 ms to settle;
/// - frequency and mode are read first, and an unchanged value is not written;
/// - there is one VFO, and no PTT read.
public actor TRUSDXProtocol: CATProtocol, SupportsRemotePowerState, KenwoodReplyMatching {
    public let transport: any SerialTransport

    let transactionGate = CATTransactionGate()
    public let capabilities = RadioCapabilitiesDatabase.DL2MAN.truSDX

    private static let terminator: UInt8 = 0x3B
    /// `trusdx.c` `.timeout = 500`.
    private static let timeout: TimeInterval = 0.5
    /// `kenwood_set_freq` waits after the write.
    private static let frequencySettle: Duration = .milliseconds(50)
    /// `kenwood_transaction` waits after the commands it does not verify.
    private static let unverifiedSettle: Duration = .milliseconds(200)

    /// trusdx.c `.retry`, 3: wrong-prefix replies a query reads past.
    let wrongReplyRereads = KenwoodReplyPrefix.defaultRereads

    /// The prefix the next query reply must carry (`KenwoodReplyMatching`).
    var expectedReplyPrefix: String?

    /// Creates a (tr)uSDX adapter over USB serial.
    /// - Parameter transport: Openable transport connected to the radio.
    public init(transport: any SerialTransport) {
        self.transport = transport
    }

    public func connect() async throws {
        try await withCATTransaction { try await connectInTransaction() }
    }

    func connectInTransaction() async throws {
        try await transport.open()
        try await transport.flush()
        guard try await query("ID") == "ID020" else {
            await transport.close()
            throw RigError.invalidResponse
        }
    }

    public func disconnect() async {
        await transactionGate.acquire()
        await transport.close()
        await transactionGate.release()
    }

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try await withCATTransaction {
            try requireVFOA(vfo)
            guard try await readFrequency() != hz else { return }
            try await set(String(format: "FA%011llu", hz))
            try await CATTransactionGate.pause(for: Self.frequencySettle)
        }
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try await withCATTransaction {
            try requireVFOA(vfo)
            return try await readFrequency()
        }
    }

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        try await withCATTransaction {
            try requireVFOA(vfo)
            let code = try Self.code(for: mode)
            guard try await query("MD") != "MD\(code)" else { return }
            try await set("MD\(code)")
        }
    }

    public func getMode(vfo: VFO) async throws -> Mode {
        try await withCATTransaction {
            try requireVFOA(vfo)
            let reply = try await query("MD")
            guard let mode = Self.modes.first(where: { "MD\($0.code)" == reply })?.mode else {
                throw RigError.invalidResponse
            }
            return mode
        }
    }

    public func setPTT(_ enabled: Bool) async throws {
        try await withCATTransaction {
            if enabled {
                try await set("TX")
            } else {
                try await send("RX")
                try await CATTransactionGate.pause(for: Self.unverifiedSettle)
            }
        }
    }

    /// Always `false`: the radio has no PTT query, and Hamlib reports receive.
    public func getPTT() async throws -> Bool {
        false
    }

    public func selectVFO(_ vfo: VFO) async throws {
        try requireVFOA(vfo)  // VFO A is permanently selected; send nothing.
    }

    /// Powers the radio on with `PS1;`.
    /// - Throws: `RigError.unsupportedOperation` for power-off, which is not documented.
    public func setPowerState(_ on: Bool) async throws {
        guard on else { throw RigError.unsupportedOperation("(tr)uSDX has no documented power-off command") }
        try await withCATTransaction {
            try await send("PS1")
            try await CATTransactionGate.pause(for: Self.unverifiedSettle)
        }
    }

    public func getPowerState() async throws -> Bool {
        try await withCATTransaction { try await query("PS") == "PS1" }
    }

    // MARK: - Wire

    /// Hamlib's `trusdx_modes` table. Data, RTTY and reverse CW are refused,
    /// as `kenwood_set_mode` refuses them for this model.
    private static let modes: [(mode: Mode, code: Int)] = [
        (.lsb, 1), (.usb, 2), (.cw, 3), (.fm, 4), (.am, 5),
    ]

    private static func code(for mode: Mode) throws -> Int {
        guard let code = modes.first(where: { $0.mode == mode })?.code else {
            throw RigError.unsupportedOperation("Mode \(mode.rawValue) is not supported by (tr)uSDX")
        }
        return code
    }

    private nonisolated func requireVFOA(_ vfo: VFO) throws {
        guard vfo == .a || vfo == .main else {
            throw RigError.unsupportedOperation("(tr)uSDX exposes only VFO A")
        }
    }

    private func readFrequency() async throws -> UInt64 {
        let reply = try await query("FA")
        guard reply.hasPrefix("FA"), reply.count == 13, let hz = UInt64(reply.dropFirst(2)) else {
            throw RigError.invalidResponse
        }
        return hz
    }

    /// Sends a set command followed by `ID;` and waits for the identity reply.
    private func set(_ command: String) async throws {
        try await send(command)
        try await send("ID")
        for _ in 0..<3 {
            let reply = try await readReplyFrame()
            if reply.hasPrefix("ID") { return }
            if reply == "?" { throw RigError.commandFailed("(tr)uSDX refused \(command)") }
        }
        throw RigError.invalidResponse
    }

    /// Writes a query and reads its reply, reading past replies with another
    /// prefix as `kenwood_transaction` does (`KenwoodReplyMatching.swift`).
    private func query(_ command: String) async throws -> String {
        try await send(command)
        expectReply(to: command)
        let reply = try await readMatchingReply()
        if reply == "?" { throw RigError.commandFailed("(tr)uSDX refused \(command)") }
        return reply
    }

    private func send(_ command: String) async throws {
        try await transport.write(Data("\(command);".utf8))
    }

    /// Reads one reply, unchecked.
    func readReplyFrame() async throws -> String {
        let data = try await transport.readUntil(terminator: Self.terminator, timeout: Self.timeout)
        guard let text = String(data: data, encoding: .ascii), text.hasSuffix(";") else {
            throw RigError.invalidResponse
        }
        return String(text.dropLast())
    }

    private func withCATTransaction<T: Sendable>(_ operation: () async throws -> T) async throws -> T {
        await transactionGate.acquire()
        do {
            try CATTransactionGate.checkCancellation()
            // trusdx.c goes through kenwood_transaction, which flushes input
            // before each write (kenwood.c:400-401 at ba5c3640c). Once per
            // operation, as in KenwoodProtocol; errors ignored, as in Hamlib.
            if await transport.isOpen { try? await transport.flush() }
            let result = try await CATTransactionGate.runToCompletion(operation)
            await transactionGate.release()
            return result
        } catch {
            await transactionGate.release()
            throw error
        }
    }
}
