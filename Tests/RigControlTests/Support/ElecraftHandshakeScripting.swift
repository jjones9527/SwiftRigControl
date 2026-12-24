import Foundation
@testable import RigControl

// The K3, K3S, KX2 and KX3 connect fails unless `K2;` is answered with
// `K20` to `K23` (`elecraft.c:174-181`; ElecraftProtocol+Handshake.swift).
// Tests that only need a connected radio answer it with these helpers.

private func answerExtensionLevel(_ protocolInstance: any CATProtocol, _ reply: String) async {
    guard protocolInstance is ElecraftProtocol else { return }
    let query = Data("K2;".utf8)
    let answer = Data(reply.utf8)
    let transport = await protocolInstance.transport
    if let mock = transport as? MockTransport {
        await mock.setResponse(for: query, response: answer)
    } else if let mock = transport as? MockSerialTransport {
        await mock.setResponse(for: query, response: answer)
    }
}

extension CATProtocol {
    /// Connects, first scripting the Elecraft `K2;` reply on a mock
    /// transport. Other protocols just connect.
    func connectAnsweringK2(_ reply: String = "K20;") async throws {
        await answerExtensionLevel(self, reply)
        try await connect()
    }
}

extension RigController {
    /// Connects, first scripting the Elecraft `K2;` reply on a mock
    /// transport. Other radios just connect.
    func connectAnsweringK2(_ reply: String = "K20;") async throws {
        await answerExtensionLevel(rawProtocol, reply)
        try await connect()
    }
}
