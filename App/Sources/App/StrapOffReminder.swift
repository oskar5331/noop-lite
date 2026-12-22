import Foundation

/// Keeps one local notification in step with `StrapOffReminderPlan`: scheduled while the strap is off the
/// wrist (and not charging), removed when it goes back on. iOS delivers it even if the app is suspended or
/// swiped away, which is why it is scheduled ahead rather than posted when the delay runs out.
@MainActor
final class StrapOffReminder {
    static let identifier = "noopLite.reminder.strapOff"
    /// Title states the fact, body the one thing to do (Oskar, 2026-12-18: no title repeated in the body).
    static func title(delayMinutes: Int) -> String { "Strap off for \(delayMinutes) min" }
    static let body = "Put it back on to keep tracking."

    private var plan = StrapOffReminderPlan()
    /// The time of the newest wrist change seen, live or banked, so a replayed older one can't win.
    private var lastKnownChange: Date?
    private var scheduledFor: Date?
    /// The off spell and delay the scheduled (or already delivered) reminder is for. The same spell is
    /// never scheduled again, so an overdue reminder can't repeat on every reconnect or refresh.
    private var scheduledKey: (episodeStart: Date, delayMinutes: Int)?
    /// The newest banked wrist event of the current history sync, applied once the sync completes.
    private var pendingBanked: (on: Bool, at: Date)?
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

    /// Collects a banked wrist event; only the newest of a sync is applied, in `historySyncCompleted`.
    func bankedWrist(on: Bool, at time: Date) {
        if let pending = pendingBanked, pending.at >= time { return }
        pendingBanked = (on, time)
    }

    /// A history sync finished: apply its newest banked wrist event. Returns the wear state it set, so
    /// the caller can bring the live state in line (a later live event then registers as a change).
    @discardableResult
    func historySyncCompleted(now: Date) -> Bool? {
        guard let banked = pendingBanked else { return nil }
        pendingBanked = nil
        guard plan.bankedWrist(on: banked.on, at: banked.at, lastKnownChange: lastKnownChange, now: now) else {
            return nil
        }
        lastKnownChange = banked.at
        log("Reminder: \(banked.on ? "on" : "off")-wrist event caught up from history")
        refresh(now: now)
        return banked.on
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
        case .schedule(let fireAt, let episodeStart):
            if let key = scheduledKey, key.episodeStart == episodeStart, key.delayMinutes == delayMinutes { return }
            center.add(identifier: Self.identifier, title: Self.title(delayMinutes: delayMinutes),
                       body: Self.body, at: fireAt)
            scheduledFor = fireAt
            scheduledKey = (episodeStart, delayMinutes)
            log("Reminder: strap off, scheduled in \(Int(fireAt.timeIntervalSince(now).rounded())) s "
                + "(delay \(delayMinutes) min)")
        case .cancel:
            guard scheduledFor != nil else { return }
            center.remove(identifier: Self.identifier)
            scheduledFor = nil
            scheduledKey = nil
            log("Reminder: strap off cancelled")
        }
    }
}
