import XCTest
@testable import DebugLog

final class MarkNoteTests: XCTestCase {
    private let markedAt = Date(timeIntervalSince1970: 1_797_600_000)

    func testNoteCarriesTheMarkNumberAndWholeSecondsSinceTheMark() {
        let line = MarkNote.line(number: 7, markedAt: markedAt, now: markedAt.addingTimeInterval(15.8),
                                 text: "Strap buzzed twice")
        XCTAssertEqual(line, "NOTE #7 (+15 s): Strap buzzed twice")
    }

    func testEmptyOrBlankNoteWritesNothing() {
        XCTAssertNil(MarkNote.line(number: 1, markedAt: markedAt, now: markedAt, text: ""))
        XCTAssertNil(MarkNote.line(number: 1, markedAt: markedAt, now: markedAt, text: "  \n "))
    }

    func testTextIsTrimmedAndCapped() {
        let long = String(repeating: "a", count: MarkNote.maxChars + 50)
        let line = MarkNote.line(number: 2, markedAt: markedAt, now: markedAt, text: "  \(long)\n")
        XCTAssertEqual(line, "NOTE #2 (+0 s): " + String(repeating: "a", count: MarkNote.maxChars))
    }

    func testClockSteppingBackNeverGivesANegativeOffset() {
        let line = MarkNote.line(number: 3, markedAt: markedAt, now: markedAt.addingTimeInterval(-4), text: "x")
        XCTAssertEqual(line, "NOTE #3 (+0 s): x")
    }
}

final class LogLineGlanceTests: XCTestCase {
    func testGlanceKeepsClockTimeAndText() {
        XCTAssertEqual(LogLine.glance("2026-12-18T13:52:04.123+02:00 +812.457 USER MARK #7"), "13:52:04 MARK #7")
        XCTAssertEqual(LogLine.glance("2026-12-18T13:52:19.000+02:00 +827.000 USER NOTE #7 (+15 s): a b"),
                       "13:52:19 NOTE #7 (+15 s): a b")
    }

    func testGlanceLeavesOtherShapesAlone() {
        XCTAssertEqual(LogLine.glance("# noop-lite debug log"), "# noop-lite debug log")
        XCTAssertEqual(LogLine.glance("2026-12-18T13:52:04.123+02:00 +1.000 NOPE text"),
                       "2026-12-18T13:52:04.123+02:00 +1.000 NOPE text")
    }
}
