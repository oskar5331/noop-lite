import XCTest
@testable import NoopLite

final class WorkoutTextTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    /// 2026-12-17 18:30:00 UTC, a Thursday.
    private let now = Date(timeIntervalSince1970: 1_797_532_200)

    private func date(_ day: Int, _ month: Int, _ year: Int = 2026, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? now
    }

    func testDuration() {
        XCTAssertEqual(WorkoutText.duration(seconds: 0), "0:00")
        XCTAssertEqual(WorkoutText.duration(seconds: 59), "0:59")
        XCTAssertEqual(WorkoutText.duration(seconds: 1_840), "30:40")
        XCTAssertEqual(WorkoutText.duration(seconds: 3_600), "1:00:00")
        XCTAssertEqual(WorkoutText.duration(seconds: 5_045), "1:24:05")
        XCTAssertEqual(WorkoutText.duration(seconds: -5), "0:00")
    }

    func testElapsedIsWholeSeconds() {
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(WorkoutText.elapsed(since: start, now: start.addingTimeInterval(61.9)), "1:01")
        XCTAssertEqual(WorkoutText.elapsed(since: start, now: start.addingTimeInterval(-3)), "0:00")
    }

    func testRestCountdownRoundsUp() {
        XCTAssertEqual(WorkoutText.restCountdown(72), "1:12")
        XCTAssertEqual(WorkoutText.restCountdown(0.2), "0:01")
        XCTAssertEqual(WorkoutText.restCountdown(0), "0:00")
    }

    func testRestSettingLineShowsOnlyWhenTheTimerIsOn() {
        var setup = WorkoutSetup()
        XCTAssertNil(WorkoutText.restSetting(setup))
        setup.restTimerOn = true
        XCTAssertNil(WorkoutText.restSetting(setup), "no time set yet")
        setup.restSeconds = 90
        XCTAssertEqual(WorkoutText.restSetting(setup), "Rest 1:30 after each mark")
        XCTAssertNil(WorkoutText.restSetting(nil))
    }

    func testDateLabel() {
        XCTAssertEqual(WorkoutText.dateLabel(date(17, 12, hour: 8), now: now, calendar: calendar), "Today 08:00")
        XCTAssertEqual(WorkoutText.dateLabel(date(15, 12), now: now, calendar: calendar), "Tue 15 Dec")
    }

    func testDateLabelUsesTheCalendarsTimeZone() {
        var tokyo = calendar
        tokyo.timeZone = TimeZone(secondsFromGMT: 9 * 3_600) ?? .gmt
        // now is 03:30 on the 18th in this zone, so noon UTC on the 17th is yesterday.
        XCTAssertEqual(WorkoutText.dateLabel(date(17, 12), now: now, calendar: tokyo), "Thu 17 Dec")
    }

    func testMonthTitleAddsOtherYears() {
        XCTAssertEqual(WorkoutText.monthTitle(date(1, 12), now: now, calendar: calendar), "DECEMBER")
        XCTAssertEqual(WorkoutText.monthTitle(date(30, 11, 2025), now: now, calendar: calendar), "NOVEMBER 2025")
    }

    func testSummaryLine() {
        let start = Int(date(15, 12).timeIntervalSince1970)
        XCTAssertEqual(WorkoutText.summaryLine(startedAt: start, endedAt: start + 3_130, avgBpm: 117.6, maxBpm: 149,
                                               now: now, calendar: calendar),
                       "Tue 15 Dec · 52:10 · avg 118 · max 149")
        XCTAssertEqual(WorkoutText.summaryLine(startedAt: start, endedAt: start + 60, avgBpm: nil, maxBpm: nil,
                                               now: now, calendar: calendar),
                       "Tue 15 Dec · 1:00")
    }

    func testOpenWorkoutIsMeasuredToNow() {
        let start = Int(now.timeIntervalSince1970) - 90
        XCTAssertEqual(WorkoutText.summaryLine(startedAt: start, endedAt: nil, avgBpm: nil, maxBpm: nil,
                                               now: now, calendar: calendar),
                       "Today 18:28 · 1:30")
    }

    func testGroupedByMonthKeepsOrder() {
        let dates = [date(17, 12), date(2, 12), date(28, 11), date(3, 11), date(20, 12, 2025)]
        let groups = WorkoutText.groupedByMonth(dates, date: { $0 }, now: now, calendar: calendar)
        XCTAssertEqual(groups.map(\.title), ["DECEMBER", "NOVEMBER", "DECEMBER 2025"])
        XCTAssertEqual(groups.map(\.items.count), [2, 2, 1])
        XCTAssertTrue(WorkoutText.groupedByMonth([Date](), date: { $0 }, now: now, calendar: calendar).isEmpty)
    }

    func testRestChoicesFollowSetupBounds() {
        XCTAssertEqual(WorkoutText.restChoices.first, WorkoutSetup.restMinSeconds)
        XCTAssertEqual(WorkoutText.restChoices.last, WorkoutSetup.restMaxSeconds)
        XCTAssertTrue(WorkoutText.restChoices.allSatisfy { ($0 - WorkoutSetup.restMinSeconds) % WorkoutSetup.restStepSeconds == 0 })
    }

    func testNearestRestChoice() {
        XCTAssertEqual(WorkoutText.nearestRestChoice(nil), WorkoutText.defaultRestSeconds)
        XCTAssertEqual(WorkoutText.nearestRestChoice(1), WorkoutSetup.restMinSeconds)
        XCTAssertEqual(WorkoutText.nearestRestChoice(9_999), WorkoutSetup.restMaxSeconds)
        XCTAssertEqual(WorkoutText.nearestRestChoice(92), 90)
    }

    func testHRWindowDropsSamplesBeforeStart() {
        let start = Date(timeIntervalSince1970: 100)
        let session = [SessionHR.Sample(at: Date(timeIntervalSince1970: 90), bpm: 80),
                       SessionHR.Sample(at: Date(timeIntervalSince1970: 95), bpm: nil),
                       SessionHR.Sample(at: start, bpm: 90),
                       SessionHR.Sample(at: Date(timeIntervalSince1970: 101), bpm: 95)]
        XCTAssertEqual(WorkoutHRWindow.samples(session, since: start).map(\.bpm), [90, 95])
    }
}

final class WorkoutTypeSectionsTests: XCTestCase {
    func testGroupsByLetterSortedIgnoringCase() {
        let sections = WorkoutTypeSections.sections(["Yoga", "boxing", "Badminton", "Archery", "Boot camp"])
        XCTAssertEqual(sections.map(\.letter), ["A", "B", "Y"])
        XCTAssertEqual(sections[1].names, ["Badminton", "boxing", "Boot camp"].sorted { $0.lowercased() < $1.lowercased() })
    }

    func testNonLetterNamesGoUnderHash() {
        let sections = WorkoutTypeSections.sections(["Zumba", "(other)"])
        XCTAssertEqual(sections.map(\.letter), ["#", "Z"])
    }

    func testEveryCatalogEntryAppearsOnce() {
        let names = WorkoutCatalog.all.map(\.name)
        XCTAssertEqual(WorkoutTypeSections.sections(names).flatMap(\.names).count, names.count)
    }

    func testEmptyInput() {
        XCTAssertTrue(WorkoutTypeSections.sections([]).isEmpty)
    }
}
