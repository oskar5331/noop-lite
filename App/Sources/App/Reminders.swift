import Foundation
import UserNotifications

/// What a reminder is about; one pending notification per kind.
enum ReminderKind: String, Codable {
    case alarmsCoverage
}

/// Seam over the notification center so `Reminders` tests without UserNotifications.
protocol ReminderCenter {
    func add(identifier: String, title: String, body: String, at date: Date)
    func remove(identifier: String)
    /// Takes an already delivered notification off the lock screen (a "Strap charged" that is no longer true).
    func removeDelivered(identifier: String)
    func requestAuthorization(completion: @escaping (Bool, Error?) -> Void)
    /// True when the user turned notifications off for the app in iOS Settings (Settings → Notifications shows it).
    func notificationsBlocked(completion: @escaping (Bool) -> Void)
}

extension ReminderCenter {
    func removeDelivered(identifier: String) {}
    func notificationsBlocked(completion: @escaping (Bool) -> Void) { completion(false) }
}

/// Generic "open the app" reminders (local notifications, no network). The first user is the alarm list:
/// the strap holds only six alarms, so the phone must be opened before they run out.
final class Reminders {
    static let title = "Open noop-lite"
    static let body = "Your strap needs to sync."
    static let storedKey = "noopLite.reminders"

    private struct Scheduled: Codable, Equatable {
        var fireAt: Date
        var detail: String?
        /// Identifies the coverage this reminder is about; the same text a week later is a new reminder.
        var key: Date?
    }

    private let center: ReminderCenter
    private let defaults: UserDefaults
    private let log: (String) -> Void

    init(center: ReminderCenter, defaults: UserDefaults, log: @escaping (String) -> Void) {
        self.center = center
        self.defaults = defaults
        self.log = log
    }

    static func identifier(for kind: ReminderKind) -> String { "noopLite.reminder.\(kind.rawValue)" }

    static func bodyText(detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return body }
        return body + "\n" + detail
    }

    func requestAuthorization() {
        center.requestAuthorization { [log] granted, error in
            let line = error.map { "Reminders: notification permission failed: \($0)" }
                ?? "Reminders: notification permission \(granted ? "granted" : "denied")"
            Task { @MainActor in log(line) }
        }
    }

    /// Replaces any pending reminder of this kind. A reminder with the same `key` that already fired is not
    /// raised again: refreshes run every sync and would otherwise repeat it. A new key (e.g. the coverage end a
    /// week later) is a new reminder even when its text is identical.
    func schedule(kind: ReminderKind, at date: Date, detail: String?, key: Date, now: Date) {
        var all = stored()
        let next = Scheduled(fireAt: date, detail: detail, key: key)
        if let previous = all[kind.rawValue], previous.key == key,
           previous.fireAt == date || previous.fireAt <= now { return }
        let id = Self.identifier(for: kind)
        center.remove(identifier: id)
        center.add(identifier: id, title: Self.title, body: Self.bodyText(detail: detail), at: date)
        all[kind.rawValue] = next
        save(all)
        log("Reminders: \(kind.rawValue) set for \(AppModel.logTimeFormatter.string(from: date))")
    }

    func cancel(kind: ReminderKind) {
        var all = stored()
        guard all.removeValue(forKey: kind.rawValue) != nil else { return }
        center.remove(identifier: Self.identifier(for: kind))
        save(all)
        log("Reminders: \(kind.rawValue) cancelled")
    }

    private func stored() -> [String: Scheduled] {
        guard let data = defaults.data(forKey: Self.storedKey) else { return [:] }
        do {
            return try JSONDecoder().decode([String: Scheduled].self, from: data)
        } catch {
            log("Reminders: saved reminders are corrupt, starting empty: \(error)")
            return [:]
        }
    }

    private func save(_ all: [String: Scheduled]) {
        do {
            defaults.set(try JSONEncoder().encode(all), forKey: Self.storedKey)
        } catch {
            log("Reminders: could not save reminders: \(error)")
        }
    }
}

/// The real center. A date at or before now cannot trigger a calendar notification, so it fires after a short delay.
struct SystemReminderCenter: ReminderCenter {
    /// Called on the main actor: the completion handler below arrives on a system queue.
    let log: (String) -> Void

    /// UNCalendarNotificationTrigger never fires for a past date; this is the smallest delay the system accepts.
    static let minimumLeadSeconds: TimeInterval = 5

    func add(identifier: String, title: String, body: String, at date: Date) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger: UNNotificationTrigger
        if date.timeIntervalSinceNow < Self.minimumLeadSeconds {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: Self.minimumLeadSeconds, repeats: false)
        } else {
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content,
                                                                     trigger: trigger)) { error in
            if let error { Task { @MainActor in log("Reminders: add failed: \(error)") } }
        }
    }

    func remove(identifier: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    func removeDelivered(identifier: String) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    func requestAuthorization(completion: @escaping (Bool, Error?) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound], completionHandler: completion)
    }

    func notificationsBlocked(completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            completion(settings.authorizationStatus == .denied)
        }
    }
}
