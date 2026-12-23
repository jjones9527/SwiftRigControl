import Foundation
import Testing
@testable import RigControl

/// rigctld `L RFPOWER` on the newcat radios writes the nearest step, as
/// `newcat_set_level` does: `PC%03d` of `(int)((val.f / step.f) + 0.5f)`
/// (`newcat.c:4174-4183` at 814b01163). Through v1.5.0 the bridge truncated
/// `fraction × maxPower`, so 0.507 sent `PC050;` where Hamlib sends `PC051;`.
/// The 0.507 rows were checked against Hamlib with `hamlib-level-diff.py`.
@Suite struct NewcatRFPowerRoundingTests {

    private func make(_ name: String, id: String) async throws
        -> (RigController, RigctldCommandHandler, MockSerialTransport)
    {
        let radio = try #require(RadioDefinition.allSupportedRadios.first { $0.fullName == name })
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = await rig.rawProtocol.transport as! MockSerialTransport
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("\(id);".utf8))
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func set(_ handler: RigctldCommandHandler, _ mock: MockSerialTransport, _ value: String)
        async -> (RigctldResponse, [String])
    {
        let before = await mock.recordedWrites.count
        let response = await handler.handle(.setLevel(name: "RFPOWER", value: value))
        let writes = await mock.recordedWrites.dropFirst(before).map { String(decoding: $0, as: UTF8.self) }
        return (response, writes.filter { $0.hasPrefix("PC") })
    }

    /// A 1/100 step (FT-991, `ft991.c:244`): 0.507 is 50.7 steps, sent as 51.
    @Test func roundsToTheNearestWatt() async throws {
        let (_, handler, mock) = try await make("Yaesu FT-991", id: "ID0570")
        for (value, wire) in [("0.507", "PC051;"), ("0.504", "PC050;"), ("0.996", "PC100;"),
                              ("1", "PC100;"), ("0.05", "PC005;"), ("0.059", "PC006;")] {
            let (response, writes) = await set(handler, mock, value)
            #expect(response.returnCode == .ok, "L RFPOWER \(value)")
            #expect(writes == [wire], "L RFPOWER \(value)")
        }
    }

    /// A 1/200 step (FTDX-101MP, `ftdx101mp.c:121`): 0.503 is 100.6 W, sent as 101.
    @Test func twoHundredWattStep() async throws {
        let (_, handler, mock) = try await make("Yaesu FTDX-101MP", id: "ID0682")
        for (value, wire) in [("0.503", "PC101;"), ("0.5", "PC100;"), ("0.025", "PC005;")] {
            let (_, writes) = await set(handler, mock, value)
            #expect(writes == [wire], "L RFPOWER \(value)")
        }
    }

    /// The step is computed in `float`, as Hamlib's is.
    @Test func codeMatchesTheFloatExpression() {
        for maxPower in [100, 200] {
            for thousandths in 0...1000 {
                let fraction = Double(thousandths) / 1000
                let step = Float(1) / Float(maxPower)
                let hamlib = Int((Float(fraction) / step) + Float(0.5))
                #expect(YaesuCATProtocol.newcatPowerCode(fraction: fraction, maxPower: maxPower) == hamlib)
            }
        }
        #expect(YaesuCATProtocol.newcatPowerCode(fraction: 0.507, maxPower: 100) == 51)
        #expect(YaesuCATProtocol.newcatPowerCode(fraction: 0.503, maxPower: 200) == 101)
    }

    /// `setPower(_:)` in watts is unchanged.
    @Test func setPowerInWattsIsUnchanged() async throws {
        let (rig, _, mock) = try await make("Yaesu FT-991", id: "ID0570")
        try await rig.setPower(37)
        #expect(await mock.recordedWrites.contains(Data("PC037;".utf8)))
    }

    /// Reads are unchanged: `atoi(PC) * step.f` (`newcat.c:5767-5777`)
    /// prints the same as watts / maxPower for a 1/100 step.
    @Test func readIsUnchanged() async throws {
        let (_, handler, mock) = try await make("Yaesu FT-991", id: "ID0570")
        await mock.setResponse(for: Data("PC;".utf8), response: Data("PC051;".utf8))
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).data == ["0.510000"])
    }
}
