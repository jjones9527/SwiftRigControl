import Foundation

// MARK: - VFO operations (v1.1 parity)
//
// Elecraft K-series command map. Every Elecraft backend advertises
// UP | DOWN | TUNE (`K2_VFO_OP` k2.c:42, `K3_VFO_OP` k3.c:60), so those are
// the only ops exposed. UP and DOWN go through `kenwood_vfo_op` ("UP"/"DN");
// TUNE is model specific (k3.c:3169 `k3_vfo_op`, k2.c:812 `k2_vfo_op`):
//
//   K2     "SW20"   HOLD TUNE, runs the KAT2 (see below; Hamlib sends "SWH20")
//   K3/K3S "SWT19"  tap ATU TUNE
//   KX2    "SWT20"  tap ATU
//   KX3    "SWT44"  tap ATU TUNE
//   K4     "SW40"   ATU TUNE (the K4 has no T in its switch name)
//
// Each code is the manufacturer's: KIO2 Pgmrs Ref rev E Table 3 (K2);
// K3S/K3/KX3/KX2 Pgmrs Ref G4 Tables 7, 8A and 8; K4 Pgmrs Ref D4 SW.
// TUNE means "run the antenna tuner" on every model. The K3-family hold
// of XMIT (`SWH16`) would only key a tune carrier.
//
// K2 divergence from Hamlib: the K2 has one switch command, `SWnn;`, with
// tap and hold as separate numbers, and HOLD TUNE is 20 (KIO2 Pgmrs Ref
// rev E, Table 3). `SWT`/`SWH` exist only on the K3/KX family, and Hamlib's
// `SWH20` (k2.c:816, 8e7062d) does nothing on a K2. Checked on hardware
// 2026-12-09: `SW20;` keys a tune carrier and runs the KAT2.
//
// Band up/down and memory recall are not advertised by Hamlib for any
// Elecraft; earlier versions of this port sent "BU", "BD" and a bare "MR".

extension ElecraftProtocol {

    public func performVFOOperation(_ op: VFOOperation) async throws {
        try await withCATTransaction {
            try await performVFOOperationInTransaction(op)
        }
    }

    /// Performs a VFO operation on an explicit VFO.
    ///
    /// The K3 and K3S step VFO B with `UPB` / `DNB`; plain `UP` / `DN` always
    /// move VFO A even when B is selected (Hamlib `7d35955`, k3_vfo_op).
    /// Other operations and models accept VFO A only.
    ///
    /// ```swift
    /// try await k3.performVFOOperation(.stepUp, vfo: .b)
    /// ```
    /// - Parameters:
    ///   - op: The operation.
    ///   - vfo: The VFO to act on.
    /// - Throws: `RigError.unsupportedOperation` when the VFO cannot be targeted.
    public func performVFOOperation(_ op: VFOOperation, vfo: VFO) async throws {
        try await withCATTransaction {
            guard vfo == .b || vfo == .sub else {
                try await performVFOOperationInTransaction(op)
                return
            }
            guard usesK3VerifiedWrites, op == .stepUp || op == .stepDown else {
                throw RigError.unsupportedOperation("VFO operation '\(op.rawValue)' cannot target VFO B on this radio")
            }
            try await sendSetCommand(op == .stepUp ? "UPB" : "DNB")
        }
    }

    func performVFOOperationInTransaction(_ op: VFOOperation) async throws {
        let command: String

        switch op {
        case .stepUp:
            command = "UP"
        case .stepDown:
            command = "DN"
        case .tune:
            switch model {
            case .k2: command = "SW20"
            case .k3, .k3S: command = "SWT19"
            case .kx2: command = "SWT20"
            case .kx3: command = "SWT44"
            case .k4: command = "SW40"
            }
        case .copyVFO, .exchange, .toggle, .bandUp, .bandDown,
             .memoryToVFO, .vfoToMemory, .memoryClear:
            throw RigError.unsupportedOperation(
                "VFO operation '\(op.rawValue)' is not a single Elecraft command in this protocol"
            )
        }

        try await sendSetCommand(command)
    }
}

extension ElecraftProtocol {
    // MARK: - VFO Control

    public func selectVFO(_ vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectVFOInTransaction(vfo)
        }
    }

    func selectVFOInTransaction(_ vfo: VFO) async throws {
        let frCommand: String
        let ftCommand: String

        switch vfo {
        case .a, .main:
            frCommand = "FR0"  // Receive on VFO A
            ftCommand = "FT0"  // Transmit on VFO A
        case .b, .sub:
            frCommand = "FR1"  // Receive on VFO B
            ftCommand = "FT1"  // Transmit on VFO B
        }

        // Set receive VFO
        try await sendSetCommand(frCommand)

        // Set transmit VFO
        try await sendSetCommand(ftCommand)
        selectedReceiverIsB = vfo == .b || vfo == .sub
    }
}
