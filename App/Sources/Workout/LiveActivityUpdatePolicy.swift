import Foundation

/// When the workout Live Activity is pushed to, renewed or considered stale. Pure, so it tests without
/// ActivityKit. iOS rate-limits updates and ends an activity after 8 hours, so pushes are sparse.
enum LiveActivityUpdatePolicy {
    /// Never push twice within this: live HR arrives at about 1 Hz and iOS throttles frequent updates.
    static let minUpdateIntervalSeconds: TimeInterval = 2
    /// After this long without a push iOS marks the content stale and the banner draws "--".
    static let staleAfterSeconds: TimeInterval = 30
    /// An unchanged bpm is re-pushed this long before it would go stale, so a worn strap never shows "--".
    static let refreshMarginSeconds: TimeInterval = 10
    /// iOS ends a Live Activity after 8 hours; start a fresh one a little before (in the foreground).
    static let renewAfterSeconds: TimeInterval = 7.5 * 3600

    static func staleDate(now: Date) -> Date { now.addingTimeInterval(staleAfterSeconds) }

    /// Push when the reading changed, or an unchanged one is near going stale; never faster than the minimum.
    static func shouldPush(lastPushAt: Date?, lastBpm: Int?, bpm: Int?, now: Date) -> Bool {
        guard let lastPushAt else { return true }
        let elapsed = now.timeIntervalSince(lastPushAt)
        guard elapsed >= minUpdateIntervalSeconds else { return false }
        return bpm != lastBpm || elapsed >= staleAfterSeconds - refreshMarginSeconds
    }

    /// The activity (started at `activityCreatedAt`) is close enough to iOS's 8 h limit to replace.
    static func needsRenewal(activityCreatedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(activityCreatedAt) >= renewAfterSeconds
    }
}
