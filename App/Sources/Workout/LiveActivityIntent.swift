import Foundation

/// What the workout Live Activity should do, decided from workout ids only. A Combine `@Published`
/// publisher fires in `willSet`, so a sink that re-reads `workout.active` sees the OLD value (the activity
/// then started at End and ended at Start). The sink passes the value it was given into this reducer.
enum LiveActivityIntent: Equatable {
    case none
    case start
    case end
    /// Foreground: restart an activity iOS ended, only while a workout is open.
    case ensureRunning

    /// The recorder's open workout changed from `previousId` to `newId` (nil = none open).
    static func onWorkoutChange(previousId: Int64?, newId: Int64?) -> LiveActivityIntent {
        guard previousId != newId else { return .none }
        return newId == nil ? .end : .start
    }

    /// The app came to the foreground with `workoutId` open (nil = none): never restarts after End.
    static func onForeground(workoutId: Int64?) -> LiveActivityIntent {
        workoutId == nil ? .none : .ensureRunning
    }
}
