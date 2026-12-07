import Testing
@testable import RigControl

/// Serial line settings that `Scripts/hamlib-serial-audit.py` found disagreeing
/// with Hamlib's backend declarations. Declared-capability checks only.
@Suite struct SerialFramingParityTests {
    @Test func ts850sUsesTheOnlyBaudRateHamlibOffers() {
        // ts850.c:111-112: serial_rate_min == serial_rate_max == 4800.
        #expect(RadioDefinition.Kenwood.ts850S.defaultBaudRate == 4800)
    }

    @Test func ic92dUsesTheOnlyBaudRateHamlibOffers() {
        // ic92d.c:108-109: serial_rate_min == serial_rate_max == 38400.
        #expect(RadioDefinition.Icom.ic92D().defaultBaudRate == 38400)
    }

    @Test func rx320HasNoFlowControl() {
        // rx320.c:84-86: 8-N-1, RIG_HANDSHAKE_NONE.
        let defaults = RadioDefinition.TenTec.rx320.serialDefaults
        #expect(defaults.stopBits == 1)
        #expect(!defaults.hardwareFlowControl)
        #expect(!defaults.softwareFlowControl)
    }
}
