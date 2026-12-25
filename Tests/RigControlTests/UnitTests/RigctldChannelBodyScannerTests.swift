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

    // Conversions as fscanf makes them, measured with `rigctld -m 1` at
    // ba5c3640c (`H 0` then `f`, `1f`, `-f`, `1 1 fz f`).

    @Test func aRefusedIntegerConsumesNothing() {
        var scanner = RigctldChannelBodyScanner()
        scanner.feed("  f")
        #expect(scanner.nextInteger(hex: false) == nil)
        #expect(scanner.remainder == "f")
        scanner.feed("-f")                       // the sign is pushed back too
        #expect(scanner.nextInteger(hex: false) == nil)
        #expect(scanner.remainder == "-f")
    }

    @Test func anIntegerStopsAtTheFirstNonDigit() {
        var scanner = RigctldChannelBodyScanner()
        scanner.feed("1f")
        #expect(scanner.nextInteger(hex: false) == "1")
        #expect(scanner.nextInteger(hex: false) == nil)
        #expect(scanner.remainder == "f")
        scanner.feed("-25 +7 1.5")
        #expect(scanner.nextInteger(hex: false) == "-25")
        #expect(scanner.nextInteger(hex: false) == "7")
        #expect(scanner.nextInteger(hex: false) == "1")
        #expect(scanner.remainder == ".5")
    }

    @Test func hexTakesAnOptionalPrefix() {
        var scanner = RigctldChannelBodyScanner()
        scanner.feed("0x1F 2a 0xg")
        #expect(scanner.nextInteger(hex: true) == "1F")
        #expect(scanner.nextInteger(hex: true) == "2a")
        #expect(scanner.nextInteger(hex: true) == "0")
        #expect(scanner.remainder == "xg")
    }

    @Test func aRefusedStringHasConsumedItsWord() {
        var scanner = RigctldChannelBodyScanner()
        scanner.feed("fz f")
        #expect(scanner.nextString(maxLength: 127) == "fz")
        #expect(scanner.remainder == "f")
    }

    @Test func aWidthSplitsALongWord() {
        var scanner = RigctldChannelBodyScanner()
        scanner.feed("ABCDEFGHIJKL 5")
        #expect(scanner.nextString(maxLength: 10) == "ABCDEFGHIJ")
        #expect(scanner.nextString(maxLength: 10) == "KL")
        #expect(scanner.nextInteger(hex: false) == "5")
        #expect(scanner.remainder == nil)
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
