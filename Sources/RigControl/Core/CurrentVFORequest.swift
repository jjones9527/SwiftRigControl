/// Task-local marker for an operation requested for the radio's current VFO.
///
/// Set for an operation requested for the radio's current VFO: a rigctld
/// request with no VFO token (Hamlib `RIG_VFO_CURR`), or the health
/// heartbeat. Protocols that select-operate-restore (Icom CI-V, the Yaesu
/// binary adapters) skip the select while it is set.
enum CurrentVFORequest {
    @TaskLocal static var isActive = false
}
