import Foundation
import WhoopProtocol
import WhoopStore

/// One stored workout shaped for the overview screen: stats, graph points and mark positions, all
/// pure so they test without the app. The graph reads the store, never the live buffer.
struct WorkoutDetail: Equatable {
    struct ChartPoint: Equatable {
        let minutes: Double
        let bpm: Double
    }

    /// The overview graph draws at most this many points; a long workout stores tens of thousands of
    /// 1 Hz samples, far more than the screen has pixels for.
    static let maxChartPoints = 600

    let record: WorkoutRecord
    let samples: [HRSample]
    let marks: [WorkoutMark]

    init(record: WorkoutRecord, samples: [HRSample], marks: [WorkoutMark]) {
        self.record = record
        self.samples = samples.sorted { $0.ts < $1.ts }
        self.marks = marks
        self.chartPoints = Self.makeChartPoints(self.samples, start: record.startedAt)
    }

    private static func makeChartPoints(_ samples: [HRSample], start: Int) -> [ChartPoint] {
        let raw = samples.map { ChartPoint(minutes: minutes(ts: Double($0.ts), start: start), bpm: Double($0.bpm)) }
        guard raw.count > maxChartPoints else { return raw }
        let bucket = Int((Double(raw.count) / Double(maxChartPoints)).rounded(.up))
        return stride(from: 0, to: raw.count, by: bucket).map { from in
            let slice = raw[from..<min(from + bucket, raw.count)]
            let n = Double(slice.count)
            return ChartPoint(minutes: slice.reduce(0) { $0 + $1.minutes } / n,
                              bpm: slice.reduce(0) { $0 + $1.bpm } / n)
        }
    }

    var startDate: Date { Date(timeIntervalSince1970: TimeInterval(record.startedAt)) }

    /// The recorded span; an open workout is measured to its last sample.
    var durationSeconds: Int {
        let end = record.endedAt ?? samples.last?.ts ?? record.startedAt
        return max(0, end - record.startedAt)
    }

    var avgBpm: Int? {
        guard !samples.isEmpty else { return nil }
        return Int((Double(samples.reduce(0) { $0 + $1.bpm }) / Double(samples.count)).rounded())
    }
    var maxBpm: Int? { samples.map(\.bpm).max() }
    var minBpm: Int? { samples.map(\.bpm).min() }

    var gapsOverThreshold: Int { WorkoutFacts.compute(samples).gapsOverThreshold }

    /// Elapsed minutes since the start, averaged into buckets when there are more than `maxChartPoints`.
    /// Computed once at init: the view reads it on every redraw.
    let chartPoints: [ChartPoint]

    /// Mark positions in elapsed minutes (marks are stored in phone-clock milliseconds).
    var markMinutes: [Double] {
        marks.map { Self.minutes(ts: Double($0.tsMs) / 1_000, start: record.startedAt) }
    }

    /// The x axis ends at the recorded span, or at the last point when that runs longer.
    var axisMaxMinutes: Double {
        max(Double(durationSeconds) / 60, chartPoints.last?.minutes ?? 0, 1)
    }

    private static func minutes(ts: Double, start: Int) -> Double { max(0, (ts - Double(start)) / 60) }
}

/// Helpers for the live graph's plot segments.
enum PlotSegments {
    /// Points alone in their segment, which need a dot to show at all: a one-point segment draws no
    /// line in Swift Charts.
    static func lone(_ points: [LivePlotPoint]) -> [LivePlotPoint] {
        let counts = Dictionary(grouping: points, by: \.segment).mapValues(\.count)
        return points.filter { counts[$0.segment] == 1 }
    }
}
