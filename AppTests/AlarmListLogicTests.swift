import XCTest
import WhoopProtocol
@testable import NoopLite

/// Alarm screen wording and decisions: day words, rows, confirms, toasts, swipe actions, the not-set reason,
/// the hero transition pick and the edit draft. Fixed dates and a fixed UTC calendar only.
final class AlarmListLogicTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return c
    }

    /// Friday 18 Dec 2026, 22:00 UTC.
    private var now: Date { date(2026, 12, 18, 22, 0) }

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        utc.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi)) ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: Day words

    func testDayWord() {
        XCTAssertEqual(AlarmListText.dayWord(of: date(2026, 12, 18, 23, 30), now: now, calendar: utc), "Today")
        XCTAssertEqual(AlarmListText.dayWord(of: date(2026, 12, 19, 6, 45), now: now, calendar: utc), "Tomorrow")
        XCTAssertEqual(AlarmListText.dayWord(of: date(2026, 12, 21, 6, 45), now: now, calendar: utc), "Monday")
        XCTAssertEqual(AlarmListText.dayWord(of: date(2026, 12, 24, 6, 45), now: now, calendar: utc), "Thursday")
        XCTAssertEqual(AlarmListText.dayWord(of: date(2026, 12, 25, 6, 45), now: now, calendar: utc), "Fri 25 Dec")
        XCTAssertEqual(AlarmListText.dateWord(of: date(2026, 12, 22, 0, 0), calendar: utc), "Tue 22 Dec")
    }

    func testHeroCountdown() {
        XCTAssertEqual(AlarmListText.heroCountdown(fire: date(2026, 12, 18, 22, 57), now: now), "in 57 min")
        XCTAssertEqual(AlarmListText.heroCountdown(fire: date(2026, 12, 19, 7, 12), now: now), "in 9 h 12 min")
        XCTAssertEqual(AlarmListText.heroCountdown(fire: date(2026, 12, 22, 2, 0), now: now), "in 3 d 4 h")
    }

    // MARK: Rows

    func testDaysAndSubtitle() {
        let weekdays = StrapAlarm(minutes: 405, weekdays: [2, 3, 4, 5, 6], label: "Work")
        XCTAssertEqual(AlarmListText.subtitle(of: weekdays, next: nil, now: now, calendar: utc), "Work · Weekdays")
        let daily = StrapAlarm(minutes: 780, weekdays: AlarmDays.all)
        XCTAssertEqual(AlarmListText.subtitle(of: daily, next: nil, now: now, calendar: utc), "Daily")
        let weekend = StrapAlarm(minutes: 510, weekdays: [7, 1], label: "  Weekend ")
        XCTAssertEqual(AlarmListText.subtitle(of: weekend, next: nil, now: now, calendar: utc), "Weekend · Weekends")
        let tueThu = StrapAlarm(minutes: 330, weekdays: [5, 3], label: "Run")
        XCTAssertEqual(AlarmListText.subtitle(of: tueThu, next: nil, now: now, calendar: utc), "Run · Tue, Thu")
        let once = StrapAlarm(minutes: 840, label: "Nap")
        XCTAssertEqual(AlarmListText.subtitle(of: once, next: date(2026, 12, 18, 23, 0), now: now, calendar: utc),
                       "Nap · Today")
        XCTAssertEqual(AlarmListText.days(of: once, next: nil, now: now, calendar: utc), "")
        XCTAssertEqual(AlarmListText.subtitle(of: once, next: nil, now: now, calendar: utc), "Nap")
        let bare = StrapAlarm(minutes: 840)
        XCTAssertEqual(AlarmListText.subtitle(of: bare, next: nil, now: now, calendar: utc), "")
    }

    func testSkipPill() {
        XCTAssertEqual(AlarmListText.skipPill(skipped: date(2026, 12, 19, 6, 45), now: now, calendar: utc), "Skips tomorrow")
        XCTAssertEqual(AlarmListText.skipPill(skipped: date(2026, 12, 22, 6, 45), now: now, calendar: utc), "Skips Tue")
        XCTAssertEqual(AlarmListText.skipPill(skipped: date(2026, 12, 30, 6, 45), now: now, calendar: utc), "Skips Wed 30 Dec")
    }

    // MARK: Confirm, toast, swipe

    func testConfirmTitlesAndToasts() {
        let alarm = StrapAlarm(minutes: 405, weekdays: AlarmDays.all)
        XCTAssertEqual(AlarmConfirm.skip([alarm.id]).title(alarm: alarm, now: now, calendar: utc), "Skip 06:45 tomorrow?")
        XCTAssertEqual(AlarmConfirm.turnOff([alarm.id]).title(alarm: alarm, now: now, calendar: utc), "Turn off 06:45 alarm?")
        XCTAssertEqual(AlarmListText.skippedToast(minutes: 405, fire: date(2026, 12, 21, 6, 45), now: now, calendar: utc),
                       "Skipped 06:45 Monday")
        XCTAssertEqual(AlarmListText.turnedOffToast(minutes: 405), "06:45 alarm off")
        XCTAssertEqual(AlarmListText.deletedToast(minutes: 405), "06:45 alarm deleted")
        let none = StrapAlarm(minutes: 405, weekdays: [2], enabled: false)
        XCTAssertEqual(AlarmConfirm.skip([none.id]).title(alarm: none, now: now, calendar: utc), "Skip 06:45?")
    }

    func testSwipeActions() {
        XCTAssertEqual(AlarmSwipe.actions(for: StrapAlarm(minutes: 1), now: now), [.delete])
        XCTAssertEqual(AlarmSwipe.actions(for: StrapAlarm(minutes: 1, weekdays: [2]), now: now), [.skipNext, .delete])
        let skipped = StrapAlarm(minutes: 1, weekdays: [2], skippedOccurrence: date(2026, 12, 21, 0, 1))
        XCTAssertEqual(AlarmSwipe.actions(for: skipped, now: now), [.undoSkip, .delete])
        let staleSkip = StrapAlarm(minutes: 1, weekdays: [2], skippedOccurrence: date(2026, 12, 14, 0, 1))
        XCTAssertEqual(AlarmSwipe.actions(for: staleSkip, now: now), [.skipNext, .delete])
        let disabled = StrapAlarm(minutes: 1, weekdays: [2], enabled: false)
        XCTAssertEqual(AlarmSwipe.actions(for: disabled, now: now), [.delete])
    }

    func testUndoRestoresOnlyTouchedAlarms() {
        let a = StrapAlarm(minutes: 100, weekdays: [2]), b = StrapAlarm(minutes: 200, weekdays: [3])
        var edited = a
        edited.skippedOccurrence = date(2026, 12, 21, 0, 1)
        var other = b
        other.label = "Changed meanwhile"
        XCTAssertEqual(AlarmUndo.apply([a], deletedIndex: nil, to: [edited, other]), [a, other])
        let c = StrapAlarm(minutes: 300)
        XCTAssertEqual(AlarmUndo.apply([c], deletedIndex: 1, to: [a, b]), [a, c, b])
        XCTAssertEqual(AlarmUndo.apply([c], deletedIndex: 9, to: [a]), [a, c])
    }

    func testSkippedRingOnlyWhileAhead() {
        let ahead = StrapAlarm(minutes: 1, weekdays: [2], skippedOccurrence: date(2026, 12, 21, 0, 1))
        XCTAssertNotNil(AlarmSwipe.skippedRing(of: ahead, now: now))
        let past = StrapAlarm(minutes: 1, weekdays: [2], skippedOccurrence: date(2026, 12, 14, 0, 1))
        XCTAssertNil(AlarmSwipe.skippedRing(of: past, now: now))
        let oneOff = StrapAlarm(minutes: 1, skippedOccurrence: date(2026, 12, 21, 0, 1))
        XCTAssertNil(AlarmSwipe.skippedRing(of: oneOff, now: now))
    }

    func testRingingText() {
        XCTAssertEqual(AlarmListText.ringingTime(fire: date(2026, 12, 19, 6, 45), calendar: utc), "06:45")
        XCTAssertEqual(AlarmListText.ringingLabel(["Work", " ", "Gym"]), "Work · Gym")
        XCTAssertEqual(AlarmListText.ringingLabel(["", "  "]), "Alarm")
        XCTAssertEqual(AlarmListText.ringingLabel([]), "Alarm")
    }

    // MARK: Not set

    func testNotSetReason() {
        XCTAssertEqual(AlarmNotSetReason.choose(lastSyncError: nil, connected: false), .strapNotConnected)
        XCTAssertEqual(AlarmNotSetReason.choose(lastSyncError: nil, connected: true), .notWrittenYet)
        XCTAssertEqual(AlarmNotSetReason.notWrittenYet.actionTitle, "Retry")
        XCTAssertFalse(AlarmNotSetReason.notWrittenYet.opensSettings)
        XCTAssertEqual(AlarmNotSetReason.choose(lastSyncError: "Sync interrupted", connected: false), .strapNotConnected)
        XCTAssertEqual(AlarmNotSetReason.choose(lastSyncError: "Bluetooth is off. Turn it on to connect to your strap.", connected: false),
                       .bluetoothOff)
        XCTAssertEqual(AlarmNotSetReason.choose(lastSyncError: "noop-lite isn't allowed to use Bluetooth. Open iPhone Settings", connected: false),
                       .bluetoothNotAllowed)
        XCTAssertFalse(AlarmNotSetReason.strapNotConnected.opensSettings)
        XCTAssertTrue(AlarmNotSetReason.bluetoothOff.opensSettings)
        XCTAssertEqual(AlarmNotSetReason.bluetoothNotAllowed.text, "Bluetooth not allowed")
        XCTAssertEqual(AlarmNotSetReason.choose(lastSyncError: nil, connected: true, writeFailed: true), .notConfirmed)
        XCTAssertEqual(AlarmNotSetReason.choose(lastSyncError: nil, connected: false, writeFailed: true), .strapNotConnected)
        XCTAssertEqual(AlarmNotSetReason.notConfirmed.text, "Not confirmed by the strap")
        XCTAssertEqual(AlarmNotSetReason.notConfirmed.actionTitle, "Retry")
        XCTAssertFalse(AlarmNotSetReason.notConfirmed.opensSettings)
    }

    // MARK: Transition

    /// Seeded SplitMix64: predictable, but never a constant stream. A generator that always returns the same
    /// value can loop forever in `randomElement`'s rejection sampling (it hung the iOS test run).
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    func testTransitionNeverRepeatsAndCoversAll() {
        var seen = Set<Int>()
        for seed in UInt64(0)..<40 {
            var generator = SeededGenerator(state: seed)
            let pick = AlarmHeroTransition.random(avoiding: .flip, using: &generator)
            XCTAssertNotEqual(pick, .flip)
            if let index = AlarmHeroTransition.allCases.firstIndex(of: pick) { seen.insert(index) }
        }
        XCTAssertEqual(AlarmHeroTransition.allCases.count, 5)
        XCTAssertGreaterThanOrEqual(seen.count, 2)
        var first = SeededGenerator(state: 7), second = SeededGenerator(state: 7)
        XCTAssertEqual(AlarmHeroTransition.random(avoiding: nil, using: &first),
                       AlarmHeroTransition.random(avoiding: nil, using: &second))
    }

    // MARK: Draft

    func testDraftFromNilIsOneOffAtSeven() {
        let draft = AlarmDraft(nil, now: now)
        XCTAssertEqual(draft.minutes, 420)
        XCTAssertTrue(draft.isOneOff)
        let alarm = draft.alarm(now: now, calendar: utc)
        XCTAssertTrue(alarm.enabled)
        XCTAssertNil(alarm.skippedOccurrence)
    }

    func testDraftDaysMayBecomeEmpty() {
        var draft = AlarmDraft(StrapAlarm(minutes: 1, weekdays: [2]), now: now)
        draft.toggleDay(2)
        XCTAssertTrue(draft.isOneOff)
        draft.toggleDay(9)
        XCTAssertTrue(draft.weekdays.isEmpty)
        draft.toggleDay(3)
        XCTAssertEqual(draft.weekdays, [3])
    }

    func testDraftSkipTargetsNextRingAndKeepsHeldSkip() {
        let base = StrapAlarm(minutes: 405, weekdays: AlarmDays.all, label: " Work ")
        var draft = AlarmDraft(base, now: now)
        XCTAssertEqual(draft.skipTarget(now: now, calendar: utc), date(2026, 12, 19, 6, 45))
        XCTAssertNil(draft.alarm(now: now, calendar: utc).skippedOccurrence)
        draft.skipNext = true
        let skipped = draft.alarm(now: now, calendar: utc)
        XCTAssertEqual(skipped.skippedOccurrence, date(2026, 12, 19, 6, 45))
        XCTAssertEqual(skipped.label, "Work")
        // Editing an alarm that already has a skip keeps that exact instant.
        let held = date(2026, 12, 20, 6, 45)
        let editing = AlarmDraft(StrapAlarm(minutes: 405, weekdays: AlarmDays.all, skippedOccurrence: held), now: now)
        XCTAssertTrue(editing.skipNext)
        XCTAssertEqual(editing.alarm(now: now, calendar: utc).skippedOccurrence, held)
        XCTAssertEqual(editing.skipTarget(now: now, calendar: utc), held)
    }

    func testDraftRetimedDropsHeldSkipAndSaveEnables() {
        let held = date(2026, 12, 20, 6, 45)
        var draft = AlarmDraft(StrapAlarm(minutes: 405, weekdays: AlarmDays.all, enabled: false, skippedOccurrence: held), now: now)
        draft.minutes = 450
        XCTAssertTrue(draft.skipNext)
        XCTAssertEqual(draft.skipTarget(now: now, calendar: utc), date(2026, 12, 19, 7, 30))
        let saved = draft.savedAlarm(now: now, calendar: utc)
        XCTAssertEqual(saved.skippedOccurrence, date(2026, 12, 19, 7, 30))
        XCTAssertTrue(saved.enabled)
        draft.minutes = 405
        XCTAssertEqual(draft.skipTarget(now: now, calendar: utc), held)
    }

    func testDraftSkipOnSwitchedOffAlarmSurvivesSave() {
        var draft = AlarmDraft(StrapAlarm(minutes: 405, weekdays: AlarmDays.all, enabled: false), now: now)
        XCTAssertEqual(draft.skipTarget(now: now, calendar: utc), date(2026, 12, 19, 6, 45))
        draft.skipNext = true
        let saved = draft.savedAlarm(now: now, calendar: utc)
        XCTAssertTrue(saved.enabled)
        XCTAssertEqual(saved.skippedOccurrence, date(2026, 12, 19, 6, 45))
    }

    func testDraftPastHeldSkipIsIgnored() {
        let past = date(2026, 12, 17, 6, 45)
        let draft = AlarmDraft(StrapAlarm(minutes: 405, weekdays: AlarmDays.all, skippedOccurrence: past), now: now)
        XCTAssertEqual(draft.skipTarget(now: now, calendar: utc), date(2026, 12, 19, 6, 45))
        XCTAssertFalse(draft.skipNext)
    }

    func testStandingSkipKeepsRingOfNewScheduleAndDropsOthers() {
        let thursday = date(2026, 12, 24, 6, 45)
        var alarm = StrapAlarm(minutes: 405, weekdays: [2, 3, 4, 5, 6], skippedOccurrence: thursday)
        alarm.weekdays.insert(1)
        XCTAssertEqual(AlarmSkip.standing(of: alarm, now: now, calendar: utc), thursday)
        // Moved to another time of day: the held instant is no ring any more.
        alarm.minutes = 450
        XCTAssertNil(AlarmSkip.standing(of: alarm, now: now, calendar: utc))
        // Beyond the lookahead, in the past, or a one-off.
        alarm.minutes = 405
        alarm.skippedOccurrence = date(2027, 2, 1, 6, 45)
        XCTAssertNil(AlarmSkip.standing(of: alarm, now: now, calendar: utc))
        alarm.skippedOccurrence = date(2026, 12, 17, 6, 45)
        XCTAssertNil(AlarmSkip.standing(of: alarm, now: now, calendar: utc))
        XCTAssertNil(AlarmSkip.standing(of: StrapAlarm(minutes: 405, skippedOccurrence: thursday), now: now, calendar: utc))
    }

    func testSkipNextRefusesWhileASkipIsAhead() {
        var alarm = StrapAlarm(minutes: 405, weekdays: AlarmDays.all)
        XCTAssertTrue(AlarmSkip.skipNext(&alarm, now: now, calendar: utc))
        XCTAssertEqual(alarm.skippedOccurrence, date(2026, 12, 19, 6, 45))
        XCTAssertFalse(AlarmSkip.skipNext(&alarm, now: now, calendar: utc))
    }

    func testDraftOneOffIgnoresSkip() {
        var draft = AlarmDraft(nil, now: now)
        draft.skipNext = true
        XCTAssertNil(draft.alarm(now: now, calendar: utc).skippedOccurrence)
    }

    func testWheelConversion() {
        let wheel = AlarmDraft.wheelDate(minutes: 405, now: now, calendar: utc)
        XCTAssertEqual(wheel, date(2026, 12, 18, 6, 45))
        XCTAssertEqual(AlarmDraft.minutes(of: wheel, calendar: utc), 405)
    }
}
