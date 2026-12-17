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
        XCTAssertEqual(NightMetrics.sleepSpan(s)?.end, 91)
        XCTAssertNil(NightMetrics.sleepSpan([SleepStateSample(ts: 1, state: 0)]))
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
