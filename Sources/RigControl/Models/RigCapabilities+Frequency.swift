import Foundation

// Frequency and band validation helpers for `RigCapabilities`.

// MARK: - Frequency Validation

public extension RigCapabilities {
    /// Check if a frequency is valid for this radio (within any receive or transmit range)
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: `true` if the frequency is within the radio's capabilities
    func isFrequencyValid(_ frequency: UInt64) -> Bool {
        // If no detailed ranges, fall back to basic frequencyRange check
        if detailedFrequencyRanges.isEmpty {
            return frequencyRange?.min ?? 0 <= frequency && frequency <= frequencyRange?.max ?? UInt64.max
        }

        return detailedFrequencyRanges.contains { $0.contains(frequency) }
    }

    /// Check if the radio can transmit on a given frequency
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: `true` if the radio can transmit on this frequency
    func canTransmit(on frequency: UInt64) -> Bool {
        // If no detailed ranges, assume can transmit if frequency is valid
        if detailedFrequencyRanges.isEmpty {
            return isFrequencyValid(frequency)
        }

        return detailedFrequencyRanges.first { $0.contains(frequency) }?.canTransmit ?? false
    }

    /// Get supported modes for a specific frequency
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: Set of modes supported at this frequency, or all supported modes if not specified
    func supportedModes(for frequency: UInt64) -> Set<Mode> {
        // If no detailed ranges, return all supported modes
        if detailedFrequencyRanges.isEmpty {
            return supportedModes
        }

        return detailedFrequencyRanges.first { $0.contains(frequency) }?.modes ?? []
    }

    /// Get band name for a frequency (e.g., "40m", "20m")
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: Band name if available, otherwise `nil`
    func bandName(for frequency: UInt64) -> String? {
        return detailedFrequencyRanges.first { $0.contains(frequency) }?.bandName
    }

    /// Get the detailed frequency range that contains the given frequency
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: The `DetailedFrequencyRange` containing this frequency, or `nil` if not found
    func frequencyRange(containing frequency: UInt64) -> DetailedFrequencyRange? {
        return detailedFrequencyRanges.first { $0.contains(frequency) }
    }

    /// Check if a frequency is within an amateur radio band for this radio's region
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: `true` if the frequency is within an amateur band for the configured region
    func isInAmateurBand(_ frequency: UInt64) -> Bool {
        switch region {
        case .region1:
            return Region1AmateurBand.band(for: frequency) != nil
        case .region2:
            return Region2AmateurBand.band(for: frequency) != nil
        case .region3:
            return Region3AmateurBand.band(for: frequency) != nil
        }
    }

    /// Get the amateur band name for a frequency based on this radio's region
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: Amateur band name (e.g., "20m", "40m") or `nil` if not in an amateur band
    func amateurBandName(for frequency: UInt64) -> String? {
        switch region {
        case .region1:
            return Region1AmateurBand.band(for: frequency)?.displayName
        case .region2:
            return Region2AmateurBand.band(for: frequency)?.displayName
        case .region3:
            return Region3AmateurBand.band(for: frequency)?.displayName
        }
    }

    /// Check if both the radio supports the frequency AND it's within amateur band allocations
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: `true` if the frequency is both valid for the radio and within amateur bands
    func isValidAmateurFrequency(_ frequency: UInt64) -> Bool {
        return isFrequencyValid(frequency) && isInAmateurBand(frequency)
    }
}
