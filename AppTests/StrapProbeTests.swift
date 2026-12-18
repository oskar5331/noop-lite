import XCTest
@testable import NoopLite

final class StrapProbeTests: XCTestCase {
    func testTestAlarmFiresAFullTwoMinutesAfterTheTap() {
        let now = Date(timeIntervalSince1970: 1_797_471_524.5)   // 03:38:44.5 Tallinn, the reported tap
        let when = StrapProbe.testAlarmDate(now: now)
        XCTAssertEqual(when.timeIntervalSince1970, 1_797_471_645)   // 03:40:45, not 03:40:00
        XCTAssertGreaterThanOrEqual(when.timeIntervalSince(now), 120)
        XCTAssertLessThan(when.timeIntervalSince(now), 121)
    }

    func testLeadIsAtLeastOneMinute() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(StrapProbe.testAlarmDate(now: now, leadMinutes: 0), now.addingTimeInterval(60))
    }

    func testBuzzChoicesNeverExceedTheCap() {
        XCTAssertTrue(StrapProbe.buzzChoices.allSatisfy { $0 >= 1 && $0 <= StrapProbe.maxBuzzLoops })
        XCTAssertLessThanOrEqual(StrapProbe.maxBuzzLoops, 5)
    }
}
