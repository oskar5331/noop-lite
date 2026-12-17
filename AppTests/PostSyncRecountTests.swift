import XCTest
@testable import NoopLite

final class PostSyncRecountTests: XCTestCase {
    private func recount(syncInProgress: Bool) -> PostSyncRecount {
        PostSyncRecount(workoutId: 1, startedAt: 0, endedAt: 60, requestedAt: Date(timeIntervalSince1970: 0),
                        requiredCompletions: PostSyncRecount.completions(syncInProgress: syncInProgress))
    }

    func testTheFirstCompletionCountsWhenNoSyncWasRunning() {
        var pending = recount(syncInProgress: false)
        XCTAssertTrue(pending.recordCompletion())
    }

    func testTheSecondCompletionCountsWhenASyncWasRunning() {
        var pending = recount(syncInProgress: true)
        XCTAssertFalse(pending.recordCompletion())
        XCTAssertTrue(pending.recordCompletion())
    }
}
