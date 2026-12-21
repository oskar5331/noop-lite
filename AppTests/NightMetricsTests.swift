import XCTest
import WhoopProtocol
@testable import NoopLite

final class NightMetricsTests: XCTestCase {
    func testSleepSecondsCountsAsleepRunsAndCapsGaps() {
        let s = [SleepStateSample(ts: 0, state: 0), SleepStateSample(ts: 60, state: 2),
                 SleepStateSample(ts: 120, state: 2), SleepStateSample(ts: 1_000, state: 2),
                 SleepStateSample(ts: 1_060, state: 0)]
        // 60 + min(880, 120) + 60 = 240
        XCTAssertEqual(NightMetrics.sleepSeconds(s), 240)
        XCTAssertNil(NightMetrics.sleepSeconds([]))
        XCTAssertEqual(NightMetrics.sleepSeconds([SleepStateSample(ts: 5, state: 1)]), 0)
    }

    func testSleepSpan() {
        let s = [SleepStateSample(ts: 10, state: 0), SleepStateSample(ts: 20, state: 2),
                 SleepStateSample(ts: 90, state: 2), SleepStateSample(ts: 95, state: 3)]
        XCTAssertEqual(NightMetrics.sleepSpan(s)?.start, 20)
        XCTAssertEqual(NightMetrics.sleepSpan(s)?.end, 95, "the last asleep sample lasts until UP")
        XCTAssertNil(NightMetrics.sleepSpan([SleepStateSample(ts: 1, state: 0)]))
    }

    // MARK: Night blocks (issue #31)

    /// Seconds after 23:00 for a clock time on the 19-20 Dec night (times after midnight wrap).
    private func t(_ h: Int, _ m: Int, _ sec: Int) -> Int {
        let hour = h < 23 ? h + 24 : h
        return (hour - 23) * 3600 + m * 60 + sec
    }

    /// 1 Hz samples from state transitions [(time, state)], ending one second before `end`.
    private func samples(_ transitions: [(Int, Int)], end: Int) -> [SleepStateSample] {
        var out: [SleepStateSample] = []
        for (i, tr) in transitions.enumerated() {
            let stop = i + 1 < transitions.count ? transitions[i + 1].0 : end
            for ts in tr.0..<stop { out.append(SleepStateSample(ts: ts, state: tr.1)) }
        }
        return out
    }

    /// The strap's transitions from Oskar's 19-20 Dec log (FW-CONSOLE SLEEPFLAG lines), with the morning
    /// UP assumed at 08:30 (the sync gap hid it). Still from 02:13:09, SLEEP from 03:05:39; the earlier
    /// still runs (23:25-01:42) never reach SLEEP and end in a 31-minute wake, so they don't count.
    func testNight_19_20Dec_countsFromTheStillPeriodLeadingIntoSleep() {
        let (wake, still, asleep, up) = (0, 1, 2, 3)
        let s = samples([(t(23, 0, 0), wake), (t(23, 25, 5), still), (t(23, 43, 13), wake),
                         (t(23, 52, 12), still), (t(0, 13, 35), wake), (t(0, 22, 36), still),
                         (t(0, 52, 5), wake), (t(1, 5, 42), still), (t(1, 42, 9), wake),
                         (t(2, 13, 9), still), (t(2, 21, 39), wake), (t(2, 27, 14), still),
                         (t(3, 5, 39), asleep), (t(8, 30, 0), up)], end: t(9, 0, 0))
        XCTAssertEqual(NightMetrics.sleepSeconds(s), t(8, 30, 0) - t(2, 13, 9), "6 h 16 min 51 s")
        XCTAssertEqual(NightMetrics.sleepSpan(s)?.start, t(2, 13, 9))
        XCTAssertEqual(NightMetrics.sleepSpan(s)?.end, t(8, 30, 0))
    }

    /// A 15-minute wake splits the night and is left out; a 14:59 one is bridged and counted.
    func testWakeGapAtTheBridgeLimit() {
        let bridge = NightMetrics.shortWakeBridgeSeconds
        let short = samples([(0, 2), (3600, 0), (3600 + bridge - 1, 2)], end: 7200 + bridge)
        XCTAssertEqual(NightMetrics.sleepSeconds(short), 7200 + bridge)
        let long = samples([(0, 2), (3600, 0), (3600 + bridge, 2)], end: 7200 + bridge)
        XCTAssertEqual(NightMetrics.sleepSeconds(long), 3600 + 3600)
    }

    /// Still-only time outside the first and last SLEEP blocks is lying awake; between them it counts.
    func testStillOnlyBlocksCountOnlyInsideTheNight() {
        let gap = NightMetrics.shortWakeBridgeSeconds
        let s = samples([(0, 1), (1000, 0), (1000 + gap, 2), (2000 + gap, 0), (2000 + 2 * gap, 1),
                         (3000 + 2 * gap, 0), (3000 + 3 * gap, 2), (4000 + 3 * gap, 0),
                         (4000 + 4 * gap, 1)], end: 5000 + 4 * gap)
        XCTAssertEqual(NightMetrics.sleepSeconds(s), 3000, "sleep 1000 + still between 1000 + sleep 1000")
        XCTAssertEqual(NightMetrics.sleepSpan(s)?.start, 1000 + gap)
        XCTAssertEqual(NightMetrics.sleepSpan(s)?.end, 4000 + 3 * gap)
    }

    /// The night ends at the final asleep sample: still after it (back in bed after a short UP, awake) is
    /// not sleep.
    func testStillAfterTheLastSleepIsNotCounted() {
        let s = samples([(0, 2), (3600, 3), (3900, 1), (5400, 0)], end: 5400 + NightMetrics.shortWakeBridgeSeconds)
        XCTAssertEqual(NightMetrics.sleepSeconds(s), 3600)
        XCTAssertEqual(NightMetrics.sleepSpan(s)?.end, 3600)
    }

    /// Hours with no samples (strap off) add nothing, even inside a block.
    func testDataHoleAddsNoTime() {
        let s = [SleepStateSample(ts: 0, state: 2), SleepStateSample(ts: 60, state: 2),
                 SleepStateSample(ts: 7_260, state: 2), SleepStateSample(ts: 7_320, state: 0)]
        XCTAssertEqual(NightMetrics.sleepSeconds(s), 60 + NightMetrics.maxSleepSampleGapSeconds + 60)
    }

    /// Still without SLEEP is not a night (the strap never decided the wearer slept).
    func testStillWithoutSleepCountsZero() {
        XCTAssertEqual(NightMetrics.sleepSeconds(samples([(0, 1), (3600, 0)], end: 4000)), 0)
        XCTAssertNil(NightMetrics.sleepSpan(samples([(0, 1)], end: 3600)))
    }

    func testRestingHRIsTheLowestFullBucketMean() {
        var hr: [HRSample] = []
        for t in 0..<300 { hr.append(HRSample(ts: t, bpm: 60)) }          // bucket 0: 60
        for t in 300..<600 { hr.append(HRSample(ts: t, bpm: 52)) }        // bucket 1: 52
        for t in 600..<605 { hr.append(HRSample(ts: t, bpm: 40)) }        // bucket 2: too few samples
        hr.append(HRSample(ts: 700, bpm: 10))                              // out of range, ignored
        XCTAssertEqual(NightMetrics.restingHR(hr), 52)
        XCTAssertNil(NightMetrics.restingHR([]))
    }

    func testRmssdOfAKnownSeries() {
        // Successive diffs: +20, -20, +20 → RMSSD 20.
        let rr = [800, 820, 800, 820].enumerated().map { RRInterval(ts: $0.offset, rrMs: $0.element) }
        XCTAssertEqual(NightMetrics.rmssd(rr) ?? -1, 20, accuracy: 0.0001)
    }

    func testRmssdDropsArtifactsAndGaps() {
        let rr = [RRInterval(ts: 0, rrMs: 800), RRInterval(ts: 1, rrMs: 810),
                  RRInterval(ts: 2, rrMs: 1500),             // >20% jump: artifact pair skipped
                  RRInterval(ts: 3, rrMs: 1490),
                  RRInterval(ts: 100, rrMs: 800),            // 97 s gap: not successive
                  RRInterval(ts: 101, rrMs: 790),
                  RRInterval(ts: 102, rrMs: 5000)]           // out of range, dropped
        // Accepted pairs: (800,810)=10, (1500,1490)=-10, (800,790)=-10 → RMSSD 10.
        XCTAssertEqual(NightMetrics.rmssd(rr) ?? -1, 10, accuracy: 0.0001)
        XCTAssertNil(NightMetrics.rmssd([RRInterval(ts: 0, rrMs: 800), RRInterval(ts: 1, rrMs: 810)]))
    }

    func testWindowIsSixPmToNoon() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let day = Date(timeIntervalSince1970: 1_781_049_600 + 3_600)   // 2026-06-10 01:00 UTC
        let w = NightMetrics.window(forNightEnding: day, calendar: cal)
        XCTAssertEqual(w.start, 1_781_049_600 - 6 * 3_600)
        XCTAssertEqual(w.end, 1_781_049_600 + 12 * 3_600)
    }

    func testSummarizeUsesTheSleepSpanWhenPresent() {
        let sleep = (0..<10).map { SleepStateSample(ts: 1_000 + $0 * 60, state: 2) }
        let hr = (0..<600).map { HRSample(ts: 1_000 + $0, bpm: 50) } + (0..<600).map { HRSample(ts: 5_000 + $0, bpm: 45) }
        let n = NightMetrics.summarize(day: "2026-06-10", window: (0, 10_000), hr: hr, rr: [], sleep: sleep)
        XCTAssertEqual(n.sleepSeconds, 9 * 60 + 1)
        XCTAssertEqual(n.restingHR, 50, "HR outside the sleep span must not count")
        XCTAssertNil(n.hrvRmssd)
        XCTAssertEqual(n.hrSamples, 1_200)
    }

    func testNightsCSV() {
        let n = NightSummary(day: "2026-06-10", windowStart: 0, windowEnd: 1, sleepSeconds: 7 * 3600,
                             restingHR: 48, hrvRmssd: 61.26, hrSamples: 10, rrIntervals: 20)
        XCTAssertEqual(ExportFormatter.nightsCSV([n]),
                       "day,sleep_minutes,resting_hr_bpm,hrv_rmssd_ms,hr_samples,rr_intervals\n2026-06-10,420,48,61.3,10,20\n")
    }

    func testNextAlarmDateIsStrictlyFuture() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 1_781_049_600 + 8 * 3_600)   // 08:00
        let at7 = AppModel.nextSmartAlarmDate(minutes: 7 * 60, weekdays: [], from: now, calendar: cal)
        XCTAssertEqual(at7, Date(timeIntervalSince1970: 1_781_049_600 + 86_400 + 7 * 3_600), "07:00 has passed: tomorrow")
        let at9 = AppModel.nextSmartAlarmDate(minutes: 9 * 60, weekdays: [], from: now, calendar: cal)
        XCTAssertEqual(at9, Date(timeIntervalSince1970: 1_781_049_600 + 9 * 3_600))
    }
}
