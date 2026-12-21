import Foundation

/// Lets the recorder's clock tick run at most once per `minIntervalSeconds`, however many strap frames
/// arrive (a history offload delivers hundreds a second). Pure: the caller passes the clock in.
struct WorkoutTickThrottle: Equatable {
    /// Rest cues are 1 s apart at the closest, so a 5 Hz clock is plenty and costs next to nothing.
    static let minIntervalSeconds: TimeInterval = 0.2
    /// The foreground timer's period: finer than the cue spacing, coarser than frame rate.
    static let timerIntervalSeconds: TimeInterval = 0.25

    private var lastRunAt: Date?

    /// True when the tick should run now; records it.
    mutating func shouldRun(now: Date) -> Bool {
        if let lastRunAt, now.timeIntervalSince(lastRunAt) < Self.minIntervalSeconds,
           now >= lastRunAt { return false }
        lastRunAt = now
        return true
    }
}
