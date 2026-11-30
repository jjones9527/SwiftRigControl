extension VFO {
    /// Preserve Hamlib receiver names instead of flattening Main/Sub to A/B.
    var rigctldName: String {
        switch self {
        case .a: return "VFOA"
        case .b: return "VFOB"
        case .main: return "Main"
        case .sub: return "Sub"
        }
    }
}
