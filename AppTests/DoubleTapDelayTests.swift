import XCTest
@testable import NoopLite

final class DoubleTapDelayTests: XCTestCase {
    private let strapTs = 1_765_969_200

    private func record(delay: Double, notified: Double? = nil, strap: Int? = 1_765_969_200) -> DoubleTapRecord {
        let base = Date(timeIntervalSince1970: Double(strapTs))
        return DoubleTapRecord(strapTs: strap, receivedAt: base.addingTimeInterval(delay),
                               notifiedAt: notified.map { base.addingTimeInterval($0) })
    }

    func test_delay_is_received_minus_strap_time() {
        XCTAssertEqual(record(delay: 1.4).delaySeconds ?? -1, 1.4, accuracy: 0.0001)
        XCTAssertNil(record(delay: 1, strap: nil).delaySeconds)
    }

    func test_tap_log_line() {
        let line = DoubleTapDelaySummary.logLine(number: 3, record: record(delay: 1.4, notified: 1.5))
        XCTAssertEqual(line, "Double-tap test #3: strap 1765969200, received +1.4 s, notified +1.5 s")
    }

    func test_tap_log_line_without_notification_or_strap_time() {
        let line = DoubleTapDelaySummary.logLine(number: 1, record: record(delay: 2, strap: nil))
        XCTAssertEqual(line, "Double-tap test #1: strap none, received n/a, notified n/a")
    }

    func test_summary_median_worst_and_line() {
        var summary = DoubleTapDelaySummary()
        for delay in [1.0, 6.8, 1.4] { summary.add(record(delay: delay)) }
        XCTAssertEqual(summary.count, 3)
        XCTAssertEqual(summary.medianSeconds ?? -1, 1.4, accuracy: 0.0001)
        XCTAssertEqual(summary.worstSeconds ?? -1, 6.8, accuracy: 0.0001)
        XCTAssertEqual(summary.summaryLine, "Double-tap test: 3 taps, median 1.4 s, worst 6.8 s")
        XCTAssertEqual(summary.delaysLine, "Median 1.4 s · worst 6.8 s")
    }

    func test_median_of_even_count_and_empty_summary() {
        var summary = DoubleTapDelaySummary()
        XCTAssertNil(summary.medianSeconds)
        XCTAssertEqual(summary.summaryLine, "Double-tap test: 0 taps, median n/a, worst n/a")
        summary.add(record(delay: 1))
        summary.add(record(delay: 2))
        XCTAssertEqual(summary.medianSeconds ?? -1, 1.5, accuracy: 0.0001)
    }
}
