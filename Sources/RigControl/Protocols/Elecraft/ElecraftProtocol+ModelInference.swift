import Foundation

extension ElecraftProtocol {
    /// Guesses the family from capabilities, for callers that don't pass
    /// one: a radio of 15 W or less without AM is the K2, one of 15 W or
    /// less with AM is a KX2 (12 W) or KX3 (15 W), anything else K3/K4.
    ///
    /// - Parameter capabilities: The radio's capabilities.
    /// - Returns: `.k2`, `.kx` or `.k3`.
    public static func inferredFamily(for capabilities: RigCapabilities) -> Family {
        guard capabilities.maxPower <= 15 else { return .k3 }
        return capabilities.supportedModes.contains(.am) ? .kx : .k2
    }

    /// Guesses the model from the family, capabilities and CW form, for
    /// callers that don't pass one.
    static func inferredModel(
        for capabilities: RigCapabilities,
        family: Family,
        cwMessageForm: CWMessageForm
    ) -> Model {
        if family == .k2 { return .k2 }
        if family == .kx {
            return capabilities.maxPower <= 12 ? .kx2 : .kx3
        }
        return cwMessageForm == .k4 ? .k4 : .k3
    }
}
