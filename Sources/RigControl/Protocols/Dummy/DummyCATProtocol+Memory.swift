import Foundation

// Dummy radio: memory channels.

extension DummyCATProtocol {

    // MARK: - Memory channels

    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        try requireConnected()
        memoryChannels[channel.number] = channel
    }

    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        try requireConnected()
        guard let channel = memoryChannels[number] else {
            throw RigError.commandFailed("Memory channel \(number) is empty")
        }
        return channel
    }

    public func getMemoryChannelCount() async throws -> Int {
        try requireConnected()
        return memoryChannelCount
    }

    public func clearMemoryChannel(_ number: Int) async throws {
        try requireConnected()
        memoryChannels.removeValue(forKey: number)
    }
}
