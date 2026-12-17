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
        // (due at fire + 60 s) must stay, and stay stored so a double-tap at fire + 40 s can still cancel it.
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

    func testNoBackupIsAddedOnceTheStrapAlarmFired() {
        // After a double-tap cancelled the backup, a refresh inside its 60 s window must not bring it back.
        let wanted = [(fireAt: now.addingTimeInterval(-10), title: "Alarm")]
        let diff = AlarmMirrorPlan.diff(desired: wanted, existing: [], now: now)
        XCTAssertTrue(diff.add.isEmpty)
    }
}
