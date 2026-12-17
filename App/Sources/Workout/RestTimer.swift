import Foundation

/// Countdown between sets. A mark restarts it; the strap buzz fires once per countdown.
/// Pure: the caller passes the clock in.
struct RestTimer: Equatable, Codable {
    private(set) var startedAt: Date?
    private(set) var seconds: TimeInterval = 0
    private(set) var dueConsumed = false
    /// Which countdown cues have fired; reset by every start.
    private(set) var cueSchedule = RestCueSchedule()

    init() {}

    /// Snapshots saved before the cue schedule existed have no `cueSchedule`: they decode with a fresh one.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        seconds = try container.decodeIfPresent(TimeInterval.self, forKey: .seconds) ?? 0
        dueConsumed = try container.decodeIfPresent(Bool.self, forKey: .dueConsumed) ?? false
        cueSchedule = try container.decodeIfPresent(RestCueSchedule.self, forKey: .cueSchedule) ?? RestCueSchedule()
    }

    /// Starts, or restarts after a new mark, and re-arms the one-shot buzz.
    mutating func start(at date: Date, seconds: Int) {
        startedAt = date
        self.seconds = TimeInterval(seconds)
        dueConsumed = false
        cueSchedule = RestCueSchedule()
    }

    mutating func stop() {
        startedAt = nil
        dueConsumed = false
        cueSchedule = RestCueSchedule()
    }

    /// The strap cue due now (see `RestCueSchedule`); nil when idle or nothing new is due.
    mutating func nextCue(now: Date) -> RestCueSchedule.Cue? {
        guard let startedAt, let left = remaining(now: now) else { return nil }
        let pastEnd = now.timeIntervalSince(startedAt) - seconds
        guard pastEnd <= RestCueSchedule.lateCueGraceSeconds else { return nil }
        return cueSchedule.due(remaining: left, totalSeconds: seconds)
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
