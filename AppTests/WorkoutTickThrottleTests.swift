import XCTest
@testable import NoopLite

final class WorkoutTickThrottleTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_765_969_200)

    func testRunsOncePerInterval() {
        var throttle = WorkoutTickThrottle()
        XCTAssertTrue(throttle.shouldRun(now: t0))
        XCTAssertFalse(throttle.shouldRun(now: t0.addingTimeInterval(0.05)))
        XCTAssertFalse(throttle.shouldRun(now: t0.addingTimeInterval(WorkoutTickThrottle.minIntervalSeconds - 0.01)))
        XCTAssertTrue(throttle.shouldRun(now: t0.addingTimeInterval(WorkoutTickThrottle.minIntervalSeconds)))
    }

    func testTheForegroundTimerIsNeverThrottled() {
        var throttle = WorkoutTickThrottle()
        XCTAssertGreaterThanOrEqual(WorkoutTickThrottle.timerIntervalSeconds, WorkoutTickThrottle.minIntervalSeconds)
        for step in 0..<8 {
            XCTAssertTrue(throttle.shouldRun(now: t0.addingTimeInterval(Double(step) * WorkoutTickThrottle.timerIntervalSeconds)))
        }
    }

    func testAClockStepBackwardsRunsRatherThanFreezing() {
        var throttle = WorkoutTickThrottle()
        XCTAssertTrue(throttle.shouldRun(now: t0))
        XCTAssertTrue(throttle.shouldRun(now: t0.addingTimeInterval(-30)))
    }
}
