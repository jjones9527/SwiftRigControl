import Foundation
import Testing
@testable import RigControl

/// ``RadioDefinition/withSerialDefaults(_:)``: the per-connection framing
/// override (Hamlib `-C stop_bits=…`). Added after the 2026-12-09 bench,
/// where the K2's USB-serial adapter garbled 8-N-2 and was clean at 8-N-1.
@Suite struct SerialDefaultsOverrideTests {

    @Test func overrideReachesTheSerialConfiguration() {
        let k2 = RadioDefinition.Elecraft.k2.withSerialDefaults(.init(stopBits: 1))
        let config = RigController.buildSerialConfiguration(
            radio: k2, path: "/dev/cu.test", baudRateOverride: nil)
        #expect(config.stopBits == 1)
        #expect(config.baudRate == RadioDefinition.Elecraft.k2.defaultBaudRate)
        #expect(config.hardwareFlowControl == false)
    }

    @Test func originalDefinitionIsUnchanged() {
        _ = RadioDefinition.Elecraft.k2.withSerialDefaults(.init(stopBits: 1))
        #expect(RadioDefinition.Elecraft.k2.serialDefaults.stopBits == 2)
    }

    @Test func parityAndFlowControlPassThrough() {
        let override = RadioDefinition.SerialDefaults(
            stopBits: 2, parity: .even, hardwareFlowControl: true, softwareFlowControl: true)
        let radio = RadioDefinition.Kenwood.ts480SAT.withSerialDefaults(override)
        let config = RigController.buildSerialConfiguration(
            radio: radio, path: "/dev/cu.test", baudRateOverride: 4800)
        #expect(config.stopBits == 2)
        #expect(config.parity == .even)
        #expect(config.hardwareFlowControl)
        #expect(config.softwareFlowControl)
        #expect(config.baudRate == 4800)
    }

    @Test func everythingElseIsKept() {
        let original = RadioDefinition.Elecraft.k2
        let copy = original.withSerialDefaults(.init(stopBits: 1))
        #expect(copy.manufacturer == original.manufacturer)
        #expect(copy.model == original.model)
        #expect(copy.defaultBaudRate == original.defaultBaudRate)
        #expect(copy.civAddress == original.civAddress)
        #expect(copy.verificationStatus == original.verificationStatus)
        #expect(copy.hostRequirement == original.hostRequirement)
        #expect(copy.preferredDataMode == original.preferredDataMode)
        #expect(copy.capabilities.maxPower == original.capabilities.maxPower)
        #expect(copy.createProtocol(transport: MockSerialTransport()) is ElecraftProtocol)
    }

    @Test func civAddressChangeKeepsTheOverride() {
        let radio = RadioDefinition.Icom.ic7300()
            .withSerialDefaults(.init(stopBits: 2))
            .withCivAddress(0x95)
        #expect(radio.civAddress == 0x95)
        #expect(radio.serialDefaults.stopBits == 2)
    }

    @Test func overrideAfterCivAddressKeepsTheAddress() {
        let radio = RadioDefinition.Icom.ic7300()
            .withCivAddress(0x95)
            .withSerialDefaults(.init(stopBits: 2))
        #expect(radio.civAddress == 0x95)
        #expect(radio.serialDefaults.stopBits == 2)
    }
}
