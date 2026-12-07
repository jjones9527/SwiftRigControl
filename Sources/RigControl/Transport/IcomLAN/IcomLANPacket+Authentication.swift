import Foundation

// Icom LAN protocol, layer 1: login, token, capabilities, connection info and
// status packets. See IcomLANPacket.swift for provenance and licensing; the
// layouts follow Hamlib `rigs/icom/network_proto.c` at upstream `bdd8272`.

extension IcomLAN {
    /// `0xfeffffff` as the login parser reads it (wire bytes `ff ff ff fe`):
    /// the radio's answer to wrong credentials.
    static let loginErrorCredentials: UInt32 = 0xfeff_ffff

    /// Codec ids negotiated in the connection-info request.
    enum Codec: UInt8, Sendable {
        case lpcm = 0x00
        case pcmu = 0x01
        case lpcm8 = 0x02
        case lpcm16 = 0x04
        case lpcm8Stereo = 0x08
        case lpcm16Stereo = 0x10
        case pcmuStereo = 0x20
        case opus = 0x40
        case opusStereo = 0x41
        case adpcm = 0x80
    }

    /// Supported-rate bits in a capabilities entry, as read little-endian. A
    /// radio offering everything it can advertises `0x8b01`.
    enum RateBit {
        static let hz12000: UInt16 = 0x8000
        static let hz44100: UInt16 = 0x4000
        static let hz22050: UInt16 = 0x2000
        static let hz11025: UInt16 = 0x1000
        static let hz48000: UInt16 = 0x0800
        static let hz32000: UInt16 = 0x0400
        static let hz16000: UInt16 = 0x0200
        static let hz8000: UInt16 = 0x0100
        static let hz24000: UInt16 = 0x0001
    }

    /// `commoncap` value (little-endian, at offset 7 of an entry) marking a
    /// radio addressed by MAC rather than GUID.
    static let commonCapMAC: UInt16 = 0x8010
    static let capabilitiesEntryLength = 0x66
    static let capabilitiesFirstEntry = 0x42
    /// A server advertises one radio (an RS-BA1 PC server may advertise several).
    static let maxRadios = 8

    struct LoginResponse: Sendable, Equatable {
        var tokenRequest: UInt16
        var token: UInt32
        var authStartID: UInt16
        /// 0 = accepted; ``loginErrorCredentials`` = wrong user or password.
        var error: UInt32
        var connection: String
    }

    struct Status: Sendable, Equatable {
        /// 0 = success, 0xffffffff = failure.
        var error: UInt32
        var disconnect: Bool
        var civPort: UInt16
        var audioPort: UInt16
    }

    /// One radio advertised in a capabilities response.
    struct RadioCapability: Sendable, Equatable {
        /// First 16 bytes of the entry: a GUID or a MAC-mode block. Echoed
        /// verbatim as the radio identifier in the connection-info request, so
        /// copying all 16 is correct in both modes.
        var identity: [UInt8]
        var macAddress: [UInt8]
        var usesMAC: Bool
        var commonCap: UInt16
        var name: String
        var audioName: String
        /// 0x0707 Wi-Fi, 0x073f Ethernet.
        var connectionType: UInt16
        var civAddress: UInt8
        var rxRates: UInt16
        /// 0 means the radio offers no TX audio.
        var txRates: UInt16
        var baudRate: UInt32
    }

    struct Capabilities: Sendable, Equatable {
        /// What the server claimed.
        var radioCount: UInt16
        /// Entries decoded: fewer than `radioCount` when the server advertises
        /// more than ``IcomLAN/maxRadios`` or the packet was truncated.
        var radios: [RadioCapability]
    }

    /// Fields of the connection-info (radio select) request.
    struct ConnectionInfoRequest: Sendable {
        var innerSequence: UInt16
        var tokenRequest: UInt16
        var token: UInt32
        /// 16-byte identity block echoed from the capabilities entry; nil = zeros.
        var identity: [UInt8]?
        var radioName: String
        var username: String
        var rxEnable: Bool
        var txEnable: Bool
        var rxCodec: UInt8
        var txCodec: UInt8
        var rxRate: UInt32
        var txRate: UInt32
        var civPort: UInt16
        var audioPort: UInt16
        var txBufferMilliseconds: UInt32
        var convertAudio: Bool
    }
}

extension IcomLANPacket {
    // MARK: Passcode

    /// Hamlib's substitution table for the credential cipher: indices 0-31 and
    /// 127 up are zero, 32-126 carry the cipher values.
    private static let passcodeTable: [UInt8] = {
        var table = [UInt8](repeating: 0, count: 256)
        let values: [UInt8] = [
            0x47, 0x5d, 0x4c, 0x42, 0x66, 0x20, 0x23, 0x46, 0x4e, 0x57, 0x45, 0x3d, 0x67, 0x76, 0x60, 0x41,
            0x62, 0x39, 0x59, 0x2d, 0x68, 0x7e, 0x7c, 0x65, 0x7d, 0x49, 0x29, 0x72, 0x73, 0x78, 0x21, 0x6e,
            0x5a, 0x5e, 0x4a, 0x3e, 0x71, 0x2c, 0x2a, 0x54, 0x3c, 0x3a, 0x63, 0x4f, 0x43, 0x75, 0x27, 0x79,
            0x5b, 0x35, 0x70, 0x48, 0x6b, 0x56, 0x6f, 0x34, 0x32, 0x6c, 0x30, 0x61, 0x6d, 0x7b, 0x2f, 0x4b,
            0x64, 0x38, 0x2b, 0x2e, 0x50, 0x40, 0x3f, 0x55, 0x33, 0x37, 0x25, 0x77, 0x24, 0x26, 0x74, 0x6a,
            0x28, 0x53, 0x4d, 0x69, 0x22, 0x5c, 0x44, 0x31, 0x36, 0x58, 0x3b, 0x7a, 0x51, 0x5f, 0x52,
        ]
        for (index, value) in values.enumerated() { table[32 + index] = value }
        return table
    }()

    /// Obfuscates up to 16 bytes of a username or password into the 16-byte
    /// field the protocol carries. This is a fixed substitution cipher, not
    /// encryption. Longer input is truncated here, as in Hamlib; the layer that
    /// accepts credentials rejects over-length values instead of truncating.
    static func passcode(_ text: String) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: IcomLAN.passcodeMax)
        for (index, byte) in text.utf8.prefix(IcomLAN.passcodeMax).enumerated() {
            var position = Int(byte) + index
            if position > 126 { position = 32 + position % 127 }
            out[index] = passcodeTable[position & 0xff]
        }
        return out
    }

    // MARK: Requests

    /// Fills the request preamble shared by login, token and connection info.
    private static func requestPacket(
        length: Int, payloadSize: UInt32, requestType: UInt8, innerSequence: UInt16,
        tokenRequest: UInt16, token: UInt32, sequence: UInt16, localID: UInt32, remoteID: UInt32
    ) -> [UInt8] {
        var packet = blank(
            length: length, type: IcomLAN.PacketType.data.rawValue, sequence: sequence,
            localID: localID, remoteID: remoteID)
        packet.putBE32(payloadSize, at: 0x10)
        packet[0x14] = 0x01
        packet[0x15] = requestType
        packet.putBE16(innerSequence, at: 0x16)
        packet.putBE16(tokenRequest, at: 0x1a)
        packet.putBE32(token, at: 0x1c)
        return packet
    }

    /// Login request (`0x80` bytes). `clientName` is sent as plain text (16 bytes).
    static func login(
        username: String, password: String, clientName: String, innerSequence: UInt16,
        tokenRequest: UInt16, token: UInt32, sequence: UInt16, localID: UInt32, remoteID: UInt32
    ) -> [UInt8] {
        var packet = requestPacket(
            length: 0x80, payloadSize: 0x70, requestType: 0x00, innerSequence: innerSequence,
            tokenRequest: tokenRequest, token: token, sequence: sequence, localID: localID, remoteID: remoteID)
        packet.putFixed(passcode(username), at: 0x40, width: 16)
        packet.putFixed(passcode(password), at: 0x50, width: 16)
        packet.putFixed(clientName.utf8, at: 0x60, width: 16)
        return packet
    }

    /// Token request (`0x40` bytes): create, renew or remove. `authID` is the
    /// 16-byte identity echoed from the radio (nil sends zeros).
    static func token(
        request: IcomLAN.TokenRequest, innerSequence: UInt16, tokenRequest: UInt16, token: UInt32,
        authID: [UInt8]?, sequence: UInt16, localID: UInt32, remoteID: UInt32
    ) -> [UInt8] {
        var packet = requestPacket(
            length: 0x40, payloadSize: 0x30, requestType: request.rawValue, innerSequence: innerSequence,
            tokenRequest: tokenRequest, token: token, sequence: sequence, localID: localID, remoteID: remoteID)
        if let authID { packet.putFixed(authID, at: 0x20, width: 16) }
        return packet
    }

    /// Connection-info request (`0x90` bytes): which radio, which codecs and
    /// rates, and the local CI-V and audio ports the radio should send to.
    static func connectionInfo(
        _ request: IcomLAN.ConnectionInfoRequest, sequence: UInt16, localID: UInt32, remoteID: UInt32
    ) -> [UInt8] {
        var packet = requestPacket(
            length: 0x90, payloadSize: 0x80, requestType: 0x03, innerSequence: request.innerSequence,
            tokenRequest: request.tokenRequest, token: request.token, sequence: sequence,
            localID: localID, remoteID: remoteID)
        if let identity = request.identity { packet.putFixed(identity, at: 0x20, width: 16) }
        packet.putFixed(request.radioName.utf8, at: 0x40, width: 32)
        packet.putFixed(passcode(request.username), at: 0x60, width: 16)
        packet[0x70] = request.rxEnable ? 1 : 0
        packet[0x71] = request.txEnable ? 1 : 0
        packet[0x72] = request.rxCodec
        packet[0x73] = request.txCodec
        // Rates and ports are 32-bit big-endian here, unlike the little-endian
        // bitmaps in a capabilities entry; the two encodings must not be mixed.
        packet.putBE32(request.rxRate, at: 0x74)
        packet.putBE32(request.txRate, at: 0x78)
        packet.putBE32(UInt32(request.civPort), at: 0x7c)
        packet.putBE32(UInt32(request.audioPort), at: 0x80)
        packet.putBE32(request.txBufferMilliseconds, at: 0x84)
        packet[0x88] = request.convertAudio ? 1 : 0
        return packet
    }

    // MARK: Responses

    static func parseLoginResponse(_ packet: [UInt8]) throws -> IcomLAN.LoginResponse {
        guard packet.count >= 0x60 else { throw IcomLAN.PacketError.truncated }
        return IcomLAN.LoginResponse(
            tokenRequest: packet.be16(0x1a), token: packet.be32(0x1c), authStartID: packet.be16(0x20),
            error: packet.le32(0x30), connection: cString(packet[0x40..<0x50]))
    }

    static func parseStatus(_ packet: [UInt8]) throws -> IcomLAN.Status {
        guard packet.count >= 0x50 else { throw IcomLAN.PacketError.truncated }
        return IcomLAN.Status(
            error: packet.le32(0x30), disconnect: packet[0x40] != 0,
            civPort: packet.be16(0x42), audioPort: packet.be16(0x46))
    }

    static func parseCapabilities(_ packet: [UInt8]) throws -> IcomLAN.Capabilities {
        guard packet.count >= IcomLAN.capabilitiesFirstEntry else { throw IcomLAN.PacketError.truncated }
        let claimed = packet.be16(0x40)
        var radios: [IcomLAN.RadioCapability] = []
        for index in 0..<min(Int(claimed), IcomLAN.maxRadios) {
            let offset = IcomLAN.capabilitiesFirstEntry + index * IcomLAN.capabilitiesEntryLength
            // A truncated entry stops the parse; earlier entries are kept.
            guard packet.count >= offset + IcomLAN.capabilitiesEntryLength else { break }
            radios.append(radioCapability(Array(packet[offset..<(offset + IcomLAN.capabilitiesEntryLength)])))
        }
        return IcomLAN.Capabilities(radioCount: claimed, radios: radios)
    }

    private static func radioCapability(_ entry: [UInt8]) -> IcomLAN.RadioCapability {
        let commonCap = entry.le16(0x07)
        return IcomLAN.RadioCapability(
            identity: Array(entry[0x00..<0x10]), macAddress: Array(entry[0x0a..<0x10]),
            usesMAC: commonCap == IcomLAN.commonCapMAC, commonCap: commonCap,
            name: paddedString(entry[0x10..<0x30]), audioName: paddedString(entry[0x30..<0x50]),
            connectionType: entry.le16(0x50), civAddress: entry[0x52],
            rxRates: entry.le16(0x53), txRates: entry.le16(0x55), baudRate: entry.be32(0x5a))
    }

    /// The radio entry to use: by position when `index` is given, otherwise by
    /// case-insensitive name. Returns nil when nothing matches.
    static func selectRadio(in capabilities: IcomLAN.Capabilities, index: Int?, name: String?) -> Int? {
        if let index { return capabilities.radios.indices.contains(index) ? index : nil }
        guard let name, !name.isEmpty else { return nil }
        return capabilities.radios.firstIndex { $0.name.lowercased() == name.lowercased() }
    }

    // MARK: Sample-rate bitmaps

    private static let rateBits: [(bit: UInt16, hertz: Int)] = [
        (IcomLAN.RateBit.hz48000, 48000), (IcomLAN.RateBit.hz44100, 44100),
        (IcomLAN.RateBit.hz32000, 32000), (IcomLAN.RateBit.hz24000, 24000),
        (IcomLAN.RateBit.hz22050, 22050), (IcomLAN.RateBit.hz16000, 16000),
        (IcomLAN.RateBit.hz12000, 12000), (IcomLAN.RateBit.hz11025, 11025),
        (IcomLAN.RateBit.hz8000, 8000),
    ]

    /// Whether the bitmap advertises `hertz`. A rate the protocol has no flag
    /// for is never supported.
    static func rateSupported(_ bitmap: UInt16, hertz: Int) -> Bool {
        guard let entry = rateBits.first(where: { $0.hertz == hertz }) else { return false }
        return bitmap & entry.bit != 0
    }

    /// The advertised rates, highest first, for error messages.
    static func rates(in bitmap: UInt16) -> [Int] {
        rateBits.filter { bitmap & $0.bit != 0 }.map(\.hertz)
    }

    // MARK: Strings

    /// A C string from a NUL-padded field: stops at the first NUL.
    private static func cString(_ bytes: ArraySlice<UInt8>) -> String {
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// A fixed-width, space- or NUL-padded field: stops at the first NUL, then
    /// drops trailing spaces (`icom_network_copy_padded_string`).
    private static func paddedString(_ bytes: ArraySlice<UInt8>) -> String {
        var text = bytes.prefix { $0 != 0 }
        while text.last == 0x20 { text = text.dropLast() }
        return String(decoding: text, as: UTF8.self)
    }
}
