import Foundation

/// Keeps one local notification in step with `StrapOffReminderPlan`: scheduled while the strap is off the
/// wrist (and not charging), removed when it goes back on. iOS delivers it even if the app is suspended or
/// swiped away, which is why it is scheduled ahead rather than posted when the delay runs out.
@MainActor
final class StrapOffReminder {
    static let identifier = "noopLite.reminder.strapOff"
    static let title = "Strap is off"

    static func body(delayMinutes: Int) -> String {
        "Off your wrist for \(delayMinutes) min. Put it back on to keep recording."
    }

    private var plan = StrapOffReminderPlan()
    /// The time of the newest wrist change seen, live or banked, so a replayed older one can't win.
    private var lastKnownChange: Date?
    private var scheduledFor: Date?
    private let center: ReminderCenter
    private let settings: () -> (enabled: Bool, delayMinutes: Int)
    private let log: (String) -> Void

    init(center: ReminderCenter, settings: @escaping () -> (enabled: Bool, delayMinutes: Int),
         log: @escaping (String) -> Void) {
        self.center = center
        self.settings = settings
        self.log = log
    }

    var scheduledFireAt: Date? { scheduledFor }

    func wrist(on: Bool, at time: Date) {
        plan.wrist(on: on, at: time)
        lastKnownChange = time
        refresh(now: time)
    }

    func bankedWrist(on: Bool, at time: Date, now: Date) {
        guard plan.bankedWrist(on: on, at: time, lastKnownChange: lastKnownChange) else { return }
        lastKnownChange = time
        log("Reminder: \(on ? "on" : "off")-wrist event caught up from history")
        refresh(now: now)
    }

    func charging(_ value: Bool?, at time: Date) {
        plan.charging(value, at: time)
        refresh(now: time)
    }

    func requestAuthorization() {
        center.requestAuthorization { [log] granted, error in
            let line = error.map { "Reminder: notification permission failed: \($0)" }
                ?? "Reminder: notification permission \(granted ? "granted" : "denied")"
            Task { @MainActor in log(line) }
        }
    }

    /// Re-applies the plan: after any event, and when the Settings switch or delay changes.
    func refresh(now: Date) {
        let (enabled, delayMinutes) = settings()
        switch plan.decide(enabled: enabled, delayMinutes: delayMinutes, now: now) {
        case .schedule(let fireAt):
            guard scheduledFor != fireAt else { return }
            center.add(identifier: Self.identifier, title: Self.title,
                       body: Self.body(delayMinutes: delayMinutes), at: fireAt)
            scheduledFor = fireAt
            log("Reminder: strap off, scheduled in \(Int(fireAt.timeIntervalSince(now).rounded())) s "
                + "(delay \(delayMinutes) min)")
        case .cancel:
            guard scheduledFor != nil else { return }
            center.remove(identifier: Self.identifier)
            scheduledFor = nil
            log("Reminder: strap off cancelled")
        }
    }
}
