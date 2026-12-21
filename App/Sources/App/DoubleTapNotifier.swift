import Foundation
import UserNotifications

/// Posts the Strap test's "Double-tap received" local notification, so the delay from the strap's tap
/// to a banner on the phone can be read off the lock screen. Local only: no push, no network.
@MainActor
final class DoubleTapNotifier: NSObject, UNUserNotificationCenterDelegate {
    private let center: UNUserNotificationCenter
    private let log: (String) -> Void

    init(center: UNUserNotificationCenter = .current(), log: @escaping (String) -> Void) {
        self.center = center
        self.log = log
        super.init()
        // Set at app start so a notification posted while the app is open still shows a banner.
        center.delegate = self
    }

    /// Asked when the switch turns on, so the system prompt appears where the user is looking.
    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            let line = error.map { "Probe: notification permission failed: \($0)" }
                ?? "Probe: notification permission \(granted ? "granted" : "denied")"
            Task { @MainActor in self?.log(line) }
        }
    }

    /// Adds an immediate notification and calls back with the time the add completed, or nil on failure.
    func post(number: Int, completion: @escaping @MainActor (Date?) -> Void) {
        let content = UNMutableNotificationContent()
        content.title = "Double-tap received"
        content.body = "#\(number)"
        content.sound = .default
        let request = UNNotificationRequest(identifier: "noopLite.doubleTap.\(number)", content: content, trigger: nil)
        center.add(request) { [weak self] error in
            let doneAt = Date()
            Task { @MainActor in
                if let error {
                    self?.log("Probe: Double-tap test #\(number): notification failed: \(error)")
                    completion(nil)
                } else {
                    completion(doneAt)
                }
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
