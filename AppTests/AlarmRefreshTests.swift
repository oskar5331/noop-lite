import XCTest
import WhoopProtocol
@testable import NoopLite

final class AlarmRefreshTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let id = UUID()

    private func slot(_ n: UInt8, in seconds: TimeInterval) -> PlannedSlot {
        PlannedSlot(slotId: n, occurrence: AlarmOccurrence(fireAt: now.addingTimeInterval(seconds),
                                                           alarmIds: [id], crescendo: false))
    }

    private func decide(plan: [PlannedSlot], loaded: [PlannedSlot]?, ready: Bool = true,
                        testActive: Bool = false) -> AlarmRefreshDecision {
        AlarmRefreshDecision.decide(slotTestActive: testActive, plan: AlarmSlotPlan(slots: plan),
                                    loaded: loaded.map { LoadedAlarms(slots: $0, writtenAt: now) },
                                    channelReady: ready, now: now)
    }

    func testSlotTestWinsOverEverything() {
        XCTAssertEqual(decide(plan: [slot(1, in: 3600)], loaded: nil, testActive: true), .slotTestActive)
    }

    func testUnchangedPlanIsUpToDate() {
        let s = slot(1, in: 3600)
        XCTAssertEqual(decide(plan: [s], loaded: [s], ready: false), .upToDate)
    }

    func testHeldAlarmAboutToRingBlocksWithRetryAfterTheGuard() {
        let held = slot(1, in: 60)
        let decision = decide(plan: [slot(1, in: 7200)], loaded: [held])
        let expected = held.occurrence.fireAt.addingTimeInterval(AlarmPlanner.rewriteGuardAfterSeconds
            + AlarmRefreshDecision.retryMarginSeconds)
        XCTAssertEqual(decision, .blocked(retryAt: expected))
    }

    func testChangedPlanWithoutConnectionIsNotConnected() {
        XCTAssertEqual(decide(plan: [slot(1, in: 3600)], loaded: [slot(1, in: 7200)], ready: false), .notConnected)
    }

    func testChangedPlanWithConnectionWrites() {
        let plan = [slot(1, in: 3600)]
        XCTAssertEqual(decide(plan: plan, loaded: nil), .write(AlarmSlotPlan(slots: plan)))
    }

    func testNextWakeIsJustAfterTheNextHeldAlarm() {
        let loaded = LoadedAlarms(slots: [slot(1, in: -600), slot(2, in: 3600), slot(3, in: 7200)], writtenAt: now)
        XCTAssertEqual(AlarmRefreshDecision.nextWake(decision: .upToDate, loaded: loaded, now: now),
                       now.addingTimeInterval(3600 + AlarmRefreshDecision.afterFireRefreshSeconds))
        XCTAssertNil(AlarmRefreshDecision.nextWake(decision: .upToDate, loaded: nil, now: now))
        let retry = now.addingTimeInterval(30)
        XCTAssertEqual(AlarmRefreshDecision.nextWake(decision: .blocked(retryAt: retry), loaded: loaded, now: now), retry)
    }

    func testFiredMatchPicksTheClosestWithinFiveMinutes() {
        let loaded = LoadedAlarms(slots: [slot(1, in: -200), slot(2, in: -20), slot(3, in: 3600)], writtenAt: now)
        XCTAssertEqual(AlarmFiredMatch.occurrence(in: loaded, now: now)?.fireAt, now.addingTimeInterval(-20))
        XCTAssertNil(AlarmFiredMatch.occurrence(in: LoadedAlarms(slots: [slot(1, in: 3600)], writtenAt: now), now: now))
    }

    func testReminderDetailNamesTheEndOfCoverage() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        let monday7 = Date(timeIntervalSince1970: 1_700_463_600)   // Mon 2023-11-20 07:00 UTC
        let text = AlarmReminderText.detail(lastFireAt: monday7, calendar: cal, locale: Locale(identifier: "en_US_POSIX"))
        XCTAssertEqual(text, "Alarms after 07:00 Mon aren't on the strap")
    }
}
