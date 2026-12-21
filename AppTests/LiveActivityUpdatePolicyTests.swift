import XCTest
@testable import NoopLite

final class LiveActivityUpdatePolicyTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_765_969_200)

    func test_first_push_is_always_due() {
        XCTAssertTrue(LiveActivityUpdatePolicy.shouldPush(lastPushAt: nil, lastBpm: nil, bpm: 80, now: t0))
    }

    func test_changed_bpm_inside_minimum_interval_waits() {
        XCTAssertFalse(LiveActivityUpdatePolicy.shouldPush(
            lastPushAt: t0, lastBpm: 80, bpm: 90, now: t0.addingTimeInterval(1)))
    }

    func test_changed_bpm_after_minimum_interval_pushes() {
        XCTAssertTrue(LiveActivityUpdatePolicy.shouldPush(
            lastPushAt: t0, lastBpm: 80, bpm: 90,
            now: t0.addingTimeInterval(LiveActivityUpdatePolicy.minUpdateIntervalSeconds)))
    }

    func test_same_bpm_is_not_pushed_until_near_stale() {
        let early = t0.addingTimeInterval(10)
        XCTAssertFalse(LiveActivityUpdatePolicy.shouldPush(lastPushAt: t0, lastBpm: 80, bpm: 80, now: early))
        let nearStale = t0.addingTimeInterval(
            LiveActivityUpdatePolicy.staleAfterSeconds - LiveActivityUpdatePolicy.refreshMarginSeconds)
        XCTAssertTrue(LiveActivityUpdatePolicy.shouldPush(lastPushAt: t0, lastBpm: 80, bpm: 80, now: nearStale))
    }

    func test_bpm_going_missing_is_a_change() {
        XCTAssertTrue(LiveActivityUpdatePolicy.shouldPush(
            lastPushAt: t0, lastBpm: 80, bpm: nil, now: t0.addingTimeInterval(3)))
    }

    func test_stale_date_is_thirty_seconds_ahead() {
        XCTAssertEqual(LiveActivityUpdatePolicy.staleDate(now: t0), t0.addingTimeInterval(30))
    }

    func test_refresh_margin_leaves_room_before_stale() {
        XCTAssertLessThan(LiveActivityUpdatePolicy.refreshMarginSeconds, LiveActivityUpdatePolicy.staleAfterSeconds)
        XCTAssertGreaterThanOrEqual(
            LiveActivityUpdatePolicy.staleAfterSeconds - LiveActivityUpdatePolicy.refreshMarginSeconds,
            LiveActivityUpdatePolicy.minUpdateIntervalSeconds)
    }

    func test_renewal_before_eight_hours() {
        XCTAssertFalse(LiveActivityUpdatePolicy.needsRenewal(activityCreatedAt: t0, now: t0.addingTimeInterval(7 * 3600)))
        XCTAssertTrue(LiveActivityUpdatePolicy.needsRenewal(activityCreatedAt: t0, now: t0.addingTimeInterval(7.6 * 3600)))
        XCTAssertLessThan(LiveActivityUpdatePolicy.renewAfterSeconds, 8 * 3600)
    }
}
