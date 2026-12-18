import XCTest
@testable import NoopLite

final class StrapOffReminderPlanTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    func testOffSchedulesAfterTheDelay() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: false, at: at(0))
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(0)), .schedule(fireAt: at(10)))
    }

    func testBackOnCancels() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: false, at: at(0))
        plan.wrist(on: true, at: at(4))
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(4)), .cancel)
    }

    func testRepeatedOffKeepsTheFirstTime() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: false, at: at(0))
        plan.wrist(on: false, at: at(3))
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(3)), .schedule(fireAt: at(10)))
    }

    func testSwitchOffCancels() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: false, at: at(0))
        XCTAssertEqual(plan.decide(enabled: false, delayMinutes: 10, now: at(0)), .cancel)
    }

    func testNoReminderWhileCharging() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: false, at: at(0))
        plan.charging(true, at: at(1))
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(1)), .cancel)
    }

    func testLiftedOffTheChargerCountsFromWhenChargingStopped() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: false, at: at(0))
        plan.charging(true, at: at(1))
        plan.charging(false, at: at(60))
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(60)), .schedule(fireAt: at(70)))
    }

    func testUnknownChargingChangesNothing() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: false, at: at(0))
        plan.charging(true, at: at(1))
        plan.charging(nil, at: at(2))
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(2)), .cancel)
    }

    func testMissedOffCaughtUpFromHistoryUsesTheRealTime() {
        var plan = StrapOffReminderPlan()
        plan.bankedWrist(on: false, at: at(0), lastKnownChange: nil)
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(3)), .schedule(fireAt: at(10)))
    }

    func testOverdueCatchUpFiresSoon() {
        var plan = StrapOffReminderPlan()
        plan.bankedWrist(on: false, at: at(0), lastKnownChange: nil)
        let now = at(25)
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: now),
                       .schedule(fireAt: now.addingTimeInterval(StrapOffReminderPlan.minimumLeadSeconds)))
    }

    func testOlderBankedEventCannotUndoANewerLiveOne() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: true, at: at(5))
        plan.bankedWrist(on: false, at: at(2), lastKnownChange: at(5))
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(6)), .cancel)
    }

    func testMissedOnCaughtUpFromHistoryCancels() {
        var plan = StrapOffReminderPlan()
        plan.wrist(on: false, at: at(0))
        plan.bankedWrist(on: true, at: at(4), lastKnownChange: at(0))
        XCTAssertEqual(plan.decide(enabled: true, delayMinutes: 10, now: at(8)), .cancel)
    }
}

@MainActor
final class StrapOffReminderTests: XCTestCase {
    private final class FakeCenter: ReminderCenter {
        var added: [(String, Date)] = []
        var removed: [String] = []
        func add(identifier: String, title: String, body: String, at date: Date) { added.append((identifier, date)) }
        func remove(identifier: String) { removed.append(identifier) }
        func requestAuthorization(completion: @escaping (Bool, Error?) -> Void) {}
    }

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testSchedulesOnceThenCancelsWhenBackOn() {
        let center = FakeCenter()
        var lines: [String] = []
        let reminder = StrapOffReminder(center: center, settings: { (true, 10) }, log: { lines.append($0) })
        reminder.wrist(on: false, at: t0)
        reminder.refresh(now: t0.addingTimeInterval(30))   // nothing changed: no second add
        XCTAssertEqual(center.added.count, 1)
        XCTAssertEqual(center.added.first?.1, t0.addingTimeInterval(600))
        reminder.wrist(on: true, at: t0.addingTimeInterval(60))
        XCTAssertEqual(center.removed, [StrapOffReminder.identifier])
        XCTAssertNil(reminder.scheduledFireAt)
        XCTAssertEqual(lines.filter { $0.hasPrefix("Reminder:") }.count, 2, "\(lines)")
    }

    func testSwitchedOffNeverSchedules() {
        let center = FakeCenter()
        let reminder = StrapOffReminder(center: center, settings: { (false, 10) }, log: { _ in })
        reminder.wrist(on: false, at: t0)
        XCTAssertTrue(center.added.isEmpty)
    }

    func testDelayChangeReschedules() {
        let center = FakeCenter()
        var delay = 10
        let reminder = StrapOffReminder(center: center, settings: { (true, delay) }, log: { _ in })
        reminder.wrist(on: false, at: t0)
        delay = 30
        reminder.refresh(now: t0.addingTimeInterval(10))
        XCTAssertEqual(center.added.last?.1, t0.addingTimeInterval(1800))
    }
}
