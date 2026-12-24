import XCTest
@testable import NoopLite

/// Pure ordering rules for matching write acknowledgements to alarm bursts.
final class AlarmWriteTrackerTests: XCTestCase {
    private func burst(_ tracker: inout AlarmWriteTracker, writes: Int) -> UUID {
        let id = tracker.beginBatch(expected: writes)
        for _ in 0..<writes { tracker.didSend(batch: id) }
        return id
    }

    func testAllAcknowledgedConfirmsOnTheLastOne() {
        var tracker = AlarmWriteTracker()
        let id = burst(&tracker, writes: 3)
        XCTAssertNil(tracker.didComplete(error: nil))
        XCTAssertNil(tracker.didComplete(error: nil))
        XCTAssertEqual(tracker.didComplete(error: nil), .confirmed(batch: id, count: 3))
    }

    func testForeignWritesAroundTheBurstAreNotCounted() {
        var tracker = AlarmWriteTracker()
        tracker.didSend(batch: nil)
        let id = tracker.beginBatch(expected: 2)
        tracker.didSend(batch: id)
        tracker.didSend(batch: nil)
        tracker.didSend(batch: id)
        XCTAssertNil(tracker.didComplete(error: "foreign failure"))
        XCTAssertNil(tracker.didComplete(error: nil))
        XCTAssertNil(tracker.didComplete(error: nil))
        XCTAssertEqual(tracker.didComplete(error: nil), .confirmed(batch: id, count: 2))
    }

    func testErrorMidBatchFailsOnceAndKeepsTheOrderForTheNextBatch() {
        var tracker = AlarmWriteTracker()
        let first = burst(&tracker, writes: 3)
        let second = burst(&tracker, writes: 1)
        XCTAssertNil(tracker.didComplete(error: nil))
        XCTAssertEqual(tracker.didComplete(error: "lost"), .failed(batch: first, reason: "lost"))
        XCTAssertNil(tracker.didComplete(error: nil), "the failed batch's last write")
        XCTAssertEqual(tracker.didComplete(error: nil), .confirmed(batch: second, count: 1))
    }

    func testResetMidBatchFailsItAndClearsTheQueue() {
        var tracker = AlarmWriteTracker()
        let id = burst(&tracker, writes: 2)
        XCTAssertNil(tracker.didComplete(error: nil))
        XCTAssertEqual(tracker.reset(reason: "disconnected"), [.failed(batch: id, reason: "disconnected")])
        XCTAssertNil(tracker.didComplete(error: nil))
        XCTAssertEqual(tracker.reset(reason: "disconnected"), [])
    }

    func testCompletionWithEmptyQueueIsIgnored() {
        var tracker = AlarmWriteTracker()
        XCTAssertNil(tracker.didComplete(error: nil))
        XCTAssertNil(tracker.didComplete(error: "stray"))
    }
}
