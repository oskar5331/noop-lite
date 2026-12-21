import Foundation

/// Text the workout screens show, as pure functions of their inputs: `now` and the calendar come in as
/// parameters so tests never read the clock or the device time zone.
enum WorkoutText {
    /// Fixed so month and weekday names do not depend on the phone's language (the app is English only).
    private static let locale = Locale(identifier: "en_US_POSIX")

    /// "m:ss", or "h:mm:ss" from one hour. Negative input reads as zero.
    static func duration(seconds: Int) -> String {
        let total = max(seconds, 0)
        let hours = total / 3_600
        let minutes = total % 3_600 / 60
        let secs = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// Time since `start` in whole seconds, so a ticking label never shows a fraction or runs backwards.
    static func elapsed(since start: Date, now: Date) -> String {
        duration(seconds: Int(max(now.timeIntervalSince(start), 0)))
    }

    /// Rest countdown, rounded up so it reads 0:01 until the moment it is done.
    /// The recording screen's line under the activity: what the rest timer is set to, or nil when it is off.
    static func restSetting(_ setup: WorkoutSetup?) -> String? {
        guard let setup, setup.restTimerOn, let seconds = setup.restSeconds else { return nil }
        return "Rest \(duration(seconds: seconds)) after each mark"
    }

    static func restCountdown(_ remaining: TimeInterval) -> String {
        duration(seconds: Int(max(remaining, 0).rounded(.up)))
    }

    /// "Today 18:02" for today, else "Tue 15 Dec".
    static func dateLabel(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return "Today " + format(date, "HH:mm", calendar)
        }
        return format(date, "EEE d MMM", calendar)
    }

    /// "DECEMBER", with the year when it is not the current one ("DECEMBER 2025").
    static func monthTitle(_ date: Date, now: Date, calendar: Calendar) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return format(date, sameYear ? "LLLL" : "LLLL yyyy", calendar).uppercased()
    }

    /// "Today 18:02 · 30:40 · avg 147 · max 177". The heart rate parts are left out without samples.
    static func summaryLine(startedAt: Int, endedAt: Int?, avgBpm: Double?, maxBpm: Int?,
                            now: Date, calendar: Calendar) -> String {
        let start = Date(timeIntervalSince1970: TimeInterval(startedAt))
        let end = endedAt ?? Int(now.timeIntervalSince1970)
        var parts = [dateLabel(start, now: now, calendar: calendar), duration(seconds: end - startedAt)]
        if let avgBpm { parts.append("avg \(Int(avgBpm.rounded()))") }
        if let maxBpm { parts.append("max \(maxBpm)") }
        return parts.joined(separator: " · ")
    }

    struct MonthGroup<Item> {
        let title: String
        let items: [Item]
    }

    /// Consecutive items in the same month share a group, so a newest-first list stays in order.
    static func groupedByMonth<Item>(_ items: [Item], date: (Item) -> Date, now: Date,
                                     calendar: Calendar) -> [MonthGroup<Item>] {
        var groups: [MonthGroup<Item>] = []
        var lastMonth: DateComponents?
        for item in items {
            let when = date(item)
            let month = calendar.dateComponents([.year, .month], from: when)
            if month == lastMonth, let last = groups.popLast() {
                groups.append(MonthGroup(title: last.title, items: last.items + [item]))
            } else {
                groups.append(MonthGroup(title: monthTitle(when, now: now, calendar: calendar), items: [item]))
                lastMonth = month
            }
        }
        return groups
    }

    // MARK: - Rest time choices

    /// Every rest time the picker offers, within `WorkoutSetup`'s bounds and step.
    static let restChoices: [Int] = Array(stride(from: WorkoutSetup.restMinSeconds,
                                                 through: WorkoutSetup.restMaxSeconds,
                                                 by: WorkoutSetup.restStepSeconds))

    /// Where the picker starts when no rest time has been set.
    static let defaultRestSeconds = 60

    /// The choice nearest `seconds`, so a stored value off the step still lands on the wheel.
    static func nearestRestChoice(_ seconds: Int?) -> Int {
        let target = WorkoutSetup.clampedRestSeconds(seconds ?? defaultRestSeconds)
        return restChoices.min { abs($0 - target) < abs($1 - target) } ?? defaultRestSeconds
    }

    private static func format(_ date: Date, _ pattern: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

/// The part of the Live HR session buffer that belongs to one workout.
enum WorkoutHRWindow {
    /// Samples from `start` on. A gap marker (bpm nil) before `start` is dropped with the rest, so the
    /// graph never starts with a stray break.
    static func samples(_ session: [SessionHR.Sample], since start: Date) -> [SessionHR.Sample] {
        session.filter { $0.at >= start }
    }
}
