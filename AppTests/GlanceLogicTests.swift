import XCTest
import WhoopProtocol
@testable import NoopLite

/// Pure logic behind the Glance screens: ring progress, step totals, alarm repeat days, night series,
/// live ranges and export ranges.
final class GlanceLogicTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? .current
        return c
    }

    // MARK: Ring

    func testRingFractionClamps() {
        XCTAssertEqual(RingProgress.fraction(6_240, goal: 10_000), 0.624, accuracy: 1e-9)
        XCTAssertEqual(RingProgress.fraction(12_000, goal: 10_000), 1)
        XCTAssertEqual(RingProgress.fraction(-5, goal: 10_000), 0)
        XCTAssertEqual(RingProgress.fraction(nil, goal: 10_000), 0)
        XCTAssertEqual(RingProgress.fraction(50, goal: 0), 0)
    }

    func testRingPerTracker() {
        let steps = RingProgress.ring(for: .steps, steps: 6_240, stepGoal: 10_000, batteryPct: 71, coveragePct: 90)
        XCTAssertEqual(steps.fraction, 0.624, accuracy: 1e-9)
        XCTAssertEqual(steps.caption, "6,240 / 10,000 steps")
        let noSteps = RingProgress.ring(for: .steps, steps: nil, stepGoal: 8_000, batteryPct: nil, coveragePct: nil)
        XCTAssertEqual(noSteps.fraction, 0)
        XCTAssertEqual(noSteps.caption, "-- / 8,000 steps")
        let battery = RingProgress.ring(for: .battery, steps: nil, stepGoal: 1, batteryPct: 71.4, coveragePct: nil)
        XCTAssertEqual(battery.fraction, 0.714, accuracy: 1e-9)
        XCTAssertEqual(battery.caption, "71% battery")
        let cov = RingProgress.ring(for: .coverage, steps: nil, stepGoal: 1, batteryPct: nil, coveragePct: 90)
        XCTAssertEqual(cov.fraction, 0.9, accuracy: 1e-9)
        let none = RingProgress.ring(for: .none, steps: 5, stepGoal: 10, batteryPct: 50, coveragePct: 50)
        XCTAssertEqual(none.fraction, 0)
        XCTAssertNil(none.caption)
    }

    func testRingTrackerAndStepGoalPersistence() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "GlanceLogicTests.ring"))
        d.removePersistentDomain(forName: "GlanceLogicTests.ring")
        XCTAssertEqual(AppModel.loadRingTracker(d), .steps)
        XCTAssertEqual(AppModel.loadStepGoal(d), AppModel.defaultStepGoal)
        d.set(RingTracker.battery.rawValue, forKey: AppModel.ringTrackerKey)
        d.set(8_000, forKey: AppModel.stepGoalKey)
        XCTAssertEqual(AppModel.loadRingTracker(d), .battery)
        XCTAssertEqual(AppModel.loadStepGoal(d), 8_000)
        d.set("bogus", forKey: AppModel.ringTrackerKey)
        XCTAssertEqual(AppModel.loadRingTracker(d), .steps)
        d.removePersistentDomain(forName: "GlanceLogicTests.ring")
    }

    // MARK: Steps

    func testStepTotalsSumsDeltasAcrossWrapAndSkipsResets() {
        XCTAssertEqual(StepTotals.total([]), 0)
        XCTAssertEqual(StepTotals.total([StepSample(ts: 1, counter: 40)]), 0)
        let s = [StepSample(ts: 3, counter: 120), StepSample(ts: 1, counter: 100), StepSample(ts: 2, counter: 110),
                 StepSample(ts: 4, counter: 65_530), // jump: a reset, skipped
                 StepSample(ts: 5, counter: 65_535), StepSample(ts: 6, counter: 4)]          // wrap: +5
        XCTAssertEqual(StepTotals.total(s), 20 + 5 + 5)
    }

    // MARK: Alarm days

    func testAlarmDaysToggleNeverEmpties() {
        XCTAssertEqual(AlarmDays.toggled(1, in: AlarmDays.all), Set(2...7))
        XCTAssertEqual(AlarmDays.toggled(3, in: [3]), [3])
        XCTAssertEqual(AlarmDays.toggled(4, in: [3]), [3, 4])
        XCTAssertEqual(AlarmDays.toggled(9, in: [3]), [3])
    }

    func testAlarmWeekdaysPersistence() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "GlanceLogicTests.alarm"))
        d.removePersistentDomain(forName: "GlanceLogicTests.alarm")
        XCTAssertEqual(AppModel.loadAlarmWeekdays(d), AlarmDays.all)
        d.set(AlarmDays.encode([2, 3, 4, 5, 6]), forKey: AppModel.alarmWeekdaysKey)
        XCTAssertEqual(AppModel.loadAlarmWeekdays(d), [2, 3, 4, 5, 6])
        d.set([Int](), forKey: AppModel.alarmWeekdaysKey)
        XCTAssertEqual(AppModel.loadAlarmWeekdays(d), AlarmDays.all)
        d.set([0, 8], forKey: AppModel.alarmWeekdaysKey)
        XCTAssertEqual(AppModel.loadAlarmWeekdays(d), AlarmDays.all)
        d.set("x", forKey: AppModel.alarmWeekdaysKey)
        XCTAssertEqual(AppModel.loadAlarmWeekdays(d), AlarmDays.all)
        d.removePersistentDomain(forName: "GlanceLogicTests.alarm")
    }

    func testWeekdaysReachNextAlarmDate() throws {
        // 2026-12-18 is a Friday. Weekdays only (Mon–Fri) at 06:45, asked Friday 08:00 → Monday 21st.
        let now = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 8)))
        let next = AppModel.nextSmartAlarmDate(minutes: 6 * 60 + 45, weekdays: [2, 3, 4, 5, 6], from: now, calendar: utc)
        XCTAssertEqual(next, utc.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 6, minute: 45)))
        let any = AppModel.nextSmartAlarmDate(minutes: 6 * 60 + 45, weekdays: AlarmDays.all, from: now, calendar: utc)
        XCTAssertEqual(any, utc.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 6, minute: 45)))
    }

    func testAlarmText() {
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(AlarmText.countdown(from: now, to: now.addingTimeInterval(14 * 3600 + 2 * 60)), "in 14 h 2 min")
        XCTAssertEqual(AlarmText.countdown(from: now, to: now.addingTimeInterval(45 * 60 - 10)), "in 45 min")
        XCTAssertEqual(AlarmText.countdown(from: now, to: now.addingTimeInterval(3 * 3600)), "in 3 h")
        XCTAssertEqual(AlarmText.countdown(from: now, to: now.addingTimeInterval(5)), "in 1 min")
        XCTAssertEqual(AlarmText.countdown(from: now, to: now.addingTimeInterval(23 * 3600 + 59 * 60)), "in 23 h 59 min")
        XCTAssertEqual(AlarmText.countdown(from: now, to: now.addingTimeInterval(24 * 3600)), "in 1 d")
        XCTAssertEqual(AlarmText.countdown(from: now, to: now.addingTimeInterval(3 * 86_400 + 4 * 3600 + 20 * 60)), "in 3 d 4 h")
        XCTAssertEqual(AlarmText.clock(6 * 60 + 45), "06:45")
        XCTAssertEqual(AlarmDays.displayOrder.map(AlarmDays.letter).joined(), "MTWTFSS")
    }

    // MARK: Night

    func testLastSevenFillsGapsOldestFirst() throws {
        let last = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12))) // Wednesday
        func night(_ day: String, _ sleep: Int?) -> NightSummary {
            NightSummary(day: day, windowStart: 0, windowEnd: 1, sleepSeconds: sleep, restingHR: 50,
                         hrvRmssd: 60, hrSamples: 1, rrIntervals: 1)
        }
        let bars = NightSeries.lastSeven([night("2026-12-16", 7 * 3600), night("2026-12-12", 6 * 3600),
                                          night("2026-12-01", 1)], endingOn: last, calendar: utc)
        XCTAssertEqual(bars.count, 7)
        XCTAssertEqual(bars.first?.day, "2026-12-10")
        XCTAssertEqual(bars.last?.day, "2026-12-16")
        XCTAssertEqual(bars.map(\.letter).joined(), "TFSSMTW")
        XCTAssertEqual(bars.compactMap(\.sleepSeconds), [6 * 3600, 7 * 3600])
        XCTAssertNil(bars[1].restingHR)
        XCTAssertEqual(NightSeries.averageSleep(bars), 6 * 3600 + 1800)
        XCTAssertNil(NightSeries.averageSleep([]))
        XCTAssertEqual(NightSeries.duration(7 * 3600 + 12 * 60), "7h 12m")
        XCTAssertEqual(NightSeries.duration(nil), "--")
    }

    func testSummaryCarriesSleepSpan() {
        let s = [SleepStateSample(ts: 10, state: 0), SleepStateSample(ts: 20, state: 2),
                 SleepStateSample(ts: 90, state: 2), SleepStateSample(ts: 95, state: 3)]
        let n = NightMetrics.summarize(day: "d", window: (0, 200), hr: [], rr: [], sleep: s)
        XCTAssertEqual(n.sleepStart, 20)
        XCTAssertEqual(n.sleepEnd, 95, "the last asleep sample lasts until UP (issue #31)")
        let none = NightMetrics.summarize(day: "d", window: (0, 200), hr: [], rr: [], sleep: [])
        XCTAssertNil(none.sleepStart)
        XCTAssertNil(none.sleepEnd)
    }

    // MARK: Live

    func testLiveRangesAndMotionText() {
        var five = LiveRange.fiveMinutes.makeAxis()
        let values: [Double?] = Array(repeating: 60, count: 700)
        XCTAssertEqual(five.plot(values, widthPt: 346)?.windowSeconds, 300)
        var ten = LiveRange.tenMinutes.makeAxis()
        XCTAssertEqual(ten.plot(values, widthPt: 346)?.windowSeconds, 600)
        XCTAssertGreaterThanOrEqual(LiveState.hrRecentWindow, 600)
        XCTAssertEqual(MotionText.label(0.01), "Still")
        XCTAssertEqual(MotionText.label(nil), "--")
    }

    // MARK: Export

    func testExportRanges() {
        XCTAssertEqual(ExportRange.allCases.map(\.days), [7, 30, 90, 3_650])
        XCTAssertEqual(ExportRange.month.title, "Last 30 days")
    }

    // MARK: Now status

    func testGlanceText() {
        let now = Date(timeIntervalSince1970: 100_000)
        XCTAssertEqual(GlanceText.ago(nil, now: now), "Never")
        XCTAssertEqual(GlanceText.ago(100_000 - 30, now: now), "just now")
        XCTAssertEqual(GlanceText.ago(100_000 - 4 * 60 - 5, now: now), "4 min ago")
        XCTAssertEqual(GlanceText.ago(100_000 - 2 * 3_600, now: now), "2 h ago")
        XCTAssertEqual(GlanceText.ago(100_000 - 3 * 86_400, now: now), "3 d ago")
        XCTAssertEqual(GlanceText.ago(100_000 + 50, now: now), "just now")
        XCTAssertEqual(GlanceText.packPercent(48.6), "49%")
        XCTAssertNil(GlanceText.packPercent(nil))
    }

    func testHistoryLicenseWords() {
        func text(_ state: HistoryLicense.State, _ seconds: Int?) -> String {
            GlanceText.historyLicense(.known(HistoryLicense(state: state, secondsLeft: seconds)))
        }
        XCTAssertEqual(GlanceText.historyLicense(.unknown), "--")
        XCTAssertEqual(GlanceText.historyLicense(.checking), "Checking")
        XCTAssertEqual(GlanceText.historyLicense(.noAnswer), "No answer")
        XCTAssertEqual(GlanceText.historyLicense(.notReported), "Not reported")
        XCTAssertEqual(text(.undetermined, 900_000), "Not known yet")
        XCTAssertEqual(text(.locked, 0), "Locked")
        XCTAssertEqual(text(.valid, 12 * 86_400 + 5), "Valid, 12 days left")
        XCTAssertEqual(text(.valid, 86_400), "Valid, 1 day left")
        XCTAssertEqual(text(.valid, 60), "Valid, less than a day left")
        XCTAssertEqual(text(.valid, 0), "Valid")
        XCTAssertEqual(text(.valid, nil), "Valid")
    }

    func testNotificationsOffWarningOnlyWhenASwitchWouldBeSilenced() {
        XCTAssertTrue(GlanceText.showsNotificationsOff(blocked: true, anySwitchOn: true))
        XCTAssertFalse(GlanceText.showsNotificationsOff(blocked: true, anySwitchOn: false))
        XCTAssertFalse(GlanceText.showsNotificationsOff(blocked: false, anySwitchOn: true))
    }
}
