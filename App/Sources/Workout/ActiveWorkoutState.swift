import Foundation

/// UI state that must survive an app kill so the same workout resumes. The store's `openWorkout()` is
/// the source of truth for whether a workout is open; this only adds what the store does not hold.
/// No HR samples here: they stay in the store.
/// Encode/decode approach copied from upstream `ActiveWorkoutPersistence` (see UPSTREAM.md).
struct ActiveWorkoutState: Codable, Equatable {
    var workoutId: Int64
    var startedAt: Date
    var activity: String?
    var placement: WorkoutPlacement
    var restTimer: RestTimer
    /// The setup the workout runs with (double-tap marks, rest timer, buzzes). Nil in a snapshot written
    /// before this field existed; the recorder then falls back to the remembered setup.
    var setup: WorkoutSetup?

    static let defaultsKey = "noopLite.workout.active"

    /// Nil only if encoding fails, which is not expected for this all-value shape.
    func encoded() -> Data? {
        try? JSONEncoder().encode(self) // swiftlint:disable:this unexplained_try_optional - reason: all-value Codable; nil means "nothing to persist", and the store still knows the open workout
    }

    /// Nil for missing, empty or corrupt data, or an implausible id, so a bad write reads as "no snapshot".
    static func decode(_ data: Data?) -> ActiveWorkoutState? {
        guard let data, !data.isEmpty,
              let state = try? JSONDecoder().decode(ActiveWorkoutState.self, from: data), // swiftlint:disable:this unexplained_try_optional - reason: a corrupt snapshot is treated as absent; the store's open workout still resumes
              state.workoutId > 0 else { return nil }
        return state
    }

    func store(in defaults: UserDefaults) {
        guard let data = encoded() else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    static func load(from defaults: UserDefaults) -> ActiveWorkoutState? {
        decode(defaults.data(forKey: defaultsKey))
    }

    static func clear(from defaults: UserDefaults) {
        defaults.removeObject(forKey: defaultsKey)
    }
}
