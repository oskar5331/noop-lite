import XCTest
@testable import NoopLite

final class StrapProbeTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c
    }

    func testTestAlarmLandsOnAWholeMinuteTwoMinutesAhead() {
        let now = Date(timeIntervalSince1970: 1_700_000_000 + 37)   // 22:13:57 UTC
        let when = StrapProbe.testAlarmDate(now: now, calendar: utc)
        XCTAssertEqual(when.timeIntervalSince1970.truncatingRemainder(dividingBy: 60), 0)
        XCTAssertGreaterThan(when, now.addingTimeInterval(60))
        XCTAssertLessThanOrEqual(when, now.addingTimeInterval(120))
    }

    func testLeadIsAtLeastOneMinute() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertGreaterThan(StrapProbe.testAlarmDate(now: now, leadMinutes: 0, calendar: utc), now)
    }

    func testBuzzChoicesNeverExceedTheCap() {
        XCTAssertTrue(StrapProbe.buzzChoices.allSatisfy { $0 >= 1 && $0 <= StrapProbe.maxBuzzLoops })
        XCTAssertLessThanOrEqual(StrapProbe.maxBuzzLoops, 5)
    }
}
