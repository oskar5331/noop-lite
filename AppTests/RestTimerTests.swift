import XCTest
@testable import NoopLite

final class RestTimerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_765_969_200)

    func test_idle_timer_has_no_remaining_and_is_not_due() {
        let timer = RestTimer()
        XCTAssertNil(timer.remaining(now: t0))
        XCTAssertFalse(timer.isDue(now: t0))
    }

    func test_counts_down_then_is_due() {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 90)
        XCTAssertEqual(timer.remaining(now: t0.addingTimeInterval(30)), 60)
        XCTAssertFalse(timer.isDue(now: t0.addingTimeInterval(89)))
        XCTAssertTrue(timer.isDue(now: t0.addingTimeInterval(90)))
        XCTAssertEqual(timer.remaining(now: t0.addingTimeInterval(500)), 0)
    }

    func test_consume_due_fires_once_per_countdown() {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 10)
        XCTAssertFalse(timer.consumeDue(now: t0.addingTimeInterval(5)))
        XCTAssertTrue(timer.consumeDue(now: t0.addingTimeInterval(10)))
        XCTAssertFalse(timer.consumeDue(now: t0.addingTimeInterval(11)))
        timer.start(at: t0.addingTimeInterval(20), seconds: 10)
        XCTAssertFalse(timer.consumeDue(now: t0.addingTimeInterval(25)))
        XCTAssertTrue(timer.consumeDue(now: t0.addingTimeInterval(30)))
    }

    func test_new_mark_restarts_a_running_countdown() {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 60)
        timer.start(at: t0.addingTimeInterval(50), seconds: 60)
        XCTAssertEqual(timer.remaining(now: t0.addingTimeInterval(70)), 40)
    }

    func test_stop_clears() {
        var timer = RestTimer()
        timer.start(at: t0, seconds: 10)
        timer.stop()
        XCTAssertNil(timer.remaining(now: t0))
        XCTAssertFalse(timer.consumeDue(now: t0.addingTimeInterval(99)))
    }
}
