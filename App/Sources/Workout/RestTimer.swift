import Foundation

/// Countdown between sets. A mark restarts it; the strap buzz fires once per countdown.
/// Pure: the caller passes the clock in.
struct RestTimer: Equatable, Codable {
    private(set) var startedAt: Date?
    private(set) var seconds: TimeInterval = 0
    private(set) var dueConsumed = false

    /// Starts, or restarts after a new mark, and re-arms the one-shot buzz.
    mutating func start(at date: Date, seconds: Int) {
        startedAt = date
        self.seconds = TimeInterval(seconds)
        dueConsumed = false
    }

    mutating func stop() {
        startedAt = nil
        dueConsumed = false
    }

    /// Time left, never negative; nil when not running.
    func remaining(now: Date) -> TimeInterval? {
        guard let startedAt else { return nil }
        return max(0, seconds - now.timeIntervalSince(startedAt))
    }

    func isDue(now: Date) -> Bool {
        guard let left = remaining(now: now) else { return false }
        return left <= 0
    }

    /// True exactly once per countdown, the first time it is asked after the countdown reaches zero.
    mutating func consumeDue(now: Date) -> Bool {
        guard isDue(now: now), !dueConsumed else { return false }
        dueConsumed = true
        return true
    }
}
