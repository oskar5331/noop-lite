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

    func testOneMinuteSitsAtTheMiddle() {
        for window in [480, 1_200, 3_600] {
            XCTAssertEqual(WorkoutDynamicAxis.fraction(age: 60, window: window), 0.5, accuracy: 1e-9)
            XCTAssertEqual(WorkoutDynamicAxis.fraction(age: 0, window: window), 0, accuracy: 1e-9)
            XCTAssertEqual(WorkoutDynamicAxis.fraction(age: Double(window), window: window), 1, accuracy: 1e-9)
        }
        XCTAssertEqual(WorkoutDynamicAxis.exponent(window: 480), log(0.5) / log(60.0 / 480.0), accuracy: 1e-12)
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
            XCTAssertNotEqual(label, "-0 min")
        }
        XCTAssertEqual(render(WorkoutDynamicAxis(), flat(180))?.leftLabel, "-8 min")
        XCTAssertEqual(render(WorkoutDynamicAxis(), flat(1_200))?.leftLabel, "-20 min")
    }

    func testTicksAreWholeMinutesWithRoomBetweenThem() throws {
        let plot = try XCTUnwrap(render(WorkoutDynamicAxis(), flat(1_800)))
        XCTAssertFalse(plot.ticks.isEmpty)
        XCTAssertEqual(plot.ticks.map(\.x), plot.ticks.map(\.x).sorted())
        for (a, b) in zip(plot.ticks, plot.ticks.dropFirst()) {
            XCTAssertGreaterThanOrEqual((b.x - a.x) * widthPt, LivePlotBuilder.tickGapPt - 0.001)
        }
        let early = try XCTUnwrap(render(WorkoutDynamicAxis(), flat(300)))
        XCTAssertEqual(early.ticks.map(\.label), ["-4", "-2", "-1"])
        XCTAssertEqual(try XCTUnwrap(early.ticks.last).x, 0.5, accuracy: 0.001, "one minute is at the middle")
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
        // The Squeezed window of a 19 s session is 20 s: its label reads "-0 min" (why Dynamic has a floor).
        XCTAssertEqual(try XCTUnwrap(render(SqueezedTimeAxis(), values)).leftLabel, "-0 min")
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
}
