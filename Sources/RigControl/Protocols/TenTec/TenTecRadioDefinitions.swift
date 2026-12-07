import Foundation

/// Public `RadioDefinition` factories for Ten-Tec radios.
///
/// Every factory here is marked
/// ``RadioDefinition/VerificationStatus/definition`` — no Ten-Tec
/// radio has been exercised against real hardware by the project.
/// The wire protocol implementations (``TenTecOrionProtocol`` and
/// ``TenTecLegacyProtocol``) were audited against Hamlib
/// `rigs/tentec/*.c` on 2026-07-15 as part of the v1.1.2 safety
/// pass; the Ten-Tec Legacy tuning-factor frequency encoding in
/// particular was rewritten to match Hamlib exactly (was sending
/// decimal ASCII the radios silently ignored).
///
/// Until someone runs the corresponding hardware validators, treat
/// these as best-effort: the byte sequences match Hamlib but have
/// not been wire-tested against a live radio since the fix
/// landed. If you validate one, add a `HardwareValidation/`
/// entry and switch the status to
/// ``RadioDefinition/VerificationStatus/hardware`` per project
/// convention.
extension RadioDefinition.TenTec {

    // MARK: - Orion family

    /// Ten-Tec Orion (TT-565) — HF/6m flagship, dual receiver, 100W.
    ///
    /// Uses ``TenTecOrionProtocol`` (hybrid ASCII/binary framing:
    /// `*` set, `?` query, `@` response, all CR-terminated).
    ///
    /// Serial: 57600 baud, 8-N-1, RTS/CTS handshake per Hamlib
    /// `rigs/tentec/orion.h:224-229`.
    public static let orion = RadioDefinition(
        manufacturer: .tentec,
        model: "Orion (TT-565)",
        defaultBaudRate: 57600,
        capabilities: RadioCapabilitiesDatabase.tenTecOrion,
        serialDefaults: .tentecModern,
        protocolFactory: { transport in
            TenTecOrionProtocol(
                transport: transport,
                radioModel: .orion,
                capabilities: RadioCapabilitiesDatabase.tenTecOrion
            )
        }
    )

    /// Ten-Tec Orion II (TT-566) — updated Orion with improved IF DSP.
    ///
    /// Serial: 57600 baud, 8-N-1, RTS/CTS handshake per Hamlib
    /// `rigs/tentec/orion.h:443-448`.
    public static let orionII = RadioDefinition(
        manufacturer: .tentec,
        model: "Orion II (TT-566)",
        defaultBaudRate: 57600,
        capabilities: RadioCapabilitiesDatabase.tenTecOrionII,
        serialDefaults: .tentecModern,
        protocolFactory: { transport in
            TenTecOrionProtocol(
                transport: transport,
                radioModel: .orionII,
                capabilities: RadioCapabilitiesDatabase.tenTecOrionII
            )
        }
    )

    /// Ten-Tec Eagle — single-receiver Orion-protocol variant of the TT-599.
    public static let eagle = RadioDefinition(
        manufacturer: .tentec,
        model: "Eagle",
        defaultBaudRate: 57600,
        capabilities: RadioCapabilitiesDatabase.tenTecEagle,
        serialDefaults: .tentecModern,
        protocolFactory: { transport in
            TenTecOrionProtocol(
                transport: transport,
                radioModel: .eagle,
                capabilities: RadioCapabilitiesDatabase.tenTecEagle
            )
        }
    )

    // MARK: - Legacy family

    /// Ten-Tec Jupiter (TT-538) — compact 100W HF transceiver.
    ///
    /// Uses the Jupiter's native `*` set and `?` query commands,
    /// including four-byte binary frequency values.
    ///
    /// Serial: 57600 baud, 8-N-1, RTS/CTS handshake per Hamlib
    /// `rigs/tentec/jupiter.c:139-143`.
    public static let jupiter = RadioDefinition(
        manufacturer: .tentec,
        model: "Jupiter (TT-538)",
        defaultBaudRate: 57600,
        capabilities: RadioCapabilitiesDatabase.tenTecJupiter,
        serialDefaults: .tentecModern,
        protocolFactory: { transport in
            TenTecLegacyProtocol(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.tenTecJupiter,
                isJupiter: true
            )
        }
    )

    /// Ten-Tec Pegasus (TT-550) — SDR-based 100W HF transceiver
    /// (PC-controlled — the front panel is minimal).
    ///
    /// Serial: 57600 baud, 8-N-1, RTS/CTS handshake per Hamlib
    /// `rigs/tentec/pegasus.c:75-79`.
    public static let pegasus = RadioDefinition(
        manufacturer: .tentec,
        model: "Pegasus (TT-550)",
        defaultBaudRate: 57600,
        capabilities: RadioCapabilitiesDatabase.tenTecPegasus,
        serialDefaults: .tentecModern,
        protocolFactory: { transport in
            TenTecLegacyProtocol(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.tenTecPegasus,
                supportsLocalTuningStep: true
            )
        }
    )

    // MARK: - Receivers

    /// Ten-Tec RX-320 — PC-controlled HF general-coverage receiver (1998).
    ///
    /// 100 kHz – 30 MHz continuous RX, AM / CW / SSB, no transmitter.
    /// Uses the shared `tentec_*` receiver command family, so drives via
    /// ``TenTecLegacyProtocol``. That
    /// protocol's `setPTT` throws `.unsupportedOperation`, which is
    /// the correct behavior for a receiver.
    ///
    /// Serial: **1200 baud fixed** (both min and max) per Hamlib
    /// `rigs/tentec/rx320.c`.
    public static let rx320 = RadioDefinition(
        manufacturer: .tentec,
        model: "RX-320",
        defaultBaudRate: 1200,
        capabilities: RadioCapabilitiesDatabase.tenTecRX320,
        // Hamlib `rx320.c:84-86`: 8-N-1 with RIG_HANDSHAKE_NONE. `.tentecModern`
        // (RTS/CTS) is for the Jupiter/Pegasus/Orion line and stalls on a receiver
        // whose cable doesn't wire the handshake lines.
        serialDefaults: .standard,
        protocolFactory: { transport in
            TenTecLegacyProtocol(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.tenTecRX320
            )
        }
    )
}
