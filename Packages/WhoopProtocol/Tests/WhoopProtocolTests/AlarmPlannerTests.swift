import XCTest
@testable import WhoopProtocol

final class AlarmPlannerTests: XCTestCase {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Tallinn") ?? .gmt
        return cal
    }()

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))
            ?? Date(timeIntervalSince1970: 0)
    }

    // 2027-03-01 is a Monday.
    private var monday8: Date { date(2027, 3, 1, 8, 0) }
    private let allWeek: Set<Int> = [1, 2, 3, 4, 5, 6, 7]

    private func uuid(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n)) ?? UUID()
    }

    private func alarm(_ n: Int, minutes: Int, weekdays: Set<Int> = [], enabled: Bool = true,
                       skip: Date? = nil, crescendo: Bool = false) -> StrapAlarm {
        StrapAlarm(id: uuid(n), minutes: minutes, weekdays: weekdays, enabled: enabled,
                   skippedOccurrence: skip, crescendo: crescendo)
    }

    private func loaded(_ plan: AlarmSlotPlan, at now: Date) -> LoadedAlarms {
        LoadedAlarms(slots: plan.slots, writtenAt: now)
    }

    func testWeekdayRepeatsPickNextMatchingDay() {
        let a = alarm(1, minutes: 7 * 60, weekdays: [2, 4]) // Mon, Wed 07:00
        XCTAssertEqual(AlarmPlanner.nextOccurrence(of: a, after: monday8, calendar: calendar),
                       date(2027, 3, 3, 7, 0))
        let occ = AlarmPlanner.occurrences(of: [a], after: monday8, limit: 3, calendar: calendar)
        XCTAssertEqual(occ.map(\.fireAt), [date(2027, 3, 3, 7), date(2027, 3, 8, 7)])  // Mar 10 is beyond the 8-day lookahead
    }

    func testStrictlyAfterNow() {
        let a = alarm(1, minutes: 8 * 60, weekdays: allWeek)
        XCTAssertEqual(AlarmPlanner.nextOccurrence(of: a, after: monday8, calendar: calendar),
                       date(2027, 3, 2, 8, 0))
    }

    func testOneOffFiresOnceThenDisappears() {
        let a = alarm(1, minutes: 9 * 60)
        let occ = AlarmPlanner.occurrences(of: [a], after: monday8, limit: 6, calendar: calendar)
        XCTAssertEqual(occ.map(\.fireAt), [date(2027, 3, 1, 9)])
        let after = AlarmPlanner.occurrences(of: [a], after: date(2027, 3, 1, 9, 0, 1), limit: 6, calendar: calendar)
        XCTAssertEqual(after.map(\.fireAt), [date(2027, 3, 2, 9)], "one-off alarm is switched off by the app")
    }

    func testSkipRemovesExactlyThatInstant() {
        let a = alarm(1, minutes: 7 * 60, weekdays: allWeek, skip: date(2027, 3, 2, 7))
        let occ = AlarmPlanner.occurrences(of: [a], after: monday8, limit: 2, calendar: calendar)
        XCTAssertEqual(occ.map(\.fireAt), [date(2027, 3, 3, 7), date(2027, 3, 4, 7)])
        XCTAssertEqual(AlarmPlanner.nextOccurrence(of: a, after: monday8, calendar: calendar), date(2027, 3, 3, 7))
    }

    func testSameMinuteMergesIntoOneSlotCrescendoOnlyIfAll() {
        let a = alarm(1, minutes: 420, crescendo: true)
        let b = alarm(2, minutes: 420, crescendo: false)
        let c = alarm(3, minutes: 420, crescendo: true)
        let occ = AlarmPlanner.occurrences(of: [c, b, a], after: monday8, limit: 6, calendar: calendar)
        XCTAssertEqual(occ.count, 1)
        XCTAssertEqual(occ[0].alarmIds, [uuid(1), uuid(2), uuid(3)])
        XCTAssertFalse(occ[0].crescendo)
        XCTAssertEqual(AlarmPlanner.slotPattern(occ[0]), .standard)
        let both = AlarmPlanner.occurrences(of: [a, c], after: monday8, limit: 6, calendar: calendar)
        XCTAssertTrue(both[0].crescendo)
        XCTAssertEqual(AlarmPlanner.slotPattern(both[0]), .standardCrescendo)
    }

    func testPlanCapsAtSixSlotsInTimeOrder() {
        let a = alarm(1, minutes: 420, weekdays: allWeek)
        let b = alarm(2, minutes: 360, weekdays: allWeek)
        let plan = AlarmPlanner.plan(alarms: [a, b], now: monday8, calendar: calendar)
        XCTAssertEqual(plan.slots.map(\.slotId), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(plan.slots.map(\.occurrence.fireAt), plan.slots.map(\.occurrence.fireAt).sorted())
        XCTAssertEqual(plan.slots.first?.occurrence.fireAt, date(2027, 3, 2, 6))
    }

    func testDisabledIgnored() {
        let a = alarm(1, minutes: 420, weekdays: allWeek, enabled: false)
        XCTAssertNil(AlarmPlanner.nextOccurrence(of: a, after: monday8, calendar: calendar))
        XCTAssertTrue(AlarmPlanner.plan(alarms: [a], now: monday8, calendar: calendar).slots.isEmpty)
    }

    func testNeedsRewrite() {
        let a = alarm(1, minutes: 420, weekdays: allWeek)
        let plan = AlarmPlanner.plan(alarms: [a], now: monday8, calendar: calendar)
        XCTAssertTrue(AlarmPlanner.needsRewrite(plan: plan, loaded: nil))
        XCTAssertFalse(AlarmPlanner.needsRewrite(plan: plan, loaded: loaded(plan, at: monday8)))
        let changed = AlarmPlanner.plan(alarms: [alarm(1, minutes: 421, weekdays: allWeek)], now: monday8,
                                        calendar: calendar)
        XCTAssertTrue(AlarmPlanner.needsRewrite(plan: changed, loaded: loaded(plan, at: monday8)))
        let cres = AlarmPlanner.plan(alarms: [alarm(1, minutes: 420, weekdays: allWeek, crescendo: true)],
                                     now: monday8, calendar: calendar)
        XCTAssertTrue(AlarmPlanner.needsRewrite(plan: cres, loaded: loaded(plan, at: monday8)))
    }

    func testRewriteGuardBoundaries() {
        let fire = date(2027, 3, 1, 12, 0)
        let slot = PlannedSlot(slotId: 1, occurrence: AlarmOccurrence(fireAt: fire, alarmIds: [], crescendo: false))
        let held = LoadedAlarms(slots: [slot], writtenAt: fire)
        XCTAssertFalse(AlarmPlanner.isRewriteBlocked(loaded: nil, now: fire))
        XCTAssertTrue(AlarmPlanner.isRewriteBlocked(loaded: held, now: fire.addingTimeInterval(-29)))
        XCTAssertFalse(AlarmPlanner.isRewriteBlocked(loaded: held, now: fire.addingTimeInterval(-31)))
        XCTAssertTrue(AlarmPlanner.isRewriteBlocked(loaded: held, now: fire.addingTimeInterval(34)))
        XCTAssertFalse(AlarmPlanner.isRewriteBlocked(loaded: held, now: fire.addingTimeInterval(36)))
        // Field test 2026-12-17: alarms 3 min apart; one minute after a ring the next edit must get through.
        XCTAssertFalse(AlarmPlanner.isRewriteBlocked(loaded: held, now: fire.addingTimeInterval(60)))
    }

    func testAlarmsNotSet() {
        let a = alarm(1, minutes: 420, weekdays: allWeek)
        let plan = AlarmPlanner.plan(alarms: [a], now: monday8, calendar: calendar)
        XCTAssertFalse(AlarmPlanner.alarmsNotSet(alarms: [a], loaded: loaded(plan, at: monday8), now: monday8,
                                                 calendar: calendar))
        XCTAssertTrue(AlarmPlanner.alarmsNotSet(alarms: [a], loaded: nil, now: monday8, calendar: calendar))
        let other = AlarmPlanner.plan(alarms: [alarm(2, minutes: 500, weekdays: allWeek)], now: monday8,
                                      calendar: calendar)
        XCTAssertTrue(AlarmPlanner.alarmsNotSet(alarms: [a], loaded: loaded(other, at: monday8), now: monday8,
                                                calendar: calendar))
        XCTAssertFalse(AlarmPlanner.alarmsNotSet(alarms: [], loaded: nil, now: monday8, calendar: calendar))
    }

    func testAlarmsNotSetWhenTheStrapStillHoldsAnUnwantedRing() {
        let first = alarm(1, minutes: 420, weekdays: allWeek)
        let second = alarm(2, minutes: 600, weekdays: allWeek)
        let both = AlarmPlanner.plan(alarms: [first, second], now: monday8, calendar: calendar)
        let held = loaded(both, at: monday8)
        // Second switched off while away: the next ring (first) is held, but the strap would still buzz at 10:00.
        var off = second
        off.enabled = false
        XCTAssertTrue(AlarmPlanner.alarmsNotSet(alarms: [first, off], loaded: held, now: monday8, calendar: calendar))
        // Deleted, every alarm gone: the held rings still buzz.
        XCTAssertTrue(AlarmPlanner.alarmsNotSet(alarms: [], loaded: held, now: monday8, calendar: calendar))
        // A ring that already passed is not stale.
        XCTAssertFalse(AlarmPlanner.alarmsNotSet(alarms: [first, second], loaded: held,
                                                 now: monday8.addingTimeInterval(3_600), calendar: calendar))
    }

    func testARingPushedPastThePlanIsNotStale() {
        let daily = alarm(1, minutes: 420, weekdays: allWeek)
        let held = loaded(AlarmPlanner.plan(alarms: [daily], now: monday8, calendar: calendar), at: monday8)
        XCTAssertEqual(held.slots.count, 6)
        // Added offline for Tuesday 08:00: the next ring (Tue 07:00) is held, and Sunday's held ring is only
        // pushed past the six planned slots, still wanted, so no card.
        let extra = alarm(2, minutes: 480, weekdays: [3])
        XCTAssertFalse(AlarmPlanner.alarmsNotSet(alarms: [daily, extra], loaded: held, now: monday8,
                                                 calendar: calendar))
        // Deleted offline: a held Sunday 21:00 ring no alarm wants any more still buzzes, so the card shows.
        let weekly = alarm(3, minutes: 21 * 60, weekdays: [1])
        let sunday = PlannedSlot(slotId: 6, occurrence: AlarmOccurrence(fireAt: date(2027, 3, 7, 21, 0),
                                                                        alarmIds: [weekly.id], crescendo: false))
        let heldWeekly = LoadedAlarms(slots: Array(held.slots.prefix(5)) + [sunday], writtenAt: monday8)
        XCTAssertFalse(AlarmPlanner.alarmsNotSet(alarms: [daily, weekly], loaded: heldWeekly, now: monday8,
                                                 calendar: calendar))
        XCTAssertTrue(AlarmPlanner.alarmsNotSet(alarms: [daily], loaded: heldWeekly, now: monday8, calendar: calendar))
    }

    func testReminderThreeHoursBeforeLastLoaded() {
        let a = alarm(1, minutes: 420, weekdays: allWeek)
        let plan = AlarmPlanner.plan(alarms: [a], now: monday8, calendar: calendar) // 6 days held
        let held = loaded(plan, at: monday8)
        guard let last = held.lastFireAt else { return XCTFail("no slots") }
        XCTAssertEqual(last, date(2027, 3, 7, 7))
        XCTAssertEqual(AlarmPlanner.reminderDate(alarms: [a], loaded: held, now: monday8, calendar: calendar),
                       last.addingTimeInterval(-10_800))
        let late = last.addingTimeInterval(-3_600)
        XCTAssertEqual(AlarmPlanner.reminderDate(alarms: [a], loaded: held, now: late, calendar: calendar), late)
    }

    func testReminderNilWhenAllHeldOrNothingLoaded() {
        let a = alarm(1, minutes: 420, weekdays: [2]) // one Monday occurrence in the lookahead
        let plan = AlarmPlanner.plan(alarms: [a], now: monday8, calendar: calendar)
        let held = loaded(plan, at: monday8)
        XCTAssertEqual(AlarmPlanner.reminderDate(alarms: [a], loaded: held, now: monday8, calendar: calendar),
                       date(2027, 3, 8, 7).addingTimeInterval(-10_800), "next Monday is not held")
        let off = alarm(1, minutes: 420, weekdays: [2], enabled: false)
        XCTAssertNil(AlarmPlanner.reminderDate(alarms: [off], loaded: held, now: monday8, calendar: calendar))
        let once = alarm(2, minutes: 9 * 60)
        let oncePlan = AlarmPlanner.plan(alarms: [once], now: monday8, calendar: calendar)
        XCTAssertNil(AlarmPlanner.reminderDate(alarms: [once], loaded: loaded(oncePlan, at: monday8),
                                               now: monday8, calendar: calendar))
        XCTAssertNil(AlarmPlanner.reminderDate(alarms: [a], loaded: nil, now: monday8, calendar: calendar))
        XCTAssertNil(AlarmPlanner.reminderDate(alarms: [a], loaded: LoadedAlarms(slots: [], writtenAt: monday8),
                                               now: monday8, calendar: calendar))
    }

    func testExpiredOneOffs() {
        let once = alarm(1, minutes: 9 * 60)
        let daily = alarm(2, minutes: 9 * 60, weekdays: allWeek)
        let plan = AlarmPlanner.plan(alarms: [once, daily], now: monday8, calendar: calendar)
        let held = loaded(plan, at: monday8)
        let before = date(2027, 3, 1, 8, 59)
        XCTAssertEqual(AlarmPlanner.expiredOneOffs(alarms: [once, daily], now: before, loaded: held), [])
        let at = date(2027, 3, 1, 9, 0)
        XCTAssertEqual(AlarmPlanner.expiredOneOffs(alarms: [once, daily], now: at, loaded: held),
                       [uuid(1)])
        XCTAssertEqual(AlarmPlanner.expiredOneOffs(alarms: [once], now: at, loaded: nil), [])
    }

    func testClearedSkips() {
        let a = alarm(1, minutes: 420, weekdays: allWeek, skip: date(2027, 3, 1, 7))
        let b = alarm(2, minutes: 420, weekdays: allWeek, skip: date(2027, 3, 2, 7))
        let c = alarm(3, minutes: 420, weekdays: allWeek)
        XCTAssertEqual(AlarmPlanner.clearedSkips(alarms: [a, b, c], now: monday8), [uuid(1)])
    }

    func testDstSpringForwardGapGivesValidDate() {
        let a = alarm(1, minutes: 3 * 60 + 30, weekdays: allWeek)
        let now = date(2027, 3, 27, 22, 0)
        guard let fire = AlarmPlanner.nextOccurrence(of: a, after: now, calendar: calendar) else {
            return XCTFail("no occurrence")
        }
        XCTAssertGreaterThan(fire, now)
        XCTAssertEqual(calendar.component(.day, from: fire), 28)
        XCTAssertEqual(calendar.component(.second, from: fire), 0)
        let plan = AlarmPlanner.plan(alarms: [a], now: now, calendar: calendar)
        XCTAssertEqual(plan.slots.count, 6)
        XCTAssertEqual(plan.slots.map(\.occurrence.fireAt), plan.slots.map(\.occurrence.fireAt).sorted())
    }

    func testOutOfRangeMinutesGiveNoOccurrences() {
        for minutes in [-1, 1440, 5_000] {
            let a = alarm(1, minutes: minutes, weekdays: allWeek)
            XCTAssertNil(AlarmPlanner.nextOccurrence(of: a, after: monday8, calendar: calendar))
        }
        XCTAssertNotNil(AlarmPlanner.nextOccurrence(of: alarm(1, minutes: 1439, weekdays: allWeek),
                                                    after: monday8, calendar: calendar))
    }

    func testDstFallBackDayHasOneOccurrence() {
        let a = alarm(1, minutes: 3 * 60 + 30, weekdays: allWeek)
        let occ = AlarmPlanner.occurrences(of: [a], after: date(2027, 10, 30, 22), limit: 6, calendar: calendar)
        XCTAssertEqual(occ.filter { calendar.component(.day, from: $0.fireAt) == 31 }.count, 1)
    }

    func testSubSecondInstantsStillMatchByMinute() throws {
        let a = alarm(1, minutes: 9 * 60, weekdays: allWeek)
        let fire = date(2027, 3, 2, 9)
        let slot = PlannedSlot(slotId: 1, occurrence: AlarmOccurrence(fireAt: fire.addingTimeInterval(0.4),
                                                                      alarmIds: [a.id], crescendo: false))
        let held = LoadedAlarms(slots: [slot], writtenAt: monday8)
        XCTAssertTrue(held.contains(fireAt: fire))
        let trip = try JSONDecoder().decode(LoadedAlarms.self, from: JSONEncoder().encode(held))
        XCTAssertTrue(trip.contains(fireAt: fire))
        let occ = AlarmPlanner.occurrences(of: [a], after: date(2027, 3, 1, 10), limit: 1, calendar: calendar)
        let plan = AlarmSlotPlan(slots: [PlannedSlot(slotId: 1, occurrence: occ[0])])
        XCTAssertFalse(AlarmPlanner.needsRewrite(plan: plan, loaded: trip))
    }

    func testReminderWhenEveryLoadedSlotIsPast() {
        let a = alarm(1, minutes: 420, weekdays: allWeek)
        let held = loaded(AlarmPlanner.plan(alarms: [a], now: monday8, calendar: calendar), at: monday8)
        let later = date(2027, 3, 20, 12)
        XCTAssertEqual(AlarmPlanner.reminderDate(alarms: [a], loaded: held, now: later, calendar: calendar), later)
    }

    func testEmptyAlarmList() {
        XCTAssertTrue(AlarmPlanner.plan(alarms: [], now: monday8, calendar: calendar).slots.isEmpty)
        let a = alarm(1, minutes: 420, weekdays: allWeek)
        let held = loaded(AlarmPlanner.plan(alarms: [a], now: monday8, calendar: calendar), at: monday8)
        XCTAssertNil(AlarmPlanner.reminderDate(alarms: [], loaded: held, now: monday8, calendar: calendar))
    }

    func testNeedsRewriteWhenPlanHasFewerSlotsThanLoaded() {
        let a = alarm(1, minutes: 420, weekdays: allWeek)
        let full = AlarmPlanner.plan(alarms: [a], now: monday8, calendar: calendar)
        let fewer = AlarmSlotPlan(slots: Array(full.slots.prefix(full.slots.count - 1)))
        XCTAssertTrue(AlarmPlanner.needsRewrite(plan: fewer, loaded: loaded(full, at: monday8)))
    }

    func testAlarmsOneMinuteApartStaySeparateSlots() {
        let a = alarm(1, minutes: 420)
        let b = alarm(2, minutes: 421)
        let occ = AlarmPlanner.occurrences(of: [a, b], after: monday8, limit: 6, calendar: calendar)
        XCTAssertEqual(occ.count, 2)
        XCTAssertEqual(occ[1].fireAt.timeIntervalSince(occ[0].fireAt), 60)
        XCTAssertEqual(occ.map(\.alarmIds), [[uuid(1)], [uuid(2)]])
    }

    func testOneOffAtLoadedRepeatingMinuteRewritesAndExpires() {
        let daily = alarm(2, minutes: 9 * 60, weekdays: allWeek)
        let held = loaded(AlarmPlanner.plan(alarms: [daily], now: monday8, calendar: calendar), at: monday8)
        let once = alarm(1, minutes: 9 * 60)
        let both = AlarmPlanner.plan(alarms: [daily, once], now: monday8, calendar: calendar)
        XCTAssertTrue(AlarmPlanner.needsRewrite(plan: both, loaded: held))
        let written = loaded(both, at: monday8)
        XCTAssertFalse(AlarmPlanner.needsRewrite(plan: both, loaded: written))
        XCTAssertEqual(AlarmPlanner.expiredOneOffs(alarms: [daily, once], now: date(2027, 3, 1, 9, 0, 30),
                                                   loaded: written), [uuid(1)])
    }

    func testConsoleParsing() {
        XCTAssertEqual(StrapAlarmConsole.triggeredSlot(in: "Alarm ID 3 triggered"), 3)
        XCTAssertEqual(StrapAlarmConsole.triggeredSlot(in: "[1234] ALARM ID 6 TRIGGERED at x"), 6)
        XCTAssertNil(StrapAlarmConsole.triggeredSlot(in: "Alarm ID 0 triggered"))
        XCTAssertNil(StrapAlarmConsole.triggeredSlot(in: "Alarm ID 7 triggered"))
        XCTAssertNil(StrapAlarmConsole.triggeredSlot(in: "Alarm ID 300 triggered"))
        XCTAssertNil(StrapAlarmConsole.triggeredSlot(in: "battery 80%"))
        XCTAssertNil(StrapAlarmConsole.triggeredSlot(in: "Alarm ID none"))
        XCTAssertNil(StrapAlarmConsole.triggeredSlot(in: "Alarm ID 3 set"))
        XCTAssertNil(StrapAlarmConsole.triggeredSlot(in: "Alarm ID 3 cleared"))
        XCTAssertNil(StrapAlarmConsole.triggeredSlot(in: "alarm identifier 3 triggered"))
    }
}
