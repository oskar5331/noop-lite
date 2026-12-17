import Foundation
import WhoopStore

/// What the workout screens ask of the model, so the views hold no store or defaults plumbing.
extension AppModel {
    /// How many past workouts the Workouts page lists.
    static let workoutListLimit = 100

    enum WorkoutLaunch: Equatable {
        case recording
        /// The remembered setup cannot start as it is (rest timer on, no time set).
        case needsSetup
        case failed
        /// A workout was already recording; nothing was started.
        case alreadyRecording
    }

    /// Quick start: the remembered setup, no activity. Never starts a setup that `canStart` refuses.
    func quickStartWorkout() async -> WorkoutLaunch {
        guard workout.active == nil else { return .alreadyRecording }
        let setup = WorkoutSetup.quickStart(UserDefaults.standard)
        guard setup.canStart else { return .needsSetup }
        return await startWorkout(setup: setup, activity: nil)
    }

    func startWorkout(setup: WorkoutSetup, activity: String?) async -> WorkoutLaunch {
        guard workout.active == nil else { return .alreadyRecording }
        await workout.start(setup: setup, activity: activity, now: Date())
        return workout.active == nil ? .failed : .recording
    }

    /// Newest first; empty before the store opens or when the read fails (the failure is logged).
    func loadWorkoutSummaries(now: Date = Date()) async -> [WorkoutSummary] {
        guard let store = repo.store else { return [] }
        do {
            return try await store.workoutSummaries(limit: Self.workoutListLimit, now: Int(now.timeIntervalSince1970))
        } catch {
            live.append(log: Self.stamped("Workout: list failed: \(error)"))
            return []
        }
    }
}
