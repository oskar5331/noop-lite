import XCTest
import WhoopProtocol
@testable import NoopLite

final class AlarmSlotTestPlanTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        return c
    }
    // 22:13:57 UTC
    private let now = Date(timeIntervalSince1970: 1_700_000_037)

    private func plan(_ k: AlarmSlotTestKind, at n: Date? = nil) -> AlarmSlotTestPlan {
        AlarmSlotTestPlan.make(k, now: n ?? now, calendar: utc)
    }

    func testEveryPlanIsInTheFutureOnWholeMinutesWithValidIds() {
        for kind in AlarmSlotTestKind.allCases {
            for offset in [0.0, 1, 30, 59, 60, 61] {
                let n = now.addingTimeInterval(offset)
                let p = plan(kind, at: n)
                XCTAssertFalse(p.steps.isEmpty)
                for s in p.steps {
                    XCTAssertTrue(AlarmPayload.alarmIdRange.contains(s.slotId))
                    XCTAssertGreaterThanOrEqual(s.fireAt.timeIntervalSince(n), AlarmSlotTestPlan.minLeadSeconds)
                }
                XCTAssertEqual(p.steps[0].fireAt.timeIntervalSince1970.truncatingRemainder(dividingBy: 60), 0)
            }
        }
    }

    func testSixSlots() {
        let p = plan(.sixSlots)
        XCTAssertEqual(p.steps.map(\.slotId), [1, 2, 3, 4, 5, 6])
        XCTAssertTrue(p.steps.allSatisfy { $0.pattern == .standard })
        for i in 1..<p.steps.count {
            XCTAssertEqual(p.steps[i].fireAt.timeIntervalSince(p.steps[i - 1].fireAt), AlarmSlotTestPlan.slotSpacingSeconds)
        }
        // 22:13:57 + 2 min = 22:15:57 -> next whole minute 22:16:00
        XCTAssertEqual(p.steps[0].fireAt.timeIntervalSince1970, 1_700_000_160)
        XCTAssertEqual(p.endDate, p.steps[5].fireAt.addingTimeInterval(AlarmSlotTestPlan.endGraceSeconds))
    }

    func testCollision() {
        let p = plan(.collision)
        XCTAssertEqual(p.steps.map(\.slotId), [2, 3, 4])
        XCTAssertEqual(p.steps[0].fireAt, p.steps[1].fireAt)
        XCTAssertEqual(p.steps[2].fireAt.timeIntervalSince(p.steps[0].fireAt), AlarmSlotTestPlan.collisionOffsetSeconds)
        XCTAssertEqual(p.endDate, p.steps[2].fireAt.addingTimeInterval(AlarmSlotTestPlan.endGraceSeconds))
    }

    func testPatterns() {
        let p = plan(.patterns)
        XCTAssertEqual(p.steps.map(\.slotId), [2, 3, 4, 5])
        XCTAssertEqual(p.steps.map(\.pattern), [.standard, .standardCrescendo, .tripleBuzz, .effect152])
        XCTAssertEqual(p.steps[3].fireAt.timeIntervalSince(p.steps[0].fireAt), 3 * AlarmSlotTestPlan.slotSpacingSeconds)
    }

    func testPhoneAwayIsAtLeastThreeMinutesOut() {
        for offset in [0.0, 30, 59] {
            let n = now.addingTimeInterval(offset)
            let p = plan(.phoneAway, at: n)
            XCTAssertEqual(p.steps.map(\.slotId), [6])
            XCTAssertGreaterThanOrEqual(p.steps[0].fireAt.timeIntervalSince(n), AlarmSlotTestPlan.phoneAwayLeadSeconds)
            XCTAssertEqual(p.steps[0].fireAt.timeIntervalSince1970.truncatingRemainder(dividingBy: 60), 0)
        }
    }

    func testOnlySixSlotsTouchesTheDailyAlarmSlot() {
        for kind in AlarmSlotTestKind.allCases where kind != .sixSlots {
            XCTAssertFalse(plan(kind).steps.contains { $0.slotId == 1 })
        }
    }

    func testActiveGuard() {
        let until = now.addingTimeInterval(10)
        XCTAssertTrue(AlarmSlotTestPlan.isActive(until: until, now: now))
        XCTAssertFalse(AlarmSlotTestPlan.isActive(until: until, now: until))
        XCTAssertFalse(AlarmSlotTestPlan.isActive(until: nil, now: now))
    }
}
