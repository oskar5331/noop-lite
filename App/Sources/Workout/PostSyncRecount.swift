import Foundation

/// A workout whose HR facts are re-read once the history sync requested at End has completed. Pure.
struct PostSyncRecount: Equatable {
    /// Give up waiting after this long (10 min): the strap was out of range or the sync failed.
    static let timeoutSeconds: TimeInterval = 600

    let workoutId: Int64
    let startedAt: Int
    let endedAt: Int
    let requestedAt: Date

    func isExpired(now: Date) -> Bool {
        now.timeIntervalSince(requestedAt) >= Self.timeoutSeconds
    }
}
