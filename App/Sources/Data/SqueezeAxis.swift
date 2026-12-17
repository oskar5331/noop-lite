import Foundation

/// The "Squeezed" Live range: a time axis that keeps the whole session on screen and gives width to
/// efforts, squeezing flat stretches. Ported from the "Dynamic" view of the squeeze lab (2026-12,
/// project file squeeze/squeeze-lab.html): effort detector, dynamic window and width weighting.
/// Pure and per-second: index 0 of every array is the oldest second, the last is the newest.
enum SqueezeAxis {
    /// A rise of the 30 s average at least this far above the lowest 30 s average of the previous
    /// 3 minutes counts as effort (lab: 15 bpm caught every stair climb without flagging fidgeting).
    static let effortRiseBpm = 15.0
    /// Averaging span for the effort detector.
    static let averageSeconds = 30
    /// The baseline is the lowest average over this look-back.
    static let baselineSeconds = 180
    /// An effort must last this long (unless it is still running).
    static let minEffortSeconds = 30
    /// Efforts closer than this are merged into one.
    static let mergeGapSeconds = 60
    /// An effort's band starts this far before the detector fires (the average lags the rise).
    static let effortPreRollSeconds = 20
    /// A second is "changing" when the 30 s average moved at least this much…
    static let changeBpm = 6.0
    /// …within this many seconds.
    static let changeLookbackSeconds = 90

    /// Show the whole session until it holds more than this many efforts.
    static let keptEfforts = 6
    /// Then start this long before the oldest kept effort.
    static let leadBeforeEffortSeconds = 120
    /// Never show less than this.
    static let minWindowSeconds = 600
    /// Efforts starting this close to now are not counted yet when choosing the window.
    static let settleSeconds = 20

    /// Older seconds are weighted by recency: (age / 60 s + 1)^-0.5.
    static let recencyScaleSeconds = 60.0
    static let recencyExponent = -0.5
    /// The newest minute keeps this share of the width (about 35 pt, like the 10 min range).
    static let newestMinuteShare = 0.1
    static let newestMinuteSeconds = 60
    /// Changing seconds are boosted until every effort is at least this wide.
    static let minEffortPt = 16.0
    /// Changing seconds never take more than 75% of the width: boost ≤ 3 × calm / changing.
    static let maxChangingToCalmRatio = 3.0
    /// Context around an effort counted towards its width: before and after it.
    static let effortContextBeforeSeconds = 60
    static let effortContextAfterSeconds = 120

    struct Effort: Equatable {
        /// First second (inclusive) and end (exclusive), as indices into the series.
        var start: Int
        var end: Int
    }

    struct Detection: Equatable {
        var efforts: [Effort]
        /// Per second: the 30 s average moved `changeBpm`+ within `changeLookbackSeconds`.
        var changing: [Bool]
    }

    // MARK: Effort detection

    /// Causal effort detector: works on a growing series, so efforts don't move as time passes.
    static func detect(_ hr: [Double], riseBpm: Double = effortRiseBpm) -> Detection {
        let n = hr.count
        let avg = trailingAverages(hr)
        var changing = [Bool](repeating: false, count: n)
        var segments: [Effort] = []
        var minQueue: [Int] = []  // indices with increasing averages: front is the window minimum
        var head = 0
        var onset: Int?
        for i in 0..<n {
            while minQueue.count > head, let last = minQueue.last, avg[last] >= avg[i] { minQueue.removeLast() }
            minQueue.append(i)
            while minQueue[head] < i - baselineSeconds { head += 1 }
            let active = avg[i] >= avg[minQueue[head]] + riseBpm
            if active, onset == nil { onset = i }
            if !active, let start = onset { segments.append(Effort(start: start, end: i)); onset = nil }
            changing[i] = abs(avg[i] - avg[max(0, i - changeLookbackSeconds)]) >= changeBpm
        }
        if let start = onset { segments.append(Effort(start: start, end: n)) }
        return Detection(efforts: merged(segments, count: n), changing: changing)
    }

    /// 30 s trailing mean at every second.
    static func trailingAverages(_ hr: [Double]) -> [Double] {
        var prefix = [0.0]
        prefix.reserveCapacity(hr.count + 1)
        for v in hr { prefix.append((prefix.last ?? 0) + v) }
        return hr.indices.map { i in
            let j = max(0, i - (averageSeconds - 1))
            return (prefix[i + 1] - prefix[j]) / Double(i + 1 - j)
        }
    }

    /// Merge segments closer than `mergeGapSeconds`, add the pre-roll, drop short finished ones.
    private static func merged(_ segments: [Effort], count n: Int) -> [Effort] {
        var out: [Effort] = []
        for s in segments {
            if let last = out.last, s.start - last.end < mergeGapSeconds {
                out[out.count - 1].end = s.end
            } else {
                out.append(Effort(start: max(0, s.start - effortPreRollSeconds), end: s.end))
            }
        }
        return out.filter { $0.end - $0.start >= minEffortSeconds || $0.end >= n }
    }

    // MARK: Window

    /// Seconds to show: the whole session while it holds `keep` efforts or fewer, else from
    /// `leadBeforeEffortSeconds` before the `keep`-th newest effort; at least 10 minutes (or the
    /// whole session when it is shorter).
    static func window(efforts: [Effort], elapsed: Int, keep: Int = keptEfforts) -> Int {
        let settled = efforts.filter { $0.start < elapsed - settleSeconds }
        var w = elapsed
        if settled.count > keep {
            w = elapsed - (settled[settled.count - keep].start - leadBeforeEffortSeconds)
        }
        return max(min(elapsed, minWindowSeconds), min(elapsed, w))
    }

    /// Ease a shown window towards its target, so it doesn't jump when an effort drops out.
    static let easeShare = 0.15
    static func eased(shown: Double?, target: Int, elapsed: Int) -> Double {
        guard let shown else { return Double(target) }
        return min(Double(elapsed), shown + (Double(target) - shown) * easeShare)
    }

    // MARK: Width

    /// Width weighting for a window of `window` seconds ending at the newest second of a series of
    /// `elapsed` seconds. `fraction(age:)` is the share of the width from the right edge.
    static func scale(_ detection: Detection, elapsed: Int, window win: Int, widthPt: Double,
                      minEffortPt: Double = minEffortPt) -> Scale {
        let win = max(1, win)
        var weight = [Double](repeating: 0, count: win)
        var isChanging = [Bool](repeating: false, count: win)
        var calm = 0.0, changingSum = 0.0
        for age in 0..<win {
            let t = elapsed - 1 - age
            isChanging[age] = t >= 0 && t < detection.changing.count && detection.changing[t]
            weight[age] = pow(Double(age) / recencyScaleSeconds + 1, recencyExponent)
            if isChanging[age] { changingSum += weight[age] } else { calm += weight[age] }
        }
        let newestShare = win > minWindowSeconds ? newestMinuteShare : 0
        // Pinning the newest minute scales everything older by at least (1 - share): ask for that
        // much more so efforts still end up `minEffortPt` wide.
        let boost = changingBoost(detection.efforts, elapsed: elapsed, weight: weight, isChanging: isChanging,
                                  calm: calm, changing: changingSum, widthPt: widthPt,
                                  minEffortPt: minEffortPt / (1 - newestShare))
        var cumulative = [0.0]
        cumulative.reserveCapacity(win + 1)
        for age in 0..<win {
            cumulative.append((cumulative.last ?? 0) + weight[age] * (isChanging[age] ? boost : 1))
        }
        return Scale(cumulative: cumulative, boost: boost, newestShare: newestShare)
    }

    /// Smallest boost of changing seconds that makes every effort `minEffortPt` wide, capped so
    /// changing seconds take at most 75% of the width; never below 1.
    private static func changingBoost(_ efforts: [Effort], elapsed: Int, weight: [Double], isChanging: [Bool],
                                      calm: Double, changing: Double, widthPt: Double,
                                      minEffortPt: Double) -> Double {
        let win = weight.count
        var boost = 1.0
        for e in efforts where e.start < elapsed {
            var s = 0.0, c = 0.0
            let from = max(0, e.start - effortContextBeforeSeconds)
            let to = min(elapsed, e.end + effortContextAfterSeconds)
            for t in stride(from: from, to: to, by: 1) {
                let age = elapsed - 1 - t
                guard age >= 0, age < win else { continue }
                if isChanging[age] { s += weight[age] } else { c += weight[age] }
            }
            guard s > 0 else { continue }
            // (B·s + c) / (calm + B·changing) · W ≥ minEffortPt, solved for B.
            let den = s * widthPt - minEffortPt * changing
            let need = den > 0 ? (minEffortPt * calm - c * widthPt) / den : .greatestFiniteMagnitude
            boost = max(boost, need)
        }
        if changing > 0, calm > 0 { boost = min(boost, maxChangingToCalmRatio * calm / changing) }
        return max(1, boost)
    }

    struct Scale: Equatable {
        /// Running weight sum by age, `window + 1` entries.
        let cumulative: [Double]
        let boost: Double
        /// Share of the width pinned to the newest minute (0 for windows of 10 minutes or less).
        let newestShare: Double

        var window: Int { cumulative.count - 1 }

        /// Share of the width (0 at the right edge, 1 at the left) for a point `age` seconds old.
        func fraction(age: Double) -> Double {
            guard newestShare > 0 else { return raw(age) }
            let minute = Double(SqueezeAxis.newestMinuteSeconds)
            if age <= minute { return newestShare * age / minute }
            let r60 = raw(minute)
            guard r60 < 1 else { return 1 }
            return newestShare + (1 - newestShare) * (raw(age) - r60) / (1 - r60)
        }

        private func raw(_ age: Double) -> Double {
            let total = cumulative.last ?? 1
            guard total > 0 else { return 0 }
            let a = min(Double(window), max(0, age))
            let i = Int(a.rounded(.down)), f = a - Double(i)
            let next = i < window ? (cumulative[i + 1] - cumulative[i]) * f : 0
            return (cumulative[i] + next) / total
        }
    }
}
