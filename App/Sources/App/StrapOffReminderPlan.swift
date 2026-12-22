import Foundation

/// When to remind the wearer that the strap is off the wrist (Oskar, 2026-12-18: default 10 min, never
/// while charging). Pure: the controller feeds it events and turns its answer into one local notification.
struct StrapOffReminderPlan: Equatable {
    enum Action: Equatable {
        /// `episodeStart` names this off spell, so the same reminder is never scheduled twice.
        case schedule(fireAt: Date, episodeStart: Date)
        case cancel
    }

    /// The delays offered in Settings, in minutes.
    static let delayChoicesMinutes = [5, 10, 15, 30]
    static let defaultDelayMinutes = 10
    static let secondsPerMinute: TimeInterval = 60
    /// A reminder whose time has already passed (a missed off event caught up from history) still needs a
    /// trigger in the future: iOS refuses a zero interval.
    static let minimumLeadSeconds: TimeInterval = 5
    /// Banked wrist events older than this are ignored: a first sync can replay hours of old on/off pairs,
    /// and a stale "off" must not remind about a strap that has been worn since.
    static let bankedMaxAgeSeconds: TimeInterval = 2 * 60 * 60

    /// When the strap left the wrist; nil while worn (or never seen off).
    private(set) var offSince: Date?
    /// Stays at its last known value across a disconnect (nil readings are ignored), so a strap lifted
    /// off the charger while out of range is not reminded about until the next charging reading.
    private(set) var charging = false
    /// When charging last stopped: a strap lifted off the charger and left on the desk is reminded about
    /// from that moment, not from when it was first taken off to charge.
    private(set) var chargingEndedAt: Date?

    /// A live WRIST_ON / WRIST_OFF, arriving as it happens.
    mutating func wrist(on: Bool, at time: Date) {
        if on {
            offSince = nil
        } else if offSince == nil {
            offSince = time
        }
    }

    /// The newest wrist event a history sync delivered (the live one was missed, for example while out of
    /// range). It only counts if it is newer than what is already known and recent enough, so an old event
    /// replayed from history cannot undo a newer live one. Returns whether it was taken.
    @discardableResult
    mutating func bankedWrist(on: Bool, at time: Date, lastKnownChange: Date?, now: Date) -> Bool {
        if let known = lastKnownChange, time <= known { return false }
        if now.timeIntervalSince(time) > Self.bankedMaxAgeSeconds { return false }
        if on {
            offSince = nil
        } else {
            offSince = time
        }
        return true
    }

    /// The strap's charging flag. nil (unknown, e.g. after a disconnect) changes nothing.
    mutating func charging(_ value: Bool?, at time: Date) {
        guard let value else { return }
        if charging && !value { chargingEndedAt = time }
        charging = value
    }

    func decide(enabled: Bool, delayMinutes: Int, now: Date) -> Action {
        guard enabled, !charging, let offSince else { return .cancel }
        let start = max(offSince, chargingEndedAt ?? offSince)
        let due = start.addingTimeInterval(TimeInterval(delayMinutes) * Self.secondsPerMinute)
        return .schedule(fireAt: max(due, now.addingTimeInterval(Self.minimumLeadSeconds)), episodeStart: start)
    }
}
