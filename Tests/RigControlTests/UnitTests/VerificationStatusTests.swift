import Testing
@testable import RigControl

/// Unit tests for `RadioDefinition.VerificationStatus`.
///
/// The hardware-verified radios listed in README.md and
/// ROADMAP.md must report `.hardware`. Every other radio definition
/// defaults to `.definition`. These tests guard against accidental
/// promotion (claiming a radio is verified when it isn't) and against
/// accidental demotion (forgetting to mark a newly-validated radio).
@Suite struct VerificationStatusTests {

    @Test func icomIC7100IsHardwareVerified() {
        #expect(RadioDefinition.Icom.ic7100().verificationStatus == .hardware)
    }

    @Test func icomIC7600IsHardwareVerified() {
        #expect(RadioDefinition.Icom.ic7600().verificationStatus == .hardware)
    }

    @Test func icomIC9700IsHardwareVerified() {
        #expect(RadioDefinition.Icom.ic9700().verificationStatus == .hardware)
    }

    @Test func elecraftK2IsHardwareVerified() {
        #expect(RadioDefinition.Elecraft.k2.verificationStatus == .hardware)
    }

    @Test func customCIVAddressPreservesHardwareStatus() {
        // Setting a custom CI-V address must not silently downgrade
        // the verification status — the factory should pass it through.
        let custom = RadioDefinition.Icom.ic7600(civAddress: 0x7B)
        #expect(custom.verificationStatus == .hardware)
    }

    @Test func definitionOnlyRadiosReportDefinition() {
        // IC-7300 is widely deployed and likely works, but we don't
        // own one — so it must report as definition-only until we do.
        #expect(RadioDefinition.Icom.ic7300().verificationStatus == .definition)
    }

    @Test func everyCatalogRadioHasTheExpectedVerificationClassification() {
        let radios = RadioDefinition.allSupportedRadios
        let hardware = Set(
            radios
                .filter { $0.verificationStatus == .hardware }
                .map(\.fullName)
        )
        let expectedHardware: Set<String> = [
            "Icom IC-7100",
            "Icom IC-7600",
            "Icom IC-9700",
            "Elecraft K2",
            "Kenwood TH-D72",
            "Kenwood TH-D72A",
            "Icom ID-51",
        ]

        #expect(hardware == expectedHardware)
        #expect(radios.count == 138)
        #expect(radios.filter { $0.verificationStatus == .definition }.count == 131)
    }

    @Test func defaultVerificationStatusIsDefinition() {
        // Newly-added radios that omit the parameter should default
        // to definition. This prevents accidental over-claiming.
        let synthetic = RadioDefinition(
            manufacturer: .icom,
            model: "Synthetic",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7600,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    radioModel: .ic7600,
                    commandSet: StandardIcomCommandSet.ic7600,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7600
                )
            }
        )
        #expect(synthetic.verificationStatus == .definition)
    }

    @Test func displayNameIsHumanReadable() {
        #expect(RadioDefinition.VerificationStatus.hardware.displayName == "Hardware verified")
        #expect(RadioDefinition.VerificationStatus.definition.displayName == "Definition only")
    }
}
