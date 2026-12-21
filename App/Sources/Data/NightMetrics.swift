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
    /// Seconds asleep (`NightMetrics.sleepSeconds`: night blocks from the first still period that leads
    /// into SLEEP); nil when the strap sent no sleep-state samples.
    public let sleepSeconds: Int?
    /// Lowest 5-minute mean heart rate in the sleep span (or the whole window without sleep state).
    public let restingHR: Int?
    /// RMSSD of successive R-R intervals in the sleep span, ms.
    public let hrvRmssd: Double?
    public let hrSamples: Int
    public let rrIntervals: Int
    /// Start and end of the night blocks (unix, from `NightMetrics.sleepSpan`); nil without sleep state.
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

    /// Strap still state: motion-only, it comes first and the strap's SLEEP flag follows late (field log
    /// 19-20 Dec 2026: still from 02:13, SLEEP only from 03:05), so the night is counted from it.
    public static let stillState = 1
    /// Wake or up runs shorter than this inside the night count as sleep (turning over, a short wake-up);
    /// longer ones split the night and are left out. Owner's definition, issue #31.
    public static let shortWakeBridgeSeconds = 15 * 60

    /// One rest block: still/asleep samples joined across wake gaps under `shortWakeBridgeSeconds`.
    struct RestBlock: Equatable {
        var start: Int
        var end: Int
        var seconds: Int
        var hasAsleep: Bool
        /// End of the last asleep sample and the block's seconds up to it: the night ends at the final
        /// SLEEP, so still time after it (lying awake after a short UP) is not counted.
        var asleepEnd: Int = 0
        var secondsAtAsleepEnd: Int = 0
    }

    /// Rest blocks in time order. Each sample lasts until the next one, capped at `maxSleepSampleGapSeconds`
    /// (the last one 1 s); a data hole is never counted but does not split a block.
    static func restBlocks(_ samples: [SleepStateSample]) -> [RestBlock] {
        let s = samples.sorted { $0.ts < $1.ts }
        var blocks: [RestBlock] = []
        var open: RestBlock?
        var pendingWakeSeconds = 0
        for i in s.indices {
            let next = i + 1 < s.count ? s[i + 1].ts : s[i].ts + 1
            let dur = min(max(next - s[i].ts, 0), maxSleepSampleGapSeconds)
            let resting = s[i].state == stillState || s[i].state == asleepState
            if resting {
                var b = open ?? RestBlock(start: s[i].ts, end: s[i].ts, seconds: 0, hasAsleep: false)
                b.seconds += pendingWakeSeconds + dur   // a short wake gap inside the night counts
                b.end = s[i].ts + dur
                if s[i].state == asleepState {
                    b.hasAsleep = true
                    b.asleepEnd = b.end
                    b.secondsAtAsleepEnd = b.seconds
                }
                open = b
                pendingWakeSeconds = 0
            } else if let b = open {
                pendingWakeSeconds += dur
                if pendingWakeSeconds >= shortWakeBridgeSeconds {
                    blocks.append(b)
                    open = nil
                    pendingWakeSeconds = 0
                }
            }
        }
        if let b = open { blocks.append(b) }
        return blocks
    }

    /// The night's blocks: from the first block that reaches SLEEP to the last one that does, the last
    /// trimmed at its final asleep sample. Still-only blocks before or after are lying awake, not the
    /// night; ones in between are part of it.
    static func nightBlocks(_ samples: [SleepStateSample]) -> [RestBlock] {
        let blocks = restBlocks(samples)
        guard let first = blocks.firstIndex(where: \.hasAsleep),
              let last = blocks.lastIndex(where: \.hasAsleep) else { return [] }
        var night = Array(blocks[first...last])
        night[night.count - 1].end = blocks[last].asleepEnd
        night[night.count - 1].seconds = blocks[last].secondsAtAsleepEnd
        return night
    }

    /// Seconds asleep: still and asleep time in the night blocks, up to the final asleep sample, plus the
    /// short wake gaps inside them.
    /// 0 when the strap never reported SLEEP; nil when there are no samples at all.
    public static func sleepSeconds(_ samples: [SleepStateSample]) -> Int? {
        guard !samples.isEmpty else { return nil }
        return nightBlocks(samples).reduce(0) { $0 + $1.seconds }
    }

    /// Start of the first night block and end of the last, or nil when the strap never reported SLEEP.
    public static func sleepSpan(_ samples: [SleepStateSample]) -> (start: Int, end: Int)? {
        let night = nightBlocks(samples)
        guard let lo = night.first?.start, let hi = night.last?.end else { return nil }
        return (lo, hi)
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
