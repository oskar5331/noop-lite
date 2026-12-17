import XCTest
@testable import NoopLite

final class WorkoutSetupTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString) ?? .standard
    }

    func test_defaults() {
        let setup = WorkoutSetup.load(freshDefaults())
        XCTAssertEqual(setup.placement, .leftWrist)
        XCTAssertTrue(setup.doubleTapMarks)
        XCTAssertFalse(setup.heavyData)
        XCTAssertFalse(setup.buzzOnStartEnd)
        XCTAssertFalse(setup.restTimerOn)
        XCTAssertNil(setup.restSeconds)
        XCTAssertTrue(setup.canStart)
    }

    func test_placement_display_names() {
        XCTAssertEqual(WorkoutPlacement.allCases.map(\.displayName),
                       ["Left wrist", "Right wrist", "Upper arm", "Other"])
    }

    func test_cannot_start_while_rest_timer_on_without_seconds() {
        var setup = WorkoutSetup()
        setup.restTimerOn = true
        XCTAssertFalse(setup.canStart)
        setup.restSeconds = 90
        XCTAssertTrue(setup.canStart)
    }

    func test_save_and_load_round_trip_remembers_last_values() {
        let defaults = freshDefaults()
        var setup = WorkoutSetup()
        setup.placement = .upperArm
        setup.heavyData = true
        setup.buzzOnStartEnd = true
        setup.doubleTapMarks = false
        setup.restTimerOn = true
        setup.restSeconds = 75
        setup.save(defaults)
        XCTAssertEqual(WorkoutSetup.load(defaults), setup)
        XCTAssertEqual(WorkoutSetup.quickStart(defaults).placement, .upperArm)
    }

    func test_rest_seconds_kept_when_timer_turned_off() {
        let defaults = freshDefaults()
        var setup = WorkoutSetup()
        setup.restSeconds = 60
        setup.save(defaults)
        setup.restTimerOn = false
        setup.save(defaults)
        XCTAssertEqual(WorkoutSetup.load(defaults).restSeconds, 60)
    }

    func test_stored_rest_seconds_are_clamped_and_bad_placement_ignored() {
        let defaults = freshDefaults()
        defaults.set(5000, forKey: "noopLite.workout.restSeconds")
        defaults.set("elbow", forKey: "noopLite.workout.placement")
        let setup = WorkoutSetup.load(defaults)
        XCTAssertEqual(setup.restSeconds, WorkoutSetup.restMaxSeconds)
        XCTAssertEqual(setup.placement, .leftWrist)
        XCTAssertEqual(WorkoutSetup.clampedRestSeconds(1), WorkoutSetup.restMinSeconds)
    }
}
