import Foundation
import Testing
@testable import RigControl

/// The six radios Hamlib has network backends for, each driven through
/// `RigController` over the LAN against `FakeIcomRadio`. Hamlib's six models
/// differ only in the name the radio advertises (`ic*net.c` `.radio_name`);
/// every other network setting is the same, so one scenario set covers all.
/// Not run against any radio.
@Suite(.serialized) struct IcomLANModelTests {
    private static let fast = IcomLANTiming(
        handshakeAttempts: 4, handshakeTimeout: .milliseconds(150), idleInterval: .milliseconds(20),
        pingInterval: .milliseconds(60), tokenRenewal: .seconds(60), disconnectGrace: .milliseconds(20),
        civDrainQuiet: .milliseconds(30), civDrainTotal: .milliseconds(120), tick: .milliseconds(10))

    /// Model name as advertised, and a factory taking an optional CI-V address.
    private static let radios: [(name: String, make: @Sendable (UInt8?) -> RadioDefinition)] = [
        ("IC-705", { .Icom.ic705(civAddress: $0) }),
        ("IC-7300MK2", { .Icom.ic7300MK2(civAddress: $0) }),
        ("IC-7610", { .Icom.ic7610(civAddress: $0) }),
        ("IC-7760", { .Icom.ic7760(civAddress: $0) }),
        ("IC-905", { .Icom.ic905(civAddress: $0) }),
        ("IC-9700", { .Icom.ic9700(civAddress: $0) }),
    ]

    private func transport(
        to radio: FakeIcomRadio, for definition: RadioDefinition
    ) throws -> IcomLANTransport {
        let configuration = try IcomLANConfiguration(
            host: "127.0.0.1", controlPort: radio.controlPort, username: "user", password: "secret")
        return try IcomLANTransport(configuration: configuration, for: definition, timing: Self.fast)
    }

    private func fake(advertising name: String, civ: UInt8) throws -> FakeIcomRadio {
        let radio = try FakeIcomRadio()
        radio.advertised = [.init(name: name, civAddress: civ)]
        radio.frequencyHz = 144_200_000
        radio.start()
        return radio
    }

    @Test func theModelNamesMatchHamlibsRadioNames() {
        // ic705net.c, ic7300mk2net.c, ic7610net.c, ic7760net.c, ic905net.c, ic9700net.c: `.radio_name`.
        #expect(Set(Self.radios.map(\.name)) == IcomLANTransport.supportedModels)
        for (name, make) in Self.radios { #expect(make(nil).model == name) }
    }

    @Test func everyModelConnectsAndCarriesFrequencyThroughTheController() async throws {
        for (name, make) in Self.radios {
            let definition = make(nil)
            let radio = try fake(advertising: name, civ: try #require(definition.civAddress))
            defer { radio.stop() }
            let rig = try RigController(radio: definition, transport: try transport(to: radio, for: definition))
            try await rig.connect()
            #expect(try await rig.frequency(vfo: .a, cached: false) == 144_200_000, "\(name)")
            try await rig.setFrequency(145_500_000, vfo: .a)
            #expect(radio.frequencyHz == 145_500_000, "\(name)")
            await rig.disconnect()
            let log = await radio.log { $0.tokenRemoves > 0 && $0.civCloses > 0 }
            #expect(log.tokenRemoves == 1, "\(name)")
            #expect(log.civCloses == 1, "\(name)")
        }
    }

    @Test func aRadioThatAdvertisesAnotherModelIsRefused() async throws {
        for (name, make) in Self.radios {
            let definition = make(nil)
            let other = name == "IC-9700" ? "IC-7610" : "IC-9700"
            let radio = try fake(advertising: other, civ: try #require(definition.civAddress))
            defer { radio.stop() }
            let lan = try transport(to: radio, for: definition)
            await #expect(throws: IcomLANError.radioNotAdvertised(requested: name, advertised: [other])) {
                try await lan.open()
            }
        }
    }

    @Test func aCIVAddressThatDiffersFromTheDefinitionIsRefused() async throws {
        for (name, make) in Self.radios {
            let definition = make(nil)
            let configured = try #require(definition.civAddress)
            let advertised = configured ^ 0x01
            let radio = try fake(advertising: name, civ: advertised)
            defer { radio.stop() }
            let lan = try transport(to: radio, for: definition)
            await #expect(
                throws: IcomLANError.civAddressMismatch(advertised: advertised, configured: configured)
            ) { try await lan.open() }
        }
    }

    @Test func aRadioWithItsAddressChangedWorksWhenTheDefinitionIsToo() async throws {
        for (name, make) in Self.radios {
            let definition = make(0x42)
            let radio = try fake(advertising: name, civ: 0x42)
            defer { radio.stop() }
            let rig = try RigController(radio: definition, transport: try transport(to: radio, for: definition))
            try await rig.connect()
            #expect(try await rig.frequency(vfo: .a, cached: false) == 144_200_000, "\(name)")
            await rig.disconnect()
        }
    }
}
