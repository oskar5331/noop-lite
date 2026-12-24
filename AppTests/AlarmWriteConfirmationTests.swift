import XCTest
import WhoopProtocol
@testable import NoopLite

/// Pure rules for the pending alarm write: matching outcomes, the timeout, the buzz and the card.
final class AlarmWriteConfirmationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let batch = UUID()

    private func pendingWrite(_ trigger: AlarmWriteTrigger = .background) -> AlarmWriteConfirmation {
        var confirmation = AlarmWriteConfirmation()
        confirmation.sent(batch: batch, trigger: trigger, now: now)
        return confirmation
    }

    func testMatchingConfirmationSettlesTheWrite() {
        var confirmation = pendingWrite()
        XCTAssertEqual(confirmation.state, .pending)
        XCTAssertEqual(confirmation.resolve(.confirmed(batch: batch, count: 3), confirmBuzz: false),
                       .confirmed(count: 3, buzz: false))
        XCTAssertEqual(confirmation.state, .confirmed)
        XCTAssertNil(confirmation.pending)
    }

    func testStaleBatchIsIgnored() {
        var confirmation = pendingWrite()
        XCTAssertNil(confirmation.resolve(.confirmed(batch: UUID(), count: 3), confirmBuzz: true))
        XCTAssertNil(confirmation.resolve(.failed(batch: UUID(), reason: "lost"), confirmBuzz: true))
        XCTAssertEqual(confirmation.state, .pending)
    }

    func testFailureKeepsTheReason() {
        var confirmation = pendingWrite()
        XCTAssertEqual(confirmation.resolve(.failed(batch: batch, reason: "lost"), confirmBuzz: true),
                       .failed(reason: "lost"))
        XCTAssertEqual(confirmation.state, .failed(reason: "lost"))
    }

    func testTimeoutFailsOnlyFromTheDeadlineOn() {
        var confirmation = pendingWrite()
        let limit = AlarmWriteConfirmation.confirmTimeoutSeconds
        XCTAssertNil(confirmation.timeOut(now: now.addingTimeInterval(limit - 1)))
        XCTAssertEqual(confirmation.timeOut(now: now.addingTimeInterval(limit)),
                       .failed(reason: "no confirmation in 10 s"))
        XCTAssertNil(confirmation.resolve(.confirmed(batch: batch, count: 3), confirmBuzz: true), "too late")
        XCTAssertTrue(confirmation.state.isFailed)
    }

    func testBuzzRule() {
        XCTAssertTrue(AlarmWriteConfirmation.shouldBuzz(trigger: .manual, confirmBuzz: false))
        XCTAssertTrue(AlarmWriteConfirmation.shouldBuzz(trigger: .manual, confirmBuzz: true))
        XCTAssertTrue(AlarmWriteConfirmation.shouldBuzz(trigger: .listEdit, confirmBuzz: true))
        XCTAssertFalse(AlarmWriteConfirmation.shouldBuzz(trigger: .listEdit, confirmBuzz: false))
        XCTAssertFalse(AlarmWriteConfirmation.shouldBuzz(trigger: .background, confirmBuzz: true))
    }

    func testABackgroundRewriteInheritsTheUsersPendingRequest() {
        var confirmation = pendingWrite(.manual)
        let next = UUID()
        confirmation.sent(batch: next, trigger: .background, now: now)
        XCTAssertNil(confirmation.resolve(.confirmed(batch: batch, count: 3), confirmBuzz: false))
        XCTAssertEqual(confirmation.resolve(.confirmed(batch: next, count: 3), confirmBuzz: false),
                       .confirmed(count: 3, buzz: true))
    }

    func testAHeldRequestAppliesToTheRetryOnce() {
        var confirmation = AlarmWriteConfirmation()
        confirmation.hold(.manual)
        XCTAssertEqual(confirmation.effectiveTrigger(.background), .manual)
        confirmation.sent(batch: batch, trigger: confirmation.effectiveTrigger(.background), now: now)
        XCTAssertEqual(confirmation.pending?.trigger, .manual)
        XCTAssertEqual(confirmation.effectiveTrigger(.background), .background)
    }

    func testRestoredPendingBecomesFailed() {
        XCTAssertEqual(AlarmWriteConfirmation(restoring: .pending).state,
                       .failed(reason: AlarmWriteConfirmation.interruptedReason))
        XCTAssertEqual(AlarmWriteConfirmation(restoring: .confirmed).state, .confirmed)
        XCTAssertEqual(AlarmWriteConfirmation(restoring: .failed(reason: "lost")).state, .failed(reason: "lost"))
    }

    func testFailedStateMarksWantedAlarmsNotSet() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        let alarms = [StrapAlarm(minutes: 7 * 60, weekdays: [], label: "Once")]
        let plan = AlarmPlanner.plan(alarms: alarms, now: now, calendar: utc)
        let loaded = LoadedAlarms(slots: plan.slots, writtenAt: now)
        func notSet(_ state: AlarmWriteState, _ list: [StrapAlarm]) -> Bool {
            AlarmWriteConfirmation.alarmsNotSet(state: state, alarms: list, loaded: loaded, now: now, calendar: utc)
        }
        XCTAssertFalse(notSet(.confirmed, alarms))
        XCTAssertFalse(notSet(.pending, alarms))
        XCTAssertTrue(notSet(.failed(reason: "lost"), alarms))
        let none = AlarmWriteConfirmation.alarmsNotSet(state: .failed(reason: "lost"), alarms: [], loaded: nil,
                                                       now: now, calendar: utc)
        XCTAssertFalse(none, "no wanted alarm, no card")
    }

    func testAManualSyncThatCouldNotBeSentShowsAsFailed() {
        var confirmation = AlarmWriteConfirmation()
        confirmation.failUnsent(reason: "strap not connected")
        XCTAssertEqual(confirmation.state, .failed(reason: "strap not connected"))
        XCTAssertNil(confirmation.pending)
    }

    func testOnlyALostWriteAsksForARewrite() {
        XCTAssertTrue(AlarmWriteConfirmation.shouldRewrite(afterFailure: AlarmWriteConfirmation.timeoutReason))
        XCTAssertTrue(AlarmWriteConfirmation.shouldRewrite(afterFailure: "disconnected"))
        XCTAssertFalse(AlarmWriteConfirmation.shouldRewrite(afterFailure: AlarmWriteOutcome.notPairedReason))
        XCTAssertFalse(AlarmWriteConfirmation.shouldRewrite(afterFailure: AlarmWriteOutcome.noSlotsReason))
    }
}
