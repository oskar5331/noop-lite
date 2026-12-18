import Foundation
import WhoopProtocol

/// One night's summary for the History tab. New in noop-lite (upstream's scoring engine is not copied):
/// three plain numbers computed directly from stored samples by the pure functions below.
public struct NightSummary: Identifiable, Equatable, Codable {
    /// The local calendar day the night ends on ("2026-12-16"), also the id.
    public let day: String
    /// Window the numbers were computed over (unix seconds, [start, end)).
    public let windowStart: Int
    public let windowEnd: Int
    /// Seconds the strap reported the wearer asleep; nil when the strap sent no sleep-state samples.
    public let sleepSeconds: Int?
    /// Lowest 5-minute mean heart rate in the sleep span (or the whole window without sleep state).
    public let restingHR: Int?
    /// RMSSD of successive R-R intervals in the sleep span, ms.
    public let hrvRmssd: Double?
    public let hrSamples: Int
    public let rrIntervals: Int
    /// First and last asleep second (unix, from `NightMetrics.sleepSpan`); nil without sleep state.
    /// Read by the Night screen for the sleep / wake times.
    public var sleepStart: Int? = nil
    public var sleepEnd: Int? = nil

    public var id: String { day }
}

/// Pure night-metric math. No store, no clock, no CoreBluetooth: unit-tested in AppTests/NightMetricsTests.
public enum NightMetrics {
    /// Band sleep-state code for "asleep" (`SleepStateSample.state`: 0 wake / 1 still / 2 asleep / 3 up).
    public static let asleepState = 2
    /// A gap longer than this between two sleep-state samples is not counted (strap off, sync hole).
    public static let maxSleepSampleGapSeconds = 120
    /// Plausible heart-rate range for resting HR; readings outside it are sensor glitches.
    public static let plausibleBpmRange = 30...220
    /// Physiological R-R bounds (ms) and the successive-difference artifact filter.
    public static let rrRange = 300...2000
    public static let maxSuccessiveChange = 0.20
    /// Two beats more than this many seconds apart are not "successive" for RMSSD.
    public static let maxRrPairGapSeconds = 5
    public static let restingBucketSeconds = 300
    /// A 5-minute bucket needs this many HR samples to count toward resting HR.
    public static let minSamplesPerBucket = 10

    /// The local-time window a night is read from: 18:00 the previous day to 12:00 on `day`.
    public static func window(forNightEnding day: Date, calendar: Calendar = .current) -> (start: Int, end: Int) {
        let startOfDay = calendar.startOfDay(for: day)
        guard let start = calendar.date(byAdding: .hour, value: -6, to: startOfDay),
              let end = calendar.date(byAdding: .hour, value: 12, to: startOfDay) else {
            // Unreachable for real calendars; an empty window reads no samples.
            let t = Int(startOfDay.timeIntervalSince1970)
            return (t, t)
        }
        return (Int(start.timeIntervalSince1970), Int(end.timeIntervalSince1970))
    }

    /// Seconds asleep: each asleep sample counts the time until the next sample, capped at
    /// `maxSleepSampleGapSeconds`; the last sample counts 1 s. nil when there are no samples at all.
    public static func sleepSeconds(_ samples: [SleepStateSample]) -> Int? {
        guard !samples.isEmpty else { return nil }
        let s = samples.sorted { $0.ts < $1.ts }
        var total = 0
        for i in s.indices where s[i].state == asleepState {
            let next = i + 1 < s.count ? s[i + 1].ts : s[i].ts + 1
            total += min(max(next - s[i].ts, 0), maxSleepSampleGapSeconds)
        }
        return total
    }

    /// First and last asleep timestamps, or nil when the strap never reported sleep.
    public static func sleepSpan(_ samples: [SleepStateSample]) -> (start: Int, end: Int)? {
        let asleep = samples.filter { $0.state == asleepState }.map(\.ts)
        guard let lo = asleep.min(), let hi = asleep.max() else { return nil }
        return (lo, hi + 1)
    }

    /// Lowest mean of any `restingBucketSeconds` bucket holding at least `minSamplesPerBucket` samples.
    public static func restingHR(_ samples: [HRSample]) -> Int? {
        var buckets: [Int: (sum: Int, n: Int)] = [:]
        for s in samples where plausibleBpmRange.contains(s.bpm) {
            let k = s.ts / restingBucketSeconds
            let b = buckets[k] ?? (0, 0)
            buckets[k] = (b.sum + s.bpm, b.n + 1)
        }
        let means = buckets.values.filter { $0.n >= minSamplesPerBucket }
            .map { Double($0.sum) / Double($0.n) }
        return means.min().map { Int($0.rounded()) }
    }

    /// RMSSD over successive R-R pairs that are in range, close in time, and within
    /// `maxSuccessiveChange` of each other. Needs at least 2 accepted pairs.
    public static func rmssd(_ intervals: [RRInterval]) -> Double? {
        let rr = intervals.filter { rrRange.contains($0.rrMs) }.sorted { ($0.ts, $0.ord ?? 0) < ($1.ts, $1.ord ?? 0) }
        guard rr.count >= 3 else { return nil }
        var sumSq = 0.0
        var n = 0
        for i in 1..<rr.count {
            let a = rr[i - 1], b = rr[i]
            guard b.ts - a.ts <= maxRrPairGapSeconds else { continue }
            let d = Double(b.rrMs - a.rrMs)
            guard abs(d) <= Double(a.rrMs) * maxSuccessiveChange else { continue }
            sumSq += d * d
            n += 1
        }
        guard n >= 2 else { return nil }
        return (sumSq / Double(n)).squareRoot()
    }

    /// Summarise one night from its window's samples. Resting HR and RMSSD use the sleep span when the
    /// strap reported sleep, otherwise the whole window.
    public static func summarize(day: String, window: (start: Int, end: Int),
                                 hr: [HRSample], rr: [RRInterval],
                                 sleep: [SleepStateSample]) -> NightSummary {
        let asleep = sleepSpan(sleep)
        let span = asleep ?? window
        let hrIn = hr.filter { $0.ts >= span.start && $0.ts < span.end }
        let rrIn = rr.filter { $0.ts >= span.start && $0.ts < span.end }
        return NightSummary(day: day, windowStart: window.start, windowEnd: window.end,
                            sleepSeconds: sleepSeconds(sleep), restingHR: restingHR(hrIn),
                            hrvRmssd: rmssd(rrIn), hrSamples: hr.count, rrIntervals: rr.count,
                            sleepStart: asleep?.start, sleepEnd: asleep?.end)
    }
}
