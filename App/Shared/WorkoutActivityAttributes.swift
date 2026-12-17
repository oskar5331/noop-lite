import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// The Lock Screen / Dynamic Island workout banner. Compiled into both the app (which starts and updates it)
/// and the `NoopLiteWidgets` extension (which draws it), so it stays tiny and Foundation-only.
/// Based on upstream `NOOPActivityAttributes` (see UPSTREAM.md).
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Current heart rate; nil draws "--".
        var bpm: Int?
    }

    /// Shown in the banner when the workout has no activity name.
    static let defaultActivityName = "Workout"

    /// Fixed for the life of the banner.
    var activity: String
    var startedAt: Date

    init(activity: String?, startedAt: Date) {
        self.activity = activity ?? Self.defaultActivityName
        self.startedAt = startedAt
    }
}
#endif
