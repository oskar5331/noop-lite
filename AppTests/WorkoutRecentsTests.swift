import XCTest
@testable import NoopLite

final class WorkoutRecentsTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString) ?? .standard
    }

    func test_most_recent_first_and_capped_at_five() {
        let defaults = freshDefaults()
        for name in ["A", "B", "C", "D", "E", "F"] { WorkoutRecents.recordSelection(name, in: defaults) }
        XCTAssertEqual(WorkoutRecents.recent(defaults), ["F", "E", "D", "C", "B"])
    }

    func test_reselection_moves_to_front_without_duplicates_case_insensitively() {
        let defaults = freshDefaults()
        for name in ["Running", "Yoga", "Strength"] { WorkoutRecents.recordSelection(name, in: defaults) }
        WorkoutRecents.recordSelection("running", in: defaults)
        XCTAssertEqual(WorkoutRecents.recent(defaults), ["running", "Strength", "Yoga"])
    }

    func test_blank_and_comma_names_are_ignored() {
        let defaults = freshDefaults()
        WorkoutRecents.recordSelection("Yoga", in: defaults)
        WorkoutRecents.recordSelection("  ", in: defaults)
        WorkoutRecents.recordSelection("a,b", in: defaults)
        XCTAssertEqual(WorkoutRecents.recent(defaults), ["Yoga"])
    }

    func test_empty_defaults_have_no_recents() {
        XCTAssertEqual(WorkoutRecents.recent(freshDefaults()), [])
    }
}
