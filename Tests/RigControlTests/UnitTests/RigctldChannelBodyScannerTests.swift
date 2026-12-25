import Foundation
import Testing
@testable import RigControl

/// `H` value scanning (rigctl_parse.c:1236-1505 at ba5c3640c): values are
/// whitespace-separated and may share lines; text after the last value on
/// its line is left for the next command.
@Suite struct RigctldChannelBodyScannerTests {

    /// Scans `count` values from `lines`; returns them, the remainder, and
    /// how many lines were read.
    private func scan(_ lines: [String], count: Int) -> (values: [String], remainder: String?, linesRead: Int) {
        var scanner = RigctldChannelBodyScanner()
        var input = lines[...]
        var values: [String] = []
        var linesRead = 0
        for _ in 0..<count {
            while scanner.needsLine, let line = input.popFirst() {
                scanner.feed(line)
                linesRead += 1
            }
            guard let token = scanner.nextToken() else { break }
            values.append(token)
        }
        return (values, scanner.remainder, linesRead)
    }

    @Test func oneValuePerLine() {
        let result = scan(["14074000", "USB", "2400"], count: 3)
        #expect(result.values == ["14074000", "USB", "2400"])
        #expect(result.remainder == nil)
        #expect(result.linesRead == 3)
    }

    @Test func valuesShareALine() {
        let result = scan(["14074000 USB", "2400"], count: 3)
        #expect(result.values == ["14074000", "USB", "2400"])
        #expect(result.remainder == nil)
    }

    @Test func blankLinesAndExtraWhitespaceAreSkipped() {
        let result = scan(["", "  \t", " 14074000\tUSB  ", "  2400  "], count: 3)
        #expect(result.values == ["14074000", "USB", "2400"])
        #expect(result.remainder == nil)
        #expect(result.linesRead == 4)
    }

    @Test func textAfterTheLastValueIsLeftForTheNextCommand() {
        #expect(scan(["14074000 USB 2400 f"], count: 3).remainder == "f")
        // Leading spaces go (rigctld skips them silently); the rest is kept as sent.
        #expect(scan(["14074000", "USB 2400   F  7074000 "], count: 3).remainder == "F  7074000 ")
        #expect(scan(["14074000 USB 2400 \\get_freq"], count: 3).remainder == "\\get_freq")
    }

    @Test func noLineIsReadPastTheLastValue() {
        let result = scan(["14074000 USB 2400", "f"], count: 3)
        #expect(result.linesRead == 1)
        #expect(result.remainder == nil)
    }

    @Test func lineBufferReturnsAPushedLineFirst() {
        var buffer = LineBuffer()
        buffer.append(Data("m\npartial".utf8))
        buffer.pushFront("f")
        #expect(buffer.nextLine() == "f")
        #expect(buffer.nextLine() == "m")
        #expect(buffer.nextLine() == nil)
        #expect(buffer.takeRemainder() == "partial")
    }
}
