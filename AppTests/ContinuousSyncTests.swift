import XCTest
import WhoopProtocol
@testable import NoopLite

/// noop-lite continuous sync: the pure pieces behind Live mode and the coverage line.
final class ContinuousSyncTests: XCTestCase {

    // MARK: - RMSSD

    func testRmssdOfSteadyAlternationIsTheStep() {
        let rr = (0..<21).map { $0.isMultiple(of: 2) ? 800 : 840 }   // successive diffs all ±40
        XCTAssertEqual(LiveMetrics.rmssd(rr) ?? 0, 40, accuracy: 0.001)
    }

    func testRmssdSkipsArtefactPairsAndNeedsEnoughPairs() {
        var rr = (0..<21).map { $0.isMultiple(of: 2) ? 800 : 840 }
        rr.insert(1600, at: 10)   // a missed beat: both neighbouring pairs exceed 20 %
        XCTAssertEqual(LiveMetrics.rmssd(rr) ?? 0, 40, accuracy: 0.001)
        XCTAssertNil(LiveMetrics.rmssd([800, 810, 820]))
        XCTAssertNil(LiveMetrics.rmssd([]))
    }

    // MARK: - Motion

    func testMotionIntensityIsZeroAtRestAndGrowsWithMovement() {
        let rest = Array(repeating: RawImuSample(ax: 0, ay: 0, az: 1, gx: 0, gy: 0, gz: 0), count: 100)
        XCTAssertEqual(LiveMetrics.motionIntensity(rest), 0, accuracy: 1e-9)
        let moving = (0..<100).map { i in RawImuSample(ax: 0, ay: 0, az: i.isMultiple(of: 2) ? 1.5 : 0.5,
                                                       gx: 0, gy: 0, gz: 0) }
        XCTAssertEqual(LiveMetrics.motionIntensity(moving), 0.5, accuracy: 1e-9)
        XCTAssertEqual(LiveMetrics.motionIntensity([]), 0)
    }

    func testSamplesPerSecondFromFrameArrivals() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let arrivals = (0..<5).map { t0.addingTimeInterval(Double($0)) }   // one 100-sample frame per second
        XCTAssertEqual(LiveMetrics.samplesPerSecond(frameArrivals: arrivals, samplesPerFrame: 100,
                                                    now: t0.addingTimeInterval(4)), 100)
        XCTAssertNil(LiveMetrics.samplesPerSecond(frameArrivals: [t0], samplesPerFrame: 100, now: t0))
    }

    func testHeartRateChartKeepsOnlyTheWindow() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        var pts: [LiveMetrics.HRPoint] = []
        for s in stride(from: 0, through: 600, by: 60) {
            pts = LiveMetrics.appending(.init(at: t0.addingTimeInterval(Double(s)), bpm: 60), to: pts, window: 300)
        }
        XCTAssertEqual(pts.first?.at, t0.addingTimeInterval(300))
        XCTAssertEqual(pts.count, 6)
    }

    // MARK: - Coverage

    func testCoverageCountsMinutesAndGaps() {
        // 60-minute window; samples every 10 s except minutes 20..<32 (a 12-minute gap) and 50..<53 (3 min).
        let from = 0, to = 3_600
        let ts = stride(from: 0, to: to, by: 10).filter { t in
            let m = t / 60
            return !(20..<32).contains(m) && !(50..<53).contains(m)
        }
        let c = HRCoverage.summarize(timestamps: ts, from: from, to: to, gapMinutes: 5)
        XCTAssertEqual(c.totalMinutes, 60)
        XCTAssertEqual(c.coveredMinutes, 45)
        XCTAssertEqual(c.longestGapMinutes, 12)
        XCTAssertEqual(c.gapCount, 1)       // the 3-minute hole is below the gap threshold
        XCTAssertEqual(c.percent, 75)
    }

    func testCoverageOfEmptyWindowAndTrailingGap() {
        XCTAssertEqual(HRCoverage.summarize(timestamps: [], from: 0, to: 30).totalMinutes, 0)
        let c = HRCoverage.summarize(timestamps: [0, 60], from: 0, to: 600)
        XCTAssertEqual(c.coveredMinutes, 2)
        XCTAssertEqual(c.longestGapMinutes, 8)
        XCTAssertEqual(c.gapCount, 1)
    }

    // MARK: - Cadence

    func testHistoryIsPulledEveryFiveMinutes() {
        XCTAssertEqual(BLEManager.backfillIntervalSeconds, 300)
        XCTAssertEqual(BackfillPolicy.periodicFloorSeconds, 300)
    }
}

final class LiveMotionStartTests: XCTestCase {
    func testStartedOnlyWhenAnImuFrameArrivedAfterTheRequest() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(BLEManager.liveMotionStarted(startedAt: t0, lastImuAt: nil))
        XCTAssertFalse(BLEManager.liveMotionStarted(startedAt: nil, lastImuAt: t0))
        XCTAssertFalse(BLEManager.liveMotionStarted(startedAt: t0, lastImuAt: t0.addingTimeInterval(-1)))
        XCTAssertTrue(BLEManager.liveMotionStarted(startedAt: t0, lastImuAt: t0.addingTimeInterval(2)))
    }
}
