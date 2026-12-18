import Foundation

/// When to remind the wearer that the strap is off the wrist (Oskar, 2026-12-18: default 10 min, never
/// while charging). Pure: the controller feeds it events and turns its answer into one local notification.
struct StrapOffReminderPlan: Equatable {
    enum Action: Equatable {
        case schedule(fireAt: Date)
        case cancel
    }

    /// The delays offered in Settings, in minutes.
    static let delayChoicesMinutes = [5, 10, 15, 30]
    static let defaultDelayMinutes = 10
    /// A reminder whose time has already passed (a missed off event caught up from history) still needs a
    /// trigger in the future: iOS refuses a zero interval.
    static let minimumLeadSeconds: TimeInterval = 5

    /// When the strap left the wrist; nil while worn (or never seen off).
    private(set) var offSince: Date?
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

    /// A wrist event banked by the strap and only seen in a history sync (the live one was missed, for
    /// example while out of range). It only counts if it is newer than what is already known, so an old
    /// event replayed from history cannot undo a newer live one.
    /// Returns whether the event was newer and so taken.
    @discardableResult
    mutating func bankedWrist(on: Bool, at time: Date, lastKnownChange: Date?) -> Bool {
        if let known = lastKnownChange, time <= known { return false }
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
        let due = start.addingTimeInterval(TimeInterval(delayMinutes) * 60)
        return .schedule(fireAt: max(due, now.addingTimeInterval(Self.minimumLeadSeconds)))
    }
}
