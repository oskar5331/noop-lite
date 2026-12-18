import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Starts, feeds and ends the workout Live Activity (Lock Screen and Dynamic Island) while a workout
/// records. iOS only lets an app start an activity in the foreground and ends one after 8 hours, so
/// `ensureRunning` is called when the app comes to the foreground. When ActivityKit is missing (the Linux
/// type-check) every call only logs. Trimmed from upstream `LiveActivityController` (see UPSTREAM.md);
/// pacing lives in `LiveActivityUpdatePolicy`.
@MainActor
final class WorkoutLiveActivityController {
    private let log: (String) -> Void
    private var lastPushAt: Date?
    private var lastBpm: Int?
    /// When the running activity was requested, for the 8 h renewal. Not the workout's start.
    private var activityCreatedAt: Date?
    private var isStarting = false

    init(log: @escaping (String) -> Void) {
        self.log = log
    }

#if canImport(ActivityKit)
    private var activity: Activity<WorkoutActivityAttributes>?
    /// ActivityKit's authorisation only changes in Settings, so one instance serves the whole run.
    private let authInfo = ActivityAuthorizationInfo()

    private var isRunning: Bool {
        guard let activity else { return false }
        return activity.activityState == .active || activity.activityState == .stale
    }

    /// Start (or pick up one the previous run left for this same workout). Foreground only; iOS refuses otherwise.
    func start(activity name: String?, startedAt: Date, bpm: Int?, now: Date = Date()) {
        guard !isStarting else { return }
        guard authInfo.areActivitiesEnabled else {
            log("Workout: live activity not started, Live Activities are off for this app in Settings")
            return
        }
        let attributes = WorkoutActivityAttributes(activity: name, startedAt: startedAt)
        if let adopted = Activity<WorkoutActivityAttributes>.activities.first(where: {
            $0.attributes.startedAt == startedAt && ($0.activityState == .active || $0.activityState == .stale)
        }), !LiveActivityUpdatePolicy.needsRenewal(activityCreatedAt: activityCreatedAt ?? now, now: now) {
            activity = adopted
            activityCreatedAt = activityCreatedAt ?? now
            log("Workout: live activity picked up")
            return
        }
        isStarting = true
        defer { isStarting = false }
        let previous = activity
        do {
            let content = ActivityContent(state: WorkoutActivityAttributes.ContentState(bpm: bpm),
                                          staleDate: LiveActivityUpdatePolicy.staleDate(now: now))
            activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            activityCreatedAt = now
            lastPushAt = now
            lastBpm = bpm
            log("Workout: live activity started")
            if let previous { Task { await previous.end(nil, dismissalPolicy: .immediate) } }
        } catch {
            log("Workout: live activity not started: \(error.localizedDescription)")
        }
    }

    func update(bpm: Int?, now: Date = Date()) {
        guard let activity, isRunning,
              LiveActivityUpdatePolicy.shouldPush(lastPushAt: lastPushAt, lastBpm: lastBpm, bpm: bpm, now: now)
        else { return }
        lastPushAt = now
        lastBpm = bpm
        let content = ActivityContent(state: WorkoutActivityAttributes.ContentState(bpm: bpm),
                                      staleDate: LiveActivityUpdatePolicy.staleDate(now: now))
        Task { await activity.update(content) }
    }

    func end() {
        let all = Activity<WorkoutActivityAttributes>.activities
        reset()
        guard !all.isEmpty else { return }
        log("Workout: live activity ended")
        Task { for each in all { await each.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Foreground during a workout: start a fresh activity if none runs (killed app, iOS ended it, the user
    /// swiped it away) or the running one is near iOS's 8 h limit.
    func ensureRunning(activity name: String?, startedAt: Date, bpm: Int?, now: Date = Date()) {
        let due = activityCreatedAt.map { LiveActivityUpdatePolicy.needsRenewal(activityCreatedAt: $0, now: now) } ?? false
        guard !isRunning || due else { return }
        start(activity: name, startedAt: startedAt, bpm: bpm, now: now)
    }
#else
    func start(activity name: String?, startedAt: Date, bpm: Int?, now: Date = Date()) {
        log("Workout: live activity not started, ActivityKit is unavailable")
    }

    func update(bpm: Int?, now: Date = Date()) {}

    func end() { reset() }

    func ensureRunning(activity name: String?, startedAt: Date, bpm: Int?, now: Date = Date()) {}
#endif

    /// Launch with no workout open: remove an activity a killed run left on the Lock Screen.
    func endLeftovers() {
        end()
    }

    private func reset() {
#if canImport(ActivityKit)
        activity = nil
#endif
        activityCreatedAt = nil
        lastPushAt = nil
        lastBpm = nil
    }
}
