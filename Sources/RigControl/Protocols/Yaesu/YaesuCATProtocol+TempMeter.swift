import Foundation

// TEMP_METER for the FTDX-101D and FTDX-101MP, the only Yaesu models whose Hamlib
// caps declare it (`ftdx101.h:62`). `newcat_get_level` sends `RM9;` and reads the first
// three digits after the echo as `i / 255 * 100` degrees Celsius (newcat.c:5489-5503,
// 6038-6044). The FTDX-9000's `RM14` branch has no declaration, so it is not offered.
// The TS-890S declares the level but returns ENIMPL (`ts890s.c:279-288`), so it has none
// here either. Mock-tested only.

extension YaesuCATProtocol: SupportsMeterSourcedLevels {
    func meterSourcedLevelNames() -> Set<String> {
        receiverSettingsModel == .ftdx101d || receiverSettingsModel == .ftdx101mp ? ["TEMP_METER"] : []
    }

    func meterSourcedLevel(_ name: String) async throws -> Double {
        guard name == "TEMP_METER", meterSourcedLevelNames().contains(name) else {
            throw RigError.unsupportedOperation("\(name) is not read from a meter on this radio")
        }
        return try await withCATTransaction {
            Double(try await readMeter(single: 9, ftdx9000: 14)) / 255 * 100
        }
    }
}
