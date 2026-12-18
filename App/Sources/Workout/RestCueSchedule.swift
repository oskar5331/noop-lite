import Foundation

/// The strap cues of one rest countdown: a single buzz at 10, 5, 3 and 2 s left and a triple buzz at
/// 1 s left, then the countdown is over. Pure and Codable so it survives an app restart with its timer.
struct RestCueSchedule: Codable, Equatable {
    struct Cue: Equatable {
        let remainingSeconds: Int
        let pulses: Int
    }

    /// One short buzz: "get ready". Never more than `StrapProbe.maxBuzzLoops` (tested).
    static let warnPulses = 1
    /// Three buzzes at the last second: "go". A x8 buzz once left the strap buzzing continuously.
    static let finalPulses = 3

    /// Most urgent last; `due` relies on that order.
    static let cues: [Cue] = [
        Cue(remainingSeconds: 10, pulses: warnPulses),
        Cue(remainingSeconds: 5, pulses: warnPulses),
        Cue(remainingSeconds: 3, pulses: warnPulses),
        Cue(remainingSeconds: 2, pulses: warnPulses),
        Cue(remainingSeconds: 1, pulses: finalPulses)
    ]

    /// A tick later than this past the countdown's end fires nothing: after an app kill / resume or a
    /// reconnect a stale "go" buzz minutes late would be wrong (2 s covers a slow timer or a busy main thread).
    static let lateCueGraceSeconds: TimeInterval = 2

    /// How many cues (in order) are spent: fired, or skipped because a later one was already due.
    private(set) var spentCount = 0

    /// The cue to buzz now, or nil. A cue is due when `remaining` is at or under its threshold. When
    /// ticks ran late and several are due, only the most urgent fires and the earlier ones are marked
    /// spent, so the strap never buzzes a burst of stale cues. Thresholds at or above the countdown's
    /// length are skipped (a 10 s rest does not buzz "10 s left" the moment it starts).
    mutating func due(remaining: TimeInterval, totalSeconds: TimeInterval) -> Cue? {
        var latest: Int?
        for (index, cue) in Self.cues.enumerated()
        where Double(cue.remainingSeconds) < totalSeconds && remaining <= Double(cue.remainingSeconds) {
            latest = index
        }
        guard let latest, latest >= spentCount else { return nil }
        spentCount = latest + 1
        return Self.cues[latest]
    }
}
