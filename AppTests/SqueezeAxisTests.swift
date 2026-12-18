import XCTest
@testable import NoopLite

/// The Squeezed Live range (SqueezeAxis, SqueezedTimeAxis) and the plot path shared by every range
/// (SessionHR, LivePlotBuilder, LinearTimeAxis).
final class SqueezeAxisTests: XCTestCase {

    /// `minutes` of flat heart rate at `rest`, with an effort to `peak` for `effortSeconds` starting at
    /// each given minute.
    private func session(minutes: Int, rest: Double = 65, peak: Double = 110, effortSeconds: Int = 120,
                         effortsAt: [Int] = []) -> [Double] {
        var hr = [Double](repeating: rest, count: minutes * 60)
        for m in effortsAt {
            for i in (m * 60)..<min(hr.count, m * 60 + effortSeconds) { hr[i] = peak }
        }
        return hr
    }

    // MARK: Effort detection

    func testFlatSessionHasNoEfforts() {
        let d = SqueezeAxis.detect(session(minutes: 30))
        XCTAssertTrue(d.efforts.isEmpty)
        XCTAssertFalse(d.changing.contains(true))
    }

    func testDetectsEffortWithPreRoll() {
        let d = SqueezeAxis.detect(session(minutes: 20, effortsAt: [10]))
        XCTAssertEqual(d.efforts.count, 1)
        let e = d.efforts.first
        // The 30 s average crosses +15 bpm about 10 s in; the band starts 20 s earlier.
        XCTAssertEqual(Double(e?.start ?? 0), Double(600 + 10 - 20), accuracy: 3)
        XCTAssertGreaterThan(e?.end ?? 0, 600 + 120)
        XCTAssertTrue(d.changing[610])
        XCTAssertFalse(d.changing[100])
    }

    func testSmallRiseIsNotAnEffort() {
        XCTAssertTrue(SqueezeAxis.detect(session(minutes: 20, peak: 75, effortsAt: [10])).efforts.isEmpty)
    }

    func testShortBlipIsNotAnEffortButARunningOneIs() {
        XCTAssertTrue(SqueezeAxis.detect(session(minutes: 20, effortSeconds: 8, effortsAt: [10])).efforts.isEmpty)
        // Still rising at the end of the series: kept, even though it is short so far.
        let running = SqueezeAxis.detect(Array(session(minutes: 20, effortsAt: [19]).prefix(19 * 60 + 25)))
        XCTAssertEqual(running.efforts.count, 1)
    }

    func testCloseEffortsMerge() {
        // Two 60 s efforts 40 s apart (the average stays up in between, or the gap is < 60 s).
        var hr = session(minutes: 20)
        for i in 600..<660 { hr[i] = 110 }
        for i in 700..<760 { hr[i] = 110 }
        XCTAssertEqual(SqueezeAxis.detect(hr).efforts.count, 1)
    }

    func testDetectorIsCausal() {
        let full = session(minutes: 40, effortsAt: [10, 25])
        let early = SqueezeAxis.detect(Array(full.prefix(20 * 60))).efforts
        let later = SqueezeAxis.detect(full).efforts
        XCTAssertEqual(early.first, later.first, "a finished effort doesn't move when more data arrives")
    }

    // MARK: Window

    func testWindowIsWholeSessionUpToSixEfforts() {
        let efforts = (0..<6).map { SqueezeAxis.Effort(start: 600 + $0 * 600, end: 700 + $0 * 600) }
        XCTAssertEqual(SqueezeAxis.window(efforts: efforts, elapsed: 5_000), 5_000)
    }

    func testWindowStartsTwoMinutesBeforeSixthNewestEffort() {
        let efforts = (0..<8).map { SqueezeAxis.Effort(start: 600 + $0 * 600, end: 700 + $0 * 600) }
        // Sixth newest of 8 is index 2, starting at 1,800 s; window starts at 1,680 s.
        XCTAssertEqual(SqueezeAxis.window(efforts: efforts, elapsed: 6_000), 6_000 - 1_680)
    }

    func testWindowNeverBelowTenMinutes() {
        let efforts = (0..<8).map { SqueezeAxis.Effort(start: 2_000 + $0 * 60, end: 2_030 + $0 * 60) }
        XCTAssertEqual(SqueezeAxis.window(efforts: efforts, elapsed: 2_600), 600)
        XCTAssertEqual(SqueezeAxis.window(efforts: [], elapsed: 200), 200, "short session: all of it")
    }

    func testWindowIgnoresEffortsThatJustStarted() {
        let efforts = (0..<7).map { SqueezeAxis.Effort(start: 600 + $0 * 600, end: 700 + $0 * 600) }
        // The 7th starts 10 s before now: not counted yet, so still 6 efforts → whole session.
        XCTAssertEqual(SqueezeAxis.window(efforts: efforts, elapsed: 600 + 6 * 600 + 10), 600 + 6 * 600 + 10)
    }

    func testEasingMovesPartWayAndNeverPastElapsed() {
        XCTAssertEqual(SqueezeAxis.eased(shown: nil, target: 900, elapsed: 3_000), 900)
        XCTAssertEqual(SqueezeAxis.eased(shown: 3_000, target: 1_000, elapsed: 3_000), 2_700, accuracy: 1e-9)
        XCTAssertEqual(SqueezeAxis.eased(shown: 3_000, target: 3_500, elapsed: 3_100), 3_075, accuracy: 1e-9)
    }

    // MARK: Width

    func testWidthSpansExactlyOne() {
        let hr = session(minutes: 120, effortsAt: [20, 50, 90])
        let d = SqueezeAxis.detect(hr)
        let scale = SqueezeAxis.scale(d, elapsed: hr.count, window: hr.count, widthPt: 346)
        XCTAssertEqual(scale.fraction(age: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(scale.fraction(age: Double(hr.count)), 1, accuracy: 1e-9)
        var last = 0.0
        for age in stride(from: 0.0, through: Double(hr.count), by: 7) {
            let f = scale.fraction(age: age)
            XCTAssertGreaterThanOrEqual(f, last - 1e-12, "monotone")
            last = f
        }
    }

    func testNewestMinuteKeepsTenPercent() {
        let hr = session(minutes: 180, effortsAt: [30, 100])
        let scale = SqueezeAxis.scale(SqueezeAxis.detect(hr), elapsed: hr.count, window: hr.count, widthPt: 346)
        XCTAssertEqual(scale.fraction(age: 60), 0.1, accuracy: 1e-9)
        XCTAssertEqual(scale.fraction(age: 30), 0.05, accuracy: 1e-9)
    }

    func testTenMinuteWindowHasNoPinnedMinute() {
        let hr = session(minutes: 10)
        let scale = SqueezeAxis.scale(SqueezeAxis.detect(hr), elapsed: hr.count, window: 600, widthPt: 346)
        XCTAssertEqual(scale.newestShare, 0)
        // Flat: pure recency weighting, so the newest minute gets more than a linear 10%.
        XCTAssertGreaterThan(scale.fraction(age: 60), 0.1)
    }

    func testEffortsGetAtLeastSixteenPoints() {
        // A desk day: 8 h flat with three short stair climbs. Unboosted, a 2 min effort hours ago
        // would be a sliver.
        let hr = session(minutes: 480, effortSeconds: 120, effortsAt: [60, 200, 400])
        let d = SqueezeAxis.detect(hr)
        let w = 346.0
        let scale = SqueezeAxis.scale(d, elapsed: hr.count, window: hr.count, widthPt: w)
        XCTAssertGreaterThan(scale.boost, 1)
        for e in d.efforts {
            let ageStart = Double(hr.count - max(0, e.start - SqueezeAxis.effortContextBeforeSeconds))
            let ageEnd = Double(hr.count - min(hr.count, e.end + SqueezeAxis.effortContextAfterSeconds))
            let pt = (scale.fraction(age: ageStart) - scale.fraction(age: ageEnd)) * w
            XCTAssertGreaterThanOrEqual(pt, SqueezeAxis.minEffortPt - 0.5, "effort at \(e.start) s")
        }
    }

    func testChangingSecondsCappedAtThreeQuartersOfWidth() {
        // Mostly changing: a sawtooth all session long would otherwise get almost all the width.
        var hr: [Double] = []
        for i in 0..<(240 * 60) { hr.append(i % 600 < 300 ? 65 : 120) }
        let d = SqueezeAxis.detect(hr)
        let scale = SqueezeAxis.scale(d, elapsed: hr.count, window: hr.count, widthPt: 346, minEffortPt: 1_000)
        var calm = 0.0, changing = 0.0
        for age in 0..<hr.count {
            let w = pow(Double(age) / 60 + 1, -0.5)
            if d.changing[hr.count - 1 - age] { changing += w } else { calm += w }
        }
        XCTAssertGreaterThan(calm, 0)
        let share = scale.boost * changing / (calm + scale.boost * changing)
        XCTAssertLessThanOrEqual(share, 0.75 + 1e-9)
        XCTAssertEqual(scale.boost, 3 * calm / changing, accuracy: 1e-6)
    }

    // MARK: Session buffer and plot

    func testSessionBufferIsOneHertzAndCapped() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        var s: [SessionHR.Sample] = []
        s = SessionHR.appending(.init(at: t0, bpm: 60), to: s)
        s = SessionHR.appending(.init(at: t0.addingTimeInterval(0.5), bpm: 61), to: s)
        XCTAssertEqual(s.map(\.bpm), [61], "same second: replaced")
        s = SessionHR.appending(.init(at: t0.addingTimeInterval(1), bpm: 62), to: s)
        XCTAssertEqual(s.count, 2)
        s = SessionHR.appending(.init(at: t0.addingTimeInterval(SessionHR.capSeconds + 5), bpm: 70), to: s)
        XCTAssertEqual(s.map(\.bpm), [70], "older than the cap: dropped")
    }

    func testPerSecondCarriesForwardAndKeepsGaps() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let s: [SessionHR.Sample] = [.init(at: t0, bpm: 60), .init(at: t0.addingTimeInterval(3), bpm: 70),
                                     .init(at: t0.addingTimeInterval(5), bpm: nil),
                                     .init(at: t0.addingTimeInterval(8), bpm: 80)]
        let v = SessionHR.perSecond(s, now: t0.addingTimeInterval(9.4))
        XCTAssertEqual(v, [60, 60, 60, 70, 70, nil, nil, nil, 80, 80])
        XCTAssertEqual(SessionHR.filled([nil, 60, nil, 70]), [60, 60, 60, 70])
        let stale = SessionHR.perSecond([.init(at: t0, bpm: 60)],
                                        now: t0.addingTimeInterval(Double(SessionHR.maxCarrySeconds + 10)))
        XCTAssertNil(stale.last ?? nil, "no reading for minutes: not carried forever")
    }

    func testLinearPlotSpansTheRangeAndSplitsAtGaps() {
        var values: [Double?] = Array(repeating: 70, count: 400)
        for i in 200..<230 { values[i] = nil }
        var axis = LinearTimeAxis(seconds: 300)
        let plot = axis.plot(values, widthPt: 346)
        XCTAssertEqual(plot?.points.last?.x, 1)
        XCTAssertLessThan(plot?.points.first?.x ?? 1, 0.02)
        XCTAssertEqual(Set(plot?.points.map(\.segment) ?? []).count, 2)
        XCTAssertEqual(plot?.ticks.map(\.label), ["2 min"], "one mark: the whole-minute moment nearest the middle")
        XCTAssertEqual(plot?.yRange, 60...80)
        XCTAssertEqual(plot?.yLabels, [70], "a flat line has one bpm label")
        XCTAssertEqual(plot?.leftLabel, "5 min")
    }

    func testPlotSmoothsSparseColumns() {
        var values: [Double?] = Array(repeating: 70, count: 300)
        values[150] = 130  // one-sample spike
        var axis = LinearTimeAxis(seconds: 300)
        let plot = axis.plot(values, widthPt: 346)
        XCTAssertLessThan(plot?.points.map(\.bpm).max() ?? 999, 100)
        XCTAssertNil(axis.plot([nil, nil], widthPt: 346))
    }

    func testSqueezedAxisShowsWholeDayAndEases() {
        let hr = session(minutes: 480, effortsAt: [60, 200, 400])
        var axis = SqueezedTimeAxis()
        let plot = axis.plot(hr.map { Optional($0) }, widthPt: 346)
        XCTAssertEqual(plot?.windowSeconds, hr.count, "three efforts: the whole 8 h")
        XCTAssertEqual(plot?.leftLabel, "8 h")
        XCTAssertEqual(plot?.ticks.count, 1)
        // Many efforts appear: the target window shrinks, the shown one eases toward it.
        let busy = session(minutes: 480, effortsAt: [60, 200, 400, 420, 430, 440, 450, 460])
        let next = axis.plot(busy.map { Optional($0) }, widthPt: 346)
        XCTAssertLessThan(next?.windowSeconds ?? .max, hr.count)
        XCTAssertGreaterThan(next?.windowSeconds ?? 0, SqueezeAxis.window(
            efforts: SqueezeAxis.detect(busy).efforts, elapsed: busy.count))
        XCTAssertEqual(LiveRange.allCases.map(\.title), ["5 min", "10 min", "Squeezed"])
    }

    func testLabels() {
        XCTAssertEqual(LivePlotBuilder.agoLabel(900), "15 min")
        XCTAssertEqual(LivePlotBuilder.agoLabel(179), "2 min", "whole minutes, rounded down")
        XCTAssertEqual(LivePlotBuilder.agoLabel(20), "1 min")
        XCTAssertEqual(LivePlotBuilder.agoLabel(3_600), "1 h")
        XCTAssertEqual(LivePlotBuilder.agoLabel(9_000), "2.5 h")
        XCTAssertEqual(LivePlotBuilder.spanLabel(600), "10 min")
    }
}
