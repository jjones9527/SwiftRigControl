import Foundation

extension IcomCIVProtocol {
    // MARK: - Meter Readings (IC-7100 Specific, NOT in common)

    /// Read squelch status (IC-7100)
    /// Command: 0x15 0x01
    /// Returns: 0x00=closed, 0x01=open
    public func getSquelchStatusIC7100() async throws -> Bool {
        try await withCATTransaction {
            try await getSquelchStatusIC7100InTransaction()
        }
    }

    func getSquelchStatusIC7100InTransaction() async throws -> Bool {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getSquelchStatusIC7100 is only available on IC-7100")
        }
        return try await getReadLevelIC7100(0x01)
    }

    /// Read various SQL function status (IC-7100)
    /// Command: 0x15 0x05
    /// Returns: 0x00=closed, 0x01=open
    public func getVariousSQLStatusIC7100() async throws -> Bool {
        try await withCATTransaction {
            try await getVariousSQLStatusIC7100InTransaction()
        }
    }

    func getVariousSQLStatusIC7100InTransaction() async throws -> Bool {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getVariousSQLStatusIC7100 is only available on IC-7100")
        }
        return try await getReadLevelIC7100(0x05)
    }

    /// Read PO meter level (IC-7100)
    /// Command: 0x15 0x11
    /// Returns: 0000=0%, 0143=50%, 0213=100%
    public func getPOMeterLevelIC7100() async throws -> UInt8 {
        try await withCATTransaction {
            try await getPOMeterLevelIC7100InTransaction()
        }
    }

    func getPOMeterLevelIC7100InTransaction() async throws -> UInt8 {
        guard radioModel == .ic7100 else {
            throw RigError.unsupportedOperation("getPOMeterLevelIC7100 is only available on IC-7100")
        }
        let frame = CIVFrame(
            to: civAddress,
            command: [0x15, 0x11],
            data: []
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()

        // IC-7100 format: command=[15], data=[11, bcd_lo, bcd_hi]
        if response.command.count == 1 && response.data.count >= 3 {
            guard response.command[0] == 0x15, response.data[0] == 0x11 else {
                throw RigError.invalidResponse
            }
            let lo = response.data[1] & 0x0F
            let hi = (response.data[1] >> 4) * 10
            let hund = response.data[2] * 100
            return hund + hi + lo
        }
        // Fallback to standard format
        else if response.command.count >= 2 && response.data.count >= 2 {
            guard response.command[0] == 0x15, response.command[1] == 0x11 else {
                throw RigError.invalidResponse
            }
            let lo = response.data[0] & 0x0F
            let hi = (response.data[0] >> 4) * 10
            let hund = response.data[1] * 100
            return hund + hi + lo
        }
        else {
            throw RigError.invalidResponse
        }
    }


}
