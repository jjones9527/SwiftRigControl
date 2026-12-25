import Foundation

extension IcomCIVProtocol {

    /// Restores the first `FE` of a CI-V frame that arrived with only one.
    ///
    /// A radio (or a USB bridge that drops a byte) can deliver a frame as
    /// `FE <to> <from> ... FD`. Hamlib restores the missing preamble byte
    /// before classifying the frame, but only in two cases
    /// (upstream `1d925e133`, measured at `c615128f2`):
    ///
    /// - the frame is addressed to the controller (`E0`, or `80` on the
    ///   full-duplex IC-92D: `icom_controller_id`, `frame.c:178-182` at
    ///   `ba5c3640c`) or to broadcast (`00`): `rigs/icom/frame.c:187-197`
    ///   (`icom_normalize_incoming`, called from `icom_recv_frame`);
    /// - while our echo is still expected, the frame equals the frame we sent
    ///   minus its first `FE`: `frame.c:338-342`.
    ///
    /// Anything else, including a well-formed `FE FE` frame, is returned
    /// unchanged, so the strict ``CIVFrame/parse(_:)`` still rejects it.
    /// Icom LAN restores the byte itself before frames reach this path.
    ///
    /// - Parameters:
    ///   - data: One frame as read up to the `FD` terminator.
    ///   - sent: The frame whose echo is still expected, or `nil`.
    ///   - controller: The controller address in use
    ///     (``CIVCommandSet/controllerAddress``).
    /// - Returns: `data`, with the missing `FE` restored when Hamlib would.
    static func restoringSinglePreamble(
        _ data: Data, echoOf sent: CIVFrame?,
        controller: UInt8 = CIVFrame.controllerAddress
    ) -> Data {
        let bytes = [UInt8](data)
        guard bytes.count >= 2, bytes[0] == 0xFE, bytes[1] != 0xFE else { return data }
        let addressedToUs = bytes[1] == controller
            || bytes[1] == CIVFrame.broadcastAddress
        let isShortenedEcho = sent.map { bytes == Array($0.bytes().dropFirst()) } ?? false
        guard addressedToUs || isShortenedEcho else { return data }
        return Data([0xFE] + bytes)
    }
}
