/// How a Kenwood-protocol radio writes its RIT/XIT offset.
///
/// RIT and XIT share one offset on all of these radios. The
/// `RadioDefinition.Kenwood`, `.Flex` and `.Lab599` factories pass the right
/// style; pass it yourself only when building a ``KenwoodProtocol`` directly.
///
/// ```swift
/// let radio = KenwoodProtocol(
///     transport: transport,
///     capabilities: RadioCapabilitiesDatabase.Kenwood.ts890S,
///     clarifierStyle: .relativeOffset
/// )
/// ```
public enum KenwoodClarifierStyle: Sendable, Equatable {
    /// `RC`, then `RUnnnnn` or `RDnnnnn` with the offset in Hz: TS-480,
    /// TS-590S/SG, TS-2000, FlexRadio 6000 (Hamlib `ts590.c:1096-1162`,
    /// `kenwood.c:2882-2888`).
    case offsetCommand

    /// TS-890S and TS-990S: read the offset with `RF`, then move by the
    /// difference with `RUnnnnn` / `RDnnnnn` (Hamlib `kenwood_set_rit_new`).
    case relativeOffset

    /// `RC`, then one bare `RU` or `RD` per step: TS-450S to TS-950SDX, TX-500
    /// and PiHPSDR. A large offset takes one command per step.
    ///
    /// Hamlib `ts570.c:783-841` and `ts850.c:260-314` do this. Its generic
    /// `kenwood_set_rit` intends the same but computes zero steps through an
    /// operator-precedence slip (`kenwood.c:2893`); we send the steps.
    case steps(hertz: Int)

    /// Only the `RT` / `XT` switches; no offset commands. PowerSDR and Thetis:
    /// Hamlib's `powersdr_set_func` / `powersdr_get_func` pass RIT and XIT to
    /// the generic `kenwood_set_func` / `kenwood_get_func` (`flex6xxx.c:1174`),
    /// but these backends have no `set_rit` / `get_rit`. ``KenwoodProtocol/setRIT(_:)``
    /// and ``KenwoodProtocol/getRIT()`` refuse; use
    /// ``KenwoodProtocol/setClarifierSwitch(xit:enabled:)``.
    case switchOnly

    /// RIT and XIT are not available. Hamlib implements neither for SDR-Console.
    case unsupported
}
