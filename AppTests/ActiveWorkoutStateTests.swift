import XCTest
@testable import NoopLite

final class ActiveWorkoutStateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_765_969_200)

    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString) ?? .standard
    }

    private func sample() -> ActiveWorkoutState {
        var timer = RestTimer()
        timer.start(at: t0.addingTimeInterval(60), seconds: 90)
        return ActiveWorkoutState(workoutId: 7, startedAt: t0, activity: "Strength",
                                  placement: .rightWrist, restTimer: timer)
    }

    func test_store_load_round_trip() {
        let defaults = freshDefaults()
        let state = sample()
        state.store(in: defaults)
        XCTAssertEqual(ActiveWorkoutState.load(from: defaults), state)
    }

    func test_quick_start_has_no_activity() {
        let defaults = freshDefaults()
        var state = sample()
        state.activity = nil
        state.store(in: defaults)
        XCTAssertNil(ActiveWorkoutState.load(from: defaults)?.activity)
    }

    func test_clear_removes_snapshot() {
        let defaults = freshDefaults()
        sample().store(in: defaults)
        ActiveWorkoutState.clear(from: defaults)
        XCTAssertNil(ActiveWorkoutState.load(from: defaults))
    }

    func test_garbage_empty_and_missing_decode_to_nil() {
        XCTAssertNil(ActiveWorkoutState.decode(nil))
        XCTAssertNil(ActiveWorkoutState.decode(Data()))
        XCTAssertNil(ActiveWorkoutState.decode(Data("not json".utf8)))
    }

    func test_implausible_workout_id_is_rejected() {
        var state = sample()
        state.workoutId = 0
        XCTAssertNil(ActiveWorkoutState.decode(state.encoded()))
    }

    func test_snapshot_without_setup_decodes_as_older_format() throws {
        let state = sample()   // setup nil: the encoder omits the key, exactly like a pre-setup snapshot
        let data = try XCTUnwrap(state.encoded())
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("setup"))
        XCTAssertNil(ActiveWorkoutState.decode(data)?.setup)
    }

    func test_setup_round_trips() {
        let defaults = freshDefaults()
        var state = sample()
        state.setup = WorkoutSetup(placement: .upperArm, heavyData: true, buzzOnStartEnd: true,
                                   doubleTapMarks: false, restTimerOn: true, restSeconds: 90)
        state.store(in: defaults)
        XCTAssertEqual(ActiveWorkoutState.load(from: defaults)?.setup, state.setup)
    }
}
