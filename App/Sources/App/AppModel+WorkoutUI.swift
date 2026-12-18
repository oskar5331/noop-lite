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

    /// The workout summary scan covers this many workouts when looking one up by id.
    static let workoutDetailLookupLimit = 1_000
    /// Samples read for one workout: 1 Hz for a day.
    static let workoutDetailSampleLimit = 86_400

    /// One stored workout with its heart rate and marks; nil when it is gone or the read fails (logged).
    func loadWorkoutDetail(id: Int64, now: Date = Date()) async -> WorkoutDetail? {
        guard let store = repo.store else { return nil }
        do {
            let nowSeconds = Int(now.timeIntervalSince1970)
            let summaries = try await store.workoutSummaries(limit: Self.workoutDetailLookupLimit, now: nowSeconds)
            guard let record = summaries.first(where: { $0.record.id == id })?.record else { return nil }
            let samples = try await store.hrSamples(deviceId: record.deviceId, from: record.startedAt,
                                                    to: record.endedAt ?? nowSeconds,
                                                    limit: Self.workoutDetailSampleLimit)
            let marks = try await store.workoutMarks(workoutId: id)
            return WorkoutDetail(record: record, samples: samples, marks: marks)
        } catch {
            live.append(log: Self.stamped("Workout: detail failed: \(error)"))
            return nil
        }
    }
}
