import XCTest
@testable import NoopLite

/// The graph's single drifting time mark.
final class DriftingMarkTests: XCTestCase {
    private let widthPt = 346.0

    func testPicksTheWholeMinuteNearestTheMiddleAndLabelsItsAge() throws {
        var mark = DriftingMark()
        // Linear 10 min window, 900 s of data: newest second 899, moments 300...840 in the window.
        let tick = try XCTUnwrap(mark.update(count: 900, window: 600, widthPt: widthPt) { min(1, $0 / 600) })
        XCTAssertEqual(mark.momentSeconds, 600, "age 299 s sits at 0.50")
        XCTAssertEqual(tick.label, "4 min")
        XCTAssertEqual(tick.x, 1 - 299.0 / 600, accuracy: 1e-9)
    }

    func testKeepsItsMomentWhileInsideTheZoneThenHandsOver() throws {
        var mark = DriftingMark()
        _ = mark.update(count: 900, window: 600, widthPt: widthPt) { min(1, $0 / 600) }
        // 100 s later the same moment is 399 s old (share 0.67): kept, drifted left.
        let kept = try XCTUnwrap(mark.update(count: 1_000, window: 600, widthPt: widthPt) { min(1, $0 / 600) })
        XCTAssertEqual(mark.momentSeconds, 600)
        XCTAssertEqual(kept.label, "6 min")
        // Another 30 s: share 0.72, out of the zone, so the minute nearest the middle takes over.
        _ = mark.update(count: 1_030, window: 600, widthPt: widthPt) { min(1, $0 / 600) }
        XCTAssertEqual(mark.momentSeconds, 720)
    }

    func testNoMarkWhenNoMinuteFitsBetweenTheEndLabels() {
        var mark = DriftingMark()
        XCTAssertNil(mark.update(count: 30, window: 30, widthPt: widthPt) { min(1, $0 / 30) })
        XCTAssertNil(mark.momentSeconds)
    }
}
