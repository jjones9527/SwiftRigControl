import Foundation

/// Radios whose Hamlib backend answers some `get_level` calls from a meter or
/// status block instead of a setting: `l RFPOWER` on the FT-817 family is the TX
/// power meter, and `l MICGAIN`/`l SQL` on the FT-100 come from its meter block.
///
/// The rigctld bridge asks these first, so the same level names that read a setting
/// on other radios read the meter on these. Names are Hamlib's (`RFPOWER`, `COMP`,
/// `MICGAIN`, `SQL`, `CWPITCH`).
protocol SupportsMeterSourcedLevels: CATProtocol {
    /// The Hamlib level names this radio serves from a meter block.
    func meterSourcedLevelNames() async -> Set<String>

    /// Reads one of ``meterSourcedLevelNames`` in Hamlib's unit (a 0...1 float,
    /// except `CWPITCH`, which is the raw byte, and the FT-817/857 `RFPOWER`, which is watts).
    func meterSourcedLevel(_ name: String) async throws -> Double
}

extension RigController {
    /// The meter-sourced value of Hamlib level `name`, or nil when this radio reads it elsewhere.
    func meterSourcedLevel(_ name: String) async throws -> Double? {
        guard connected else { throw RigError.notConnected }
        guard let source = proto as? any SupportsMeterSourcedLevels,
              await source.meterSourcedLevelNames().contains(name) else { return nil }
        return try await source.meterSourcedLevel(name)
    }
}
