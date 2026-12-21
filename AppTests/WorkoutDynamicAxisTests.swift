import XCTest
@testable import NoopLite

/// The workout graph's Dynamic range, and the empty-graph bug it exposed in `LivePlotBuilder`.
final class WorkoutDynamicAxisTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_765_969_200)
    private let widthPt = 346.0

    private func render(_ axis: any LiveTimeAxis, _ values: [Double?]) -> LivePlot? {
        var axis = axis
        return axis.plot(values, widthPt: widthPt)
    }

    private func flat(_ seconds: Int, bpm: Double = 73) -> [Double?] {
        [Double?](repeating: bpm, count: seconds)
    }

    func testGentleCurvePutsAQuarterOfTheSessionAgoNearTheMiddle() {
        for window in [480, 1_200, 3_600] {
            XCTAssertEqual(WorkoutDynamicAxis.fraction(age: 0, window: window), 0, accuracy: 1e-9)
            XCTAssertEqual(WorkoutDynamicAxis.fraction(age: Double(window), window: window), 1, accuracy: 1e-9)
            // (1/3)^0.65 = 0.49: a third of the window ago sits at about the middle, whatever the length.
            XCTAssertEqual(WorkoutDynamicAxis.fraction(age: Double(window) / 3, window: window), 0.49, accuracy: 0.01)
        }
        // 45 min session: the middle is about 15 min ago (not 1 min, which squeezed far too hard).
        XCTAssertEqual(WorkoutDynamicAxis.fraction(age: 900, window: 2_700), 0.49, accuracy: 0.01)
        XCTAssertLessThan(WorkoutDynamicAxis.fraction(age: 60, window: 2_700), 0.15)
    }

    func testOlderSecondsShrinkGraduallyNeverCrushed() {
        // Width of one minute at increasing ages in a 60 min session: shrinks steadily, oldest still visible.
        let widths = stride(from: 60, through: 3_540, by: 60).map {
            (WorkoutDynamicAxis.fraction(age: Double($0 + 60), window: 3_600)
                - WorkoutDynamicAxis.fraction(age: Double($0), window: 3_600)) * widthPt
        }
        XCTAssertEqual(widths, widths.sorted(by: >))
        XCTAssertGreaterThan(widths.last ?? 0, 3, "the oldest minute stays at least one column wide")
    }

    func testWindowIsEightMinutesForAShortSessionAndTheSessionWhenLonger() {
        XCTAssertEqual(render(WorkoutDynamicAxis(), flat(180))?.windowSeconds, 480)
        XCTAssertEqual(render(WorkoutDynamicAxis(), flat(1_200))?.windowSeconds, 1_200)
        XCTAssertEqual(WorkoutDynamicAxis.windowSeconds(elapsed: 19), 480)
    }

    func testTwoMinutesOfContiguousSamplesFormOneAscendingSegment() throws {
        let plot = try XCTUnwrap(render(WorkoutDynamicAxis(), flat(120)))
        XCTAssertGreaterThanOrEqual(plot.points.count, 2)
        XCTAssertEqual(Set(plot.points.map(\.segment)).count, 1)
        XCTAssertTrue(plot.points.allSatisfy { (0...1).contains($0.x) })
        XCTAssertEqual(plot.points.map(\.x), plot.points.map(\.x).sorted())
        XCTAssertEqual(plot.points.last?.x, 1)
        // Before 8 minutes have passed the data fills only the right part.
        XCTAssertGreaterThan(plot.points.first?.x ?? 0, 0.3)
    }

    func testLeftLabelIsNeverZeroMinutes() {
        for seconds in [1, 2, 19, 60, 180, 480, 1_200] {
            let label = render(WorkoutDynamicAxis(), flat(seconds))?.leftLabel
            XCTAssertNotNil(label)
            XCTAssertNotEqual(label, "0 min")
        }
        XCTAssertEqual(render(WorkoutDynamicAxis(), flat(180))?.leftLabel, "8 min")
        XCTAssertEqual(render(WorkoutDynamicAxis(), flat(1_200))?.leftLabel, "20 min")
    }

    func testOneMarkThatDriftsLeftWithTheLineThenHandsOver() throws {
        var axis = WorkoutDynamicAxis()
        var previous: LiveTick?
        var handovers = 0
        for seconds in stride(from: 300, through: 3_600, by: 10) {
            let plot = try XCTUnwrap(axis.plot(flat(seconds), widthPt: widthPt))
            XCTAssertEqual(plot.ticks.count, 1, "\(seconds) s: exactly one mark")
            let tick = try XCTUnwrap(plot.ticks.first)
            XCTAssertTrue((0.25...0.75).contains(tick.x), "\(seconds) s: near the middle, x \(tick.x)")
            XCTAssertFalse(tick.label.hasPrefix("-"))
            if let previous {
                if tick.x > previous.x { handovers += 1 } else { XCTAssertLessThanOrEqual(tick.x, previous.x) }
            }
            previous = tick
        }
        XCTAssertGreaterThan(handovers, 2, "a newer minute takes over when the mark leaves the middle")
    }

    func testNoDataPlotsNothing() {
        XCTAssertNil(render(WorkoutDynamicAxis(), []))
        XCTAssertNil(render(WorkoutDynamicAxis(), [nil, nil, nil]))
    }

    func testAGapInTheReadingsStillSplitsTheLine() throws {
        var values = flat(300)
        for i in 100..<160 { values[i] = nil }
        let plot = try XCTUnwrap(render(WorkoutDynamicAxis(), values))
        XCTAssertEqual(Set(plot.points.map(\.segment)).count, 2)
    }

    // MARK: Empty graph on the recording screen

    /// Root cause: segments were split wherever two neighbouring columns were more than one column
    /// apart. A short or stretched axis (19 s over the whole width in the Squeezed axis, the newest seconds
    /// of the Dynamic one) spreads neighbouring seconds many columns apart, so every point became its own
    /// one-point segment and the chart drew no line at all.
    func testAShortRecordingDrawsOneConnectedLineOnEveryAxis() throws {
        let session = (0..<20).map { SessionHR.Sample(at: t0.addingTimeInterval(Double($0)), bpm: 73) }
        let inWorkout = WorkoutHRWindow.samples(session, since: t0)
        let values = SessionHR.perSecond(inWorkout, now: t0.addingTimeInterval(19.4))
        XCTAssertEqual(values.count, 20)
        let axes: [any LiveTimeAxis] = [SqueezedTimeAxis(), WorkoutDynamicAxis()]
            + WorkoutGraphRange.allCases.map { $0.makeAxis() }
        for index in axes.indices {
            let drawn = try XCTUnwrap(render(axes[index], values))
            XCTAssertGreaterThanOrEqual(drawn.points.count, 2, "axis \(index)")
            XCTAssertEqual(Set(drawn.points.map(\.segment)).count, 1, "axis \(index): one line, not one segment per point")
        }
        // The Squeezed window of a 19 s session is 20 s: its label reads "0 min" (why Dynamic has a floor).
        XCTAssertEqual(try XCTUnwrap(render(SqueezedTimeAxis(), values)).leftLabel, "0 min")
    }

    func testWorkoutWindowDropsSamplesBeforeStartAndAGapMarkerBeforeIt() {
        let session = [SessionHR.Sample(at: t0.addingTimeInterval(-10), bpm: 60),
                       SessionHR.Sample(at: t0.addingTimeInterval(-5), bpm: nil),
                       SessionHR.Sample(at: t0, bpm: 70)]
        XCTAssertEqual(WorkoutHRWindow.samples(session, since: t0).map(\.bpm), [70])
    }

    // MARK: Ranges

    func testGraphRangesAndTheirAxes() throws {
        XCTAssertEqual(WorkoutGraphRange.allCases.map(\.title), ["Dynamic", "5 min", "10 min"])
        let five = try XCTUnwrap(render(WorkoutGraphRange.fiveMinutes.makeAxis(), flat(400)))
        XCTAssertEqual(five.windowSeconds, LiveRange.fiveMinutesSeconds)
        let ten = try XCTUnwrap(render(WorkoutGraphRange.tenMinutes.makeAxis(), flat(700)))
        XCTAssertEqual(ten.windowSeconds, LiveRange.tenMinutesSeconds)
        let dynamic = try XCTUnwrap(render(WorkoutGraphRange.dynamic.makeAxis(), flat(100)))
        XCTAssertEqual(dynamic.windowSeconds, WorkoutDynamicAxis.minWindowSeconds)
    }

    // MARK: Old parts of the line hold still

    /// Oskar, 2026-12-18: the left end "moved up and down like a snake" with no scale change. Pixel-column
    /// buckets re-cut the seconds on every redraw; time-aligned blocks keep each average fixed.
    func testOlderPartOfTheLineDoesNotWriggleBetweenRedraws() throws {
        let values: [Double?] = (0..<1_300).map { second -> Double? in
            let t = Double(second)
            let slow: Double = 12 * sin(t / 23)
            let fast: Double = 5 * sin(t / 7)
            return 70 + slow + fast
        }
        var changed = 0, compared = 0
        for seconds in stride(from: 1_200, to: 1_260, by: 1) {
            var axis = WorkoutDynamicAxis()
            let before = try XCTUnwrap(axis.plot(Array(values.prefix(seconds)), widthPt: widthPt))
            var next = WorkoutDynamicAxis()
            let after = try XCTUnwrap(next.plot(Array(values.prefix(seconds + 1)), widthPt: widthPt))
            // Points shift right-to-left between redraws, so match heights, not positions.
            let oldAfter = Set(after.points.map(\.bpm))
            for bpm in before.points.filter({ $0.x < 0.5 }).map(\.bpm) {
                compared += 1
                if !oldAfter.contains(bpm) { changed += 1 }
            }
        }
        XCTAssertGreaterThan(compared, 1_000)
        XCTAssertLessThan(Double(changed) / Double(compared), 0.05, "older points keep their height second to second")
    }
}
