import XCTest
@testable import NoopLite

final class TestCardPlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_534_000)   // fixed instant; no real clock

    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? cal.timeZone
        return cal
    }

    func testCountdownIsTenMinutesAndStaleAfterFifteen() {
        let plan = TestCardPlan.make(nextAlarm: nil, now: now, calendar: utc)
        XCTAssertEqual(plan.title, "Test card")
        XCTAssertEqual(plan.startedAt, now)
        XCTAssertEqual(plan.countdownTo.timeIntervalSince(now), 600)
        XCTAssertEqual(plan.staleAt.timeIntervalSince(now), 900)
    }

    func testAlarmOffSaysNoAlarm() {
        XCTAssertEqual(TestCardPlan.make(nextAlarm: nil, now: now, calendar: utc).alarmText, "No alarm")
    }

    func testAlarmOnShowsItsTimeInTheCalendarsZone() {
        let alarm = utc.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 7, minute: 5))
        XCTAssertEqual(TestCardPlan.alarmText(alarm, calendar: utc), "Alarm 07:05")
        var tallinn = utc
        tallinn.timeZone = TimeZone(identifier: "Europe/Tallinn") ?? utc.timeZone
        XCTAssertEqual(TestCardPlan.alarmText(alarm, calendar: tallinn), "Alarm 09:05")
    }

    func testExpiryStartsAtTheStaleTime() {
        XCTAssertFalse(TestCardPlan.isExpired(startedAt: now, now: now.addingTimeInterval(899)))
        XCTAssertTrue(TestCardPlan.isExpired(startedAt: now, now: now.addingTimeInterval(900)))
    }

    func testLaunchKind() {
        XCTAssertEqual(TestCardPlan.launchKind(modelAgeSeconds: nil, everForeground: false), "no model yet")
        XCTAssertEqual(TestCardPlan.launchKind(modelAgeSeconds: 1.2, everForeground: false), "fresh background launch")
        XCTAssertEqual(TestCardPlan.launchKind(modelAgeSeconds: 3_600, everForeground: false),
                       "already running (background only)")
        XCTAssertEqual(TestCardPlan.launchKind(modelAgeSeconds: 2, everForeground: true),
                       "already running (was in foreground)")
    }

    func testProbeLinesStartWithProbe() {
        let entry = TestCardPlan.entryLine(source: "shortcut", launchKind: "fresh background launch",
                                           modelAgeSeconds: 1.25, appState: "background")
        XCTAssertEqual(entry, "Probe: test card shortcut: perform entered, launch=fresh background launch, "
                       + "modelAge=1.2s, appState=background")
        XCTAssertEqual(TestCardPlan.entryLine(source: "shortcut", launchKind: "no model yet", modelAgeSeconds: nil,
                                              appState: "background"),
                       "Probe: test card shortcut: perform entered, launch=no model yet, modelAge=none, appState=background")
        XCTAssertEqual(TestCardPlan.linkLine(connected: true, bonded: false),
                       "Probe: test card strap link connected=yes bonded=no")
    }
}
