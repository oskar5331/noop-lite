import Foundation

/// What the Shortcuts test card shows and when it goes away, plus the wording of its `Probe:` lines.
/// Pure (takes `now` and `calendar`), so the content is tested without ActivityKit; the card itself is
/// started by `TestCardController`.
struct TestCardPlan: Equatable {
    static let title = "Test card"
    static let noAlarmText = "No alarm"
    /// The countdown target: long enough to read on the Lock Screen after the automation fires.
    static let countdownSeconds: TimeInterval = 10 * 60
    /// iOS greys the card out after this; the app ends it on the next foreground or its own timer.
    static let staleAfterSeconds: TimeInterval = 15 * 60
    /// A model younger than this that never reached the foreground was created for this intent run:
    /// a cold background launch takes a few seconds, an app the user had open is minutes or hours old.
    static let freshLaunchWindowSeconds: TimeInterval = 30

    let title: String
    let alarmText: String
    let startedAt: Date
    let countdownTo: Date
    let staleAt: Date

    static func make(nextAlarm: Date?, now: Date, calendar: Calendar) -> TestCardPlan {
        TestCardPlan(title: title, alarmText: alarmText(nextAlarm, calendar: calendar), startedAt: now,
                     countdownTo: now.addingTimeInterval(countdownSeconds),
                     staleAt: now.addingTimeInterval(staleAfterSeconds))
    }

    /// "Alarm 07:00" in the calendar's time zone, or "No alarm" when the daily alarm is off.
    static func alarmText(_ nextAlarm: Date?, calendar: Calendar) -> String {
        guard let nextAlarm else { return noAlarmText }
        let parts = calendar.dateComponents([.hour, .minute], from: nextAlarm)
        return String(format: "Alarm %02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// True once a card requested at `startedAt` is past its stale time and should be taken down.
    static func isExpired(startedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(startedAt) >= staleAfterSeconds
    }

    /// How the process got here, for the `Probe:` entry line. `modelAgeSeconds` is nil when no `AppModel`
    /// existed yet; `everForeground` is whether the app has been on screen in this process.
    static func launchKind(modelAgeSeconds: TimeInterval?, everForeground: Bool) -> String {
        guard let age = modelAgeSeconds else { return "no model yet" }
        if everForeground { return "already running (was in foreground)" }
        return age < freshLaunchWindowSeconds ? "fresh background launch" : "already running (background only)"
    }

    /// The `Probe:` line written when the intent's `perform()` starts.
    static func entryLine(source: String, launchKind: String, modelAgeSeconds: TimeInterval?,
                          appState: String) -> String {
        let age = modelAgeSeconds.map { String(format: "%.1fs", $0) } ?? "none"
        return "Probe: test card \(source): perform entered, launch=\(launchKind), modelAge=\(age), appState=\(appState)"
    }

    static func linkLine(connected: Bool, bonded: Bool) -> String {
        "Probe: test card strap link connected=\(connected ? "yes" : "no") bonded=\(bonded ? "yes" : "no")"
    }
}
