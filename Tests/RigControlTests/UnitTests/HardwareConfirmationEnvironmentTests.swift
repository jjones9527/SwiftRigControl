import Testing
@testable import RigControl

/// `RIGCONTROL_PTT_CONFIRM` / `RIGCONTROL_PTT_OBSERVED` must name the radio
/// under test, so one export cannot key every radio on the bench.
@Suite struct HardwareConfirmationEnvironmentTests {

    @Test(arguments: ["IC-7600", "ic-7600", "IC7600", " IC-7600 ", "K2,IC-7600", "IC-9700, IC-7600"])
    func namesTheRadio(_ value: String) {
        #expect(HardwareTestHelpers.environmentNames("IC-7600", in: value))
    }

    @Test(arguments: ["", "all", "ALL", "*", "yes", "1", "IC-760", "IC-76000", "IC-9700", "K2,IC-9700", ","])
    func doesNotNameTheRadio(_ value: String) {
        #expect(!HardwareTestHelpers.environmentNames("IC-7600", in: value))
    }

    @Test func unsetConfirmsNothing() {
        #expect(!HardwareTestHelpers.environmentNames("IC-7600", in: nil))
    }

    /// `IC-970` and `IC-9700` stay distinct after hyphens are dropped.
    @Test func similarModelNamesStayDistinct() {
        #expect(!HardwareTestHelpers.environmentNames("IC-970", in: "IC-9700"))
        #expect(!HardwareTestHelpers.environmentNames("ID-51", in: "ID-5100"))
    }
}
