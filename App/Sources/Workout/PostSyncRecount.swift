import Foundation

/// A workout whose HR facts are re-read once the history sync requested at End has completed. Pure.
struct PostSyncRecount: Equatable {
    /// Give up waiting after this long (10 min): the strap was out of range or the sync failed.
    static let timeoutSeconds: TimeInterval = 600

    let workoutId: Int64
    let startedAt: Int
    let endedAt: Int
    let requestedAt: Date
    /// Syncs that must complete before the re-count: 2 when a sync was already running at End, because
    /// that one may have begun before the workout's last samples were on the strap.
    let requiredCompletions: Int
    private(set) var completionsSeen = 0

    static func completions(syncInProgress: Bool) -> Int { syncInProgress ? 2 : 1 }

    /// Counts one completed sync; true when the re-count is due now.
    mutating func recordCompletion() -> Bool {
        completionsSeen += 1
        return completionsSeen >= requiredCompletions
    }

    func isExpired(now: Date) -> Bool {
        now.timeIntervalSince(requestedAt) >= Self.timeoutSeconds
    }
}
