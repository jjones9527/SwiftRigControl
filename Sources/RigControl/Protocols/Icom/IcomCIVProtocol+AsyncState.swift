import Foundation

// MARK: - Unsolicited (transceive) frames
//
// Hamlib `icom_process_async_frame` (`icom.c:9704-9785` at `ba5c3640c`)
// decodes `0x00` (C_SND_FREQ) and `0x03` (C_RD_FREQ) as a frequency and
// `0x01` as a mode, but only for frames `icom_is_async_frame` let through:
// destination `0x00` (broadcast), or spectrum-scope data for the controller
// (`icom.c:9689-9702`). A `0x03` read reply is addressed to the controller
// (`E0`) and the echo of the `0x03` read to the radio, so neither is a
// broadcast: ``CIVFrame/isAsyncBroadcast`` (destination `0x00`) keeps them
// apart. Through wave 4 only `0x00` was decoded here.
//
// Not taken from Hamlib: its `icom_is_async_frame` also accepts destination
// `0x01` (`C_SND_MODE`, "IC-7100 sends 0xe1 for broadcast frame?"), which is
// not a CI-V broadcast address.

extension IcomCIVProtocol {

    internal func asyncState(for frame: CIVFrame) throws -> AsyncState? {
        guard frame.isAsyncBroadcast else { return nil }

        // Transceive broadcasts use 0x00 (frequency) and 0x01 (mode).
        // Hamlib also takes 0x03 as a frequency broadcast (see the note at
        // the top of this file).
        if frame.command == [0x00] || frame.command == [CIVFrame.Command.readFrequency] {
            return .frequency(
                vfo: .a,
                hz: try BCDEncoding.decodeFrequency(frame.data)
            )
        }

        if frame.command == [0x01], !frame.data.isEmpty {
            let modeCode = frame.data[0]
            let filter = frame.data.count >= 2 ? frame.data[1] : CIVFrame.FilterCode.fil1
            let isData = commandSet.parseDataModeFlag(frame) ??
                (filter == CIVFrame.FilterCode.data && modeCode != CIVFrame.ModeCode.am)
            return .mode(
                vfo: .a,
                mode: try icomCodeToMode(modeCode, filter: filter, isData: isData)
            )
        }

        if frame.command == [CIVFrame.Command.ptt, 0x00], !frame.data.isEmpty {
            return .ptt(enabled: try commandSet.parsePTTResponse(frame))
        }

        return nil
    }
}
