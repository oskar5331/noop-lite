import XCTest
import WhoopProtocol
@testable import NoopLite

final class AlarmMirrorTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func occurrence(_ seconds: TimeInterval, _ ids: [UUID]) -> AlarmOccurrence {
        AlarmOccurrence(fireAt: now.addingTimeInterval(seconds), alarmIds: ids, crescendo: false)
    }

    func testTitleJoinsLabelsOrFallsBack() {
        let a = UUID(), b = UUID()
        XCTAssertEqual(AlarmMirrorPlan.title(for: occurrence(0, [a, b]), labels: [a: "Gym", b: "Work"]), "Gym, Work")
        XCTAssertEqual(AlarmMirrorPlan.title(for: occurrence(0, [a]), labels: [a: ""]), "Alarm")
    }

    func testDesiredSkipsBackupsThatAlreadyRang() {
        let slots = [PlannedSlot(slotId: 1, occurrence: occurrence(-120, [])),
                     PlannedSlot(slotId: 2, occurrence: occurrence(-30, [])),
                     PlannedSlot(slotId: 3, occurrence: occurrence(600, []))]
        let wanted = AlarmMirrorPlan.desired(slots: slots, labels: [:], now: now)
        XCTAssertEqual(wanted.map(\.fireAt), [now.addingTimeInterval(-30), now.addingTimeInterval(600)])
    }

    func testDiffKeepsAddsAndCancelsOnlyPendingOnes() {
        let kept = MirrorAlarm(id: UUID(), occurrenceFireAt: now.addingTimeInterval(600), title: "Alarm")
        let stale = MirrorAlarm(id: UUID(), occurrenceFireAt: now.addingTimeInterval(1200), title: "Alarm")
        // Strap fired 90 s ago, so its backup has been ringing for 30 s: never cancelled from here, and past the ring window.
        let ringing = MirrorAlarm(id: UUID(), occurrenceFireAt: now.addingTimeInterval(-90), title: "Alarm")
        let wanted = [(fireAt: now.addingTimeInterval(600), title: "Alarm"), (fireAt: now.addingTimeInterval(1800), title: "Alarm")]
        let diff = AlarmMirrorPlan.diff(desired: wanted, existing: [kept, stale, ringing], now: now)
        XCTAssertEqual(diff.keep, [kept])
        XCTAssertEqual(diff.cancel, [stale])
        XCTAssertEqual(diff.add.map(\.fireAt), [now.addingTimeInterval(1800)])
        XCTAssertEqual(kept.ringsAt, now.addingTimeInterval(600 + AlarmMirrorPlan.backupDelaySeconds))
    }

    func testARewriteAfterTheFireGuardKeepsTheBackup() {
        // Field flow: strap fired, the refresh at fire + 36 s rewrites the slots without the fired one. Its backup
        // (due at fire + 60 s) must stay, and stay stored so a double-tap at fire + 40 s can still cancel it
        // (`AlarmMirror.cancelFired`, matched by time).
        let fire = now.addingTimeInterval(-(AlarmPlanner.rewriteGuardAfterSeconds + 1))
        let backup = MirrorAlarm(id: UUID(), occurrenceFireAt: fire, title: "Alarm")
        let diff = AlarmMirrorPlan.diff(desired: [], existing: [backup], now: now)
        XCTAssertTrue(diff.cancel.isEmpty)
        XCTAssertEqual(diff.keep, [backup])
        let later = fire.addingTimeInterval(AlarmAftermath.ringingWindowSeconds + 1)
        XCTAssertEqual(AlarmMirrorPlan.diff(desired: [], existing: [backup], now: later).keep, [])
        XCTAssertTrue(AlarmAftermath.ringingWindowSeconds > AlarmMirrorPlan.backupDelaySeconds)
        XCTAssertTrue(AlarmAftermath.ringingWindowSeconds < AlarmRefreshDecision.afterFireRefreshSeconds)
    }

    func testDoubleTapFindsFiredBackupsByTime() {
        let fired = MirrorAlarm(id: UUID(), occurrenceFireAt: now.addingTimeInterval(-40), title: "Alarm")
        let due = MirrorAlarm(id: UUID(), occurrenceFireAt: now.addingTimeInterval(3), title: "Alarm")
        let later = MirrorAlarm(id: UUID(), occurrenceFireAt: now.addingTimeInterval(600), title: "Alarm")
        let over = MirrorAlarm(id: UUID(), occurrenceFireAt: now.addingTimeInterval(-200), title: "Alarm")
        XCTAssertEqual(AlarmMirrorPlan.firedRecently([fired, due, later, over], now: now), [fired, due])
    }

    func testJustFiredFindsTheRingOfARemovedAlarm() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let ringAt = cal.date(from: DateComponents(year: 2027, month: 3, day: 1, hour: 7, minute: 0)) ?? now
        let alarm = StrapAlarm(minutes: 420, weekdays: AlarmDays.all)
        let tenLater = ringAt.addingTimeInterval(10)
        XCTAssertEqual(AlarmMirrorPlan.justFired(alarm, others: [], now: tenLater, calendar: cal), ringAt)
        // Another alarm rings in the same minute: its backup is still wanted.
        let twin = StrapAlarm(minutes: 420, weekdays: AlarmDays.all)
        XCTAssertNil(AlarmMirrorPlan.justFired(alarm, others: [twin], now: tenLater, calendar: cal))
        // A one-off the fire's refresh already switched off still counts as having rung.
        var oneOff = StrapAlarm(minutes: 420, weekdays: [])
        oneOff.enabled = false
        XCTAssertEqual(AlarmMirrorPlan.justFired(oneOff, others: [], now: tenLater, calendar: cal), ringAt)
        XCTAssertNil(AlarmMirrorPlan.justFired(alarm, others: [oneOff], now: tenLater, calendar: cal))
        // Long after the ring, or before it: nothing to cancel.
        XCTAssertNil(AlarmMirrorPlan.justFired(alarm, others: [], now: ringAt.addingTimeInterval(600), calendar: cal))
        XCTAssertNil(AlarmMirrorPlan.justFired(alarm, others: [], now: ringAt.addingTimeInterval(-10), calendar: cal))
    }

    func testNoBackupIsAddedOnceTheStrapAlarmFired() {
        // After a double-tap cancelled the backup, a refresh inside its 60 s window must not bring it back.
        let wanted = [(fireAt: now.addingTimeInterval(-10), title: "Alarm")]
        let diff = AlarmMirrorPlan.diff(desired: wanted, existing: [], now: now)
        XCTAssertTrue(diff.add.isEmpty)
    }
}
