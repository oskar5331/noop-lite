import Foundation

// The Live graph's data path, pure and tested: the session heart rate buffer (`SessionHR`), the
// per-second series it becomes, a time axis strategy per range (`LiveTimeAxis`), and the smoothed
// points the chart draws (`LivePlot`). Smoothing follows the squeeze lab: 3 pt columns, a light
// gaussian where columns hold few samples, then a monotone curve in the chart.

// MARK: - Session buffer

enum SessionHR {
    /// One reading; `bpm == nil` marks where readings stopped (strap off or link lost).
    struct Sample: Equatable, Sendable {
        let at: Date
        let bpm: Int?
    }

    /// The session buffer keeps at most this much (a long hike or a whole day of wear).
    static let capSeconds: TimeInterval = 12 * 3_600
    /// A value is carried forward at most this long without a new reading (the buffer only gets a
    /// point when the heart rate changes, so a short flat stretch has no points of its own).
    static let maxCarrySeconds = 300

    /// Append at 1 Hz: a reading in the same whole second as the last replaces it. Drops samples
    /// older than `cap` before the new one.
    static func appending(_ s: Sample, to samples: [Sample], cap: TimeInterval = capSeconds) -> [Sample] {
        var out = samples
        if let last = out.last, floor(last.at.timeIntervalSince1970) == floor(s.at.timeIntervalSince1970) {
            out.removeLast()
        }
        out.append(s)
        if let first = out.first, s.at.timeIntervalSince(first.at) > cap {
            out.removeAll { s.at.timeIntervalSince($0.at) > cap }
        }
        return out
    }

    /// One value per whole second from the first sample's second through `now`'s; nil where there
    /// was no reading. Second i covers [start + i, start + i + 1).
    static func perSecond(_ samples: [Sample], now: Date, cap: TimeInterval = capSeconds) -> [Double?] {
        guard let first = samples.first else { return [] }
        let start = max(floor(first.at.timeIntervalSince1970), floor(now.timeIntervalSince1970) - cap + 1)
        let count = Int(floor(now.timeIntervalSince1970) - start) + 1
        guard count > 0 else { return [] }
        var out = [Double?](repeating: nil, count: count)
        var next = 0
        var current: Int?
        var currentAt = 0
        for i in 0..<count {
            let end = start + Double(i) + 1
            while next < samples.count, samples[next].at.timeIntervalSince1970 < end {
                current = samples[next].bpm
                currentAt = i
                next += 1
            }
            if let bpm = current, i - currentAt <= maxCarrySeconds { out[i] = Double(bpm) }
        }
        return out
    }

    /// Fill gaps with the previous value (leading gaps with the first), for the effort detector.
    static func filled(_ values: [Double?]) -> [Double] {
        var last = values.first(where: { $0 != nil }).flatMap { $0 } ?? 0
        return values.map { v in
            if let v { last = v }
            return last
        }
    }
}

// MARK: - Plot

struct LivePlotPoint: Equatable {
    /// 0 at the left edge, 1 at the right (now).
    let x: Double
    let bpm: Double
    /// Points with different segments are not joined (a gap in the readings).
    let segment: Int
}

struct LiveTick: Equatable {
    let x: Double
    let label: String
}

struct LivePlot: Equatable {
    let points: [LivePlotPoint]
    let ticks: [LiveTick]
    let yRange: ClosedRange<Double>
    /// The only bpm labels: the low and high of the drawn line (one value when flat). Gridline values
    /// changed with every rescale and read as noise (Oskar, 2026-12-18).
    let yLabels: [Double]
    let windowSeconds: Int
    /// Label at the left edge ("10 min", "2.5 h"): how long ago the window starts.
    var leftLabel: String { LivePlotBuilder.spanLabel(windowSeconds) }
}

enum LivePlotBuilder {
    /// Column width the visible seconds are averaged into.
    static let columnPt = 3.0
    /// Columns holding fewer samples than this are smoothed with their neighbours (the noisy recent
    /// end); fuller columns keep their height so squeezed efforts stay tall.
    static let smoothBelowSamples = 20
    /// The y range pads the data by this much and rounds out to 10 bpm.
    static let yPadBpm = 6.0
    static let yStepBpm = 10.0

    /// Points and ticks for `values` (per second, newest last) over the newest `window` seconds,
    /// where `fraction(age)` is the share of the width from the right edge. nil without data.
    static func build(_ values: [Double?], window: Int, widthPt: Double, mark: inout DriftingMark,
                      fraction: (Double) -> Double) -> LivePlot? {
        let width = max(widthPt, 1)
        let columns = bucket(values, window: window, width: width, fraction: fraction)
        guard !columns.isEmpty else { return nil }
        var points = smoothed(columns, width: width)
        if values.last.flatMap({ $0 }) != nil, let last = points.last {
            points[points.count - 1] = LivePlotPoint(x: 1, bpm: last.bpm, segment: last.segment)
        }
        let lo = points.map(\.bpm).min() ?? 0, hi = points.map(\.bpm).max() ?? 0
        let yRange = (((lo - yPadBpm) / yStepBpm).rounded(.down) * yStepBpm)
            ... (((hi + yPadBpm) / yStepBpm).rounded(.up) * yStepBpm)
        let yLabels = lo.rounded() == hi.rounded() ? [lo.rounded()] : [lo.rounded(), hi.rounded()]
        let tick = mark.update(count: values.count, window: window, widthPt: width, fraction: fraction)
        return LivePlot(points: points, ticks: tick.map { [$0] } ?? [], yRange: yRange, yLabels: yLabels,
                        windowSeconds: window)
    }

    private struct Column {
        /// Centre of the block, 0...width points from the left.
        let xPt: Double
        var sum: Double
        var count: Int
        /// Count of reading gaps between this column's first sample and now (0 = newest stretch).
        let gapsSinceNow: Int
    }

    /// Seconds are averaged in blocks aligned to the session's own seconds (a block of 4 is always
    /// seconds 0-3, 4-7, ...). Blocks split top-down from `2^maxBlockPower` while the block's newest
    /// second would still be wider than one `columnPt` at that size, so every second of a block agrees
    /// on its size. A block's average never changes once complete; it only merges with its twin when it
    /// has aged into a stretch squeezed twice as hard. Pixel-column
    /// buckets re-cut the seconds every redraw, so old parts of the line wriggled (Oskar, 2026-12-18).
    private static func bucket(_ values: [Double?], window: Int, width: Double,
                               fraction: (Double) -> Double) -> [Column] {
        struct Key: Hashable { let size: Int; let start: Int }
        var byKey: [Key: Column] = [:]
        let n = values.count
        // A break in the line is a break in the readings, never a jump between columns: an axis that
        // stretches the newest seconds (the workout's Dynamic range) puts neighbouring seconds many
        // columns apart, and every point then became its own one-point segment with no line.
        var gaps = 0
        var inGap = false
        var seenValue = false
        for age in 0..<max(0, window) {
            let i = n - 1 - age
            guard i >= 0 else { break }
            guard let v = values[i] else {
                inGap = seenValue
                continue
            }
            if inGap { gaps += 1 }
            inGap = false
            seenValue = true
            let size = blockSeconds(second: i, newest: n - 1, width: width, fraction: fraction)
            let key = Key(size: size, start: i / size * size)
            if byKey[key] == nil {
                let centreAge = Double(n - 1 - key.start) - Double(size) / 2 + 0.5
                let xPt = width - fraction(max(0, centreAge)) * width
                byKey[key] = Column(xPt: xPt, sum: 0, count: 0, gapsSinceNow: gaps)
            }
            byKey[key]?.sum += v
            byKey[key]?.count += 1
        }
        return byKey.values.filter { $0.xPt >= 0 && $0.xPt <= width }.sorted { $0.xPt < $1.xPt }
    }

    /// Largest block: 2^12 s (68 min), more than one column even across a 12 h session.
    static let maxBlockPower = 12

    /// Size (seconds, a power of two) of the aligned block that holds `second`. Decided from the block's
    /// own newest second only, so all of its seconds get the same answer.
    static func blockSeconds(second: Int, newest: Int, width: Double, fraction: (Double) -> Double) -> Int {
        var size = 1 << maxBlockPower
        while size > 1 {
            let blockNewest = min(second / size * size + size - 1, newest)
            let age = Double(newest - blockNewest)
            let ptPerSecond = max(1e-9, (fraction(age + 1) - fraction(age)) * width)
            guard Double(size) > columnPt / ptPerSecond else { break }
            size /= 2
        }
        return size
    }

    /// Column means, gaussian-smoothed over ±2 neighbours of the same segment where sparse.
    private static func smoothed(_ columns: [Column], width: Double) -> [LivePlotPoint] {
        var segment = 0
        var segments: [Int] = []
        for (i, c) in columns.enumerated() {
            if i > 0, c.gapsSinceNow != columns[i - 1].gapsSinceNow { segment += 1 }
            segments.append(segment)
        }
        let means = columns.map { $0.sum / Double($0.count) }
        return columns.indices.map { i in
            let x = min(1, columns[i].xPt / width)
            guard columns[i].count < smoothBelowSamples else {
                return LivePlotPoint(x: x, bpm: means[i], segment: segments[i])
            }
            var sum = 0.0, weights = 0.0
            for j in -2...2 {
                let k = i + j
                guard k >= 0, k < columns.count, segments[k] == segments[i] else { continue }
                let w = exp(-Double(j * j) / 2)
                sum += means[k] * w
                weights += w
            }
            return LivePlotPoint(x: x, bpm: sum / weights, segment: segments[i])
        }
    }

    /// "3 min", "1 h", "2.5 h": how long ago, in whole minutes (rounded down) under an hour, no minus sign.
    static func agoLabel(_ seconds: Int) -> String {
        seconds >= 3_600 ? "\(hours(seconds)) h" : "\(max(1, seconds / 60)) min"
    }

    /// "10 min" under an hour, else "2.5 h".
    static func spanLabel(_ seconds: Int) -> String {
        seconds >= 3_600 ? "\(hours(seconds)) h" : "\(Int((Double(seconds) / 60).rounded())) min"
    }

    private static func hours(_ seconds: Int) -> String {
        let h = (Double(seconds) / 3_600 * 10).rounded() / 10
        return h == h.rounded() ? String(Int(h)) : String(h)
    }
}

// MARK: - Time axes

/// How the Live graph maps time onto its x axis: one strategy per `LiveRange`. Called once a second
/// with the session's per-second heart rate (newest last); may keep state between calls (the
/// Squeezed range eases its window).
protocol LiveTimeAxis {
    mutating func plot(_ values: [Double?], widthPt: Double) -> LivePlot?
}

/// Plain sliding window: the last `seconds`, evenly spaced.
struct LinearTimeAxis: LiveTimeAxis {
    let seconds: Int
    private var mark = DriftingMark()

    init(seconds: Int) { self.seconds = seconds }

    mutating func plot(_ values: [Double?], widthPt: Double) -> LivePlot? {
        let span = Double(max(1, seconds))
        return LivePlotBuilder.build(values, window: seconds, widthPt: widthPt, mark: &mark) {
            min(1, $0 / span)
        }
    }
}

/// The Squeezed range (`SqueezeAxis`): dynamic window, eased while live, effort-weighted widths.
struct SqueezedTimeAxis: LiveTimeAxis {
    private(set) var shownWindow: Double?
    private var mark = DriftingMark()

    mutating func plot(_ values: [Double?], widthPt: Double) -> LivePlot? {
        let elapsed = values.count
        guard elapsed > 0 else { return nil }
        let detection = SqueezeAxis.detect(SessionHR.filled(values))
        let target = SqueezeAxis.window(efforts: detection.efforts, elapsed: elapsed)
        let shown = SqueezeAxis.eased(shown: shownWindow, target: target, elapsed: elapsed)
        shownWindow = shown
        let window = max(1, Int(shown.rounded()))
        let scale = SqueezeAxis.scale(detection, elapsed: elapsed, window: window, widthPt: widthPt)
        return LivePlotBuilder.build(values, window: window, widthPt: widthPt, mark: &mark) {
            scale.fraction(age: $0)
        }
    }
}
