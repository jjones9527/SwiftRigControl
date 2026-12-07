import Foundation

/// A radio's real-time clock reading, in the fields Hamlib's
/// `rig_set_clock` / `rig_get_clock` use.
///
/// ```swift
/// try await rig.setRadioClock(RigClock(year: 2026, month: 12, day: 6, hour: 14, minute: 30, utcOffset: -500))
/// let clock = try await rig.radioClock()
/// ```
public struct RigClock: Sendable, Equatable {
    /// Four-digit year, 2000 ... 2099.
    public var year: Int
    /// Month, 1 ... 12.
    public var month: Int
    /// Day of month.
    public var day: Int
    /// Hour, 0 ... 23.
    public var hour: Int
    /// Minute, 0 ... 59.
    public var minute: Int
    /// Second, 0 ... 59. Radios without a seconds field ignore it when
    /// written and report 0 when read.
    public var second: Int
    /// Offset from UTC as a signed `±HHMM` integer (for example -500 is
    /// UTC-05:00). Radios without an offset setting accept only 0.
    public var utcOffset: Int

    /// Creates a clock value.
    public init(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int = 0, utcOffset: Int = 0) {
        self.year = year; self.month = month; self.day = day
        self.hour = hour; self.minute = minute; self.second = second
        self.utcOffset = utcOffset
    }

    /// Throws `RigError.invalidParameter` unless every field is in range
    /// (including the day for the month and leap years).
    public func validate() throws {
        guard (2000...2099).contains(year), (1...12).contains(month) else {
            throw RigError.invalidParameter("Clock date out of range")
        }
        let lengths = [31, year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...lengths[month - 1]).contains(day), (0...23).contains(hour),
              (0...59).contains(minute), (0...59).contains(second) else {
            throw RigError.invalidParameter("Clock time out of range")
        }
        guard abs(utcOffset) / 100 <= 23, abs(utcOffset) % 100 <= 59 else {
            throw RigError.invalidParameter("UTC offset must be within ±2359")
        }
    }
}
