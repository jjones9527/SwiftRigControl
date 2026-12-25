import Foundation

/// A protocol that establishes the current VFO once its port is open, as
/// Hamlib's `rig_open` does: after the backend's `rig_open` it calls
/// `rig_get_vfo` (rig.c:2182 at ba5c3640c) and adopts the answer as the
/// current VFO, so untargeted requests address it.
///
/// ``RigController/connect()`` calls ``establishVFOAtConnect()`` after the
/// actor's own `connect()` and records a non-nil result as the selected VFO.
///
/// Divergence, shared by every conformer: a connect whose exchange fails still
/// succeeds, where Hamlib's open fails or falls back. Connect did no radio I/O
/// on these radios through v1.6.0, and a radio that does not answer here (TNC
/// on, PC port off) fails on its first real command anyway.
protocol ReadsVFOAtConnect: CATProtocol {
    /// Runs the backend's open-time VFO exchange.
    ///
    /// - Returns: The VFO (band) the radio reported, or nil when it did not
    ///   answer, in which case the caller keeps its default (VFO A).
    func establishVFOAtConnect() async -> VFO?
}
