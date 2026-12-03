import Foundation

/// Backends whose Hamlib counterpart sets some functions but cannot read
/// them (`has_get_func` narrower than `has_set_func`, e.g. the binary
/// Yaesus). The rigctld bridge leaves these out of `has_get_func`.
protocol WriteOnlyFunctions: CATProtocol {
    /// Functions that can be set but not read.
    nonisolated var writeOnlyFunctions: Set<RigFunction> { get }
}
