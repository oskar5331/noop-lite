import XCTest
import WhoopStore
@testable import NoopLite

final class LiveActivityIntentTests: XCTestCase {
    func testStartAndEndFollowTheWorkoutId() {
        XCTAssertEqual(LiveActivityIntent.onWorkoutChange(previousId: nil, newId: 7), .start)
        XCTAssertEqual(LiveActivityIntent.onWorkoutChange(previousId: 7, newId: nil), .end)
        XCTAssertEqual(LiveActivityIntent.onWorkoutChange(previousId: 7, newId: 8), .start)
        XCTAssertEqual(LiveActivityIntent.onWorkoutChange(previousId: 7, newId: 7), .none)
        XCTAssertEqual(LiveActivityIntent.onWorkoutChange(previousId: nil, newId: nil), .none)
    }

    func testForegroundOnlyRestartsWhileAWorkoutIsOpen() {
        XCTAssertEqual(LiveActivityIntent.onForeground(workoutId: nil), .none)
        XCTAssertEqual(LiveActivityIntent.onForeground(workoutId: 7), .ensureRunning)
    }

    /// The recorder end to end: `$active` publishes before the property changes, so the intent must come
    /// from the emitted value (the bug: reading `active` in the sink saw the old workout at End).
    @MainActor
    func testEndEmitsAnEndIntentFromThePublishedValue() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString) ?? .standard
        let recorder = WorkoutRecorder(store: try await WhoopStore.inMemory(), defaults: defaults, deviceId: { "d" },
                                       setRealtime: { _ in }, buzz: { _ in }, requestSync: {}, log: { _ in })
        var intents: [LiveActivityIntent] = []
        var lastId: Int64?
        let sub = recorder.$active.dropFirst().sink { state in
            intents.append(LiveActivityIntent.onWorkoutChange(previousId: lastId, newId: state?.workoutId))
            lastId = state?.workoutId
        }
        let t0 = Date(timeIntervalSince1970: 1_765_969_200)
        await recorder.start(setup: WorkoutSetup(placement: .upperArm, heavyData: true, buzzOnStartEnd: false,
                                                 doubleTapMarks: true, restTimerOn: false, restSeconds: nil),
                             activity: nil, now: t0)
        await recorder.mark(source: .button, strapTs: nil, now: t0.addingTimeInterval(5))
        await recorder.end(now: t0.addingTimeInterval(60))
        sub.cancel()
        XCTAssertEqual(intents, [.start, .none, .end], "the mark re-publishes `active` for the same workout")
    }
}
