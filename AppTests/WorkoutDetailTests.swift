import XCTest
import WhoopProtocol
import WhoopStore
@testable import NoopLite

final class WorkoutDetailTests: XCTestCase {
    private let start = 1_800_000_000

    private func record(endedAt: Int?) -> WorkoutRecord {
        WorkoutRecord(id: 1, deviceId: "d", activity: nil, placement: "leftWrist", heavyData: false,
                      startedAt: start, endedAt: endedAt, reviewed: false, appVersion: nil)
    }

    func testStatsAndDuration() {
        let samples = [HRSample(ts: start + 60, bpm: 100), HRSample(ts: start, bpm: 80),
                       HRSample(ts: start + 120, bpm: 120)]
        let detail = WorkoutDetail(record: record(endedAt: start + 180), samples: samples, marks: [])
        XCTAssertEqual(detail.durationSeconds, 180)
        XCTAssertEqual(detail.avgBpm, 100)
        XCTAssertEqual(detail.maxBpm, 120)
        XCTAssertEqual(detail.minBpm, 80)
        XCTAssertEqual(detail.gapsOverThreshold, 2)
        XCTAssertEqual(detail.chartPoints.map(\.minutes), [0, 1, 2])
    }

    func testEmptyHasNoStats() {
        let detail = WorkoutDetail(record: record(endedAt: start + 30), samples: [], marks: [])
        XCTAssertNil(detail.avgBpm)
        XCTAssertNil(detail.maxBpm)
        XCTAssertEqual(detail.axisMaxMinutes, 1)
    }

    func testOpenWorkoutMeasuredToLastSample() {
        let detail = WorkoutDetail(record: record(endedAt: nil), samples: [HRSample(ts: start + 90, bpm: 70)],
                                   marks: [])
        XCTAssertEqual(detail.durationSeconds, 90)
    }

    func testMarkOffsetsInMinutes() {
        let mark = WorkoutMark(id: 1, workoutId: 1, tsMs: Int64(start + 150) * 1_000, source: "button", strapTs: nil)
        let detail = WorkoutDetail(record: record(endedAt: start + 300), samples: [], marks: [mark])
        XCTAssertEqual(detail.markMinutes, [2.5])
    }

    func testDownsamplesToCap() {
        let samples = (0..<5_000).map { HRSample(ts: start + $0, bpm: 60 + $0 % 40) }
        let detail = WorkoutDetail(record: record(endedAt: start + 5_000), samples: samples, marks: [])
        XCTAssertLessThanOrEqual(detail.chartPoints.count, WorkoutDetail.maxChartPoints)
        XCTAssertGreaterThan(detail.chartPoints.count, WorkoutDetail.maxChartPoints / 2)
    }

    func testPlotSegmentsJoinCloseGapsOnly() {
        let points = [LivePlotPoint(x: 0.0, bpm: 70, segment: 0), LivePlotPoint(x: 0.04, bpm: 71, segment: 1),
                      LivePlotPoint(x: 0.5, bpm: 72, segment: 2)]
        let joined = PlotSegments.joined(points, widthPt: 300)
        XCTAssertEqual(joined.map(\.segment), [0, 0, 1])
        XCTAssertEqual(PlotSegments.lone(joined).map(\.x), [0.5])
    }
}
