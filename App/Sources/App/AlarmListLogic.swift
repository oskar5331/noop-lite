import Foundation
import WhoopProtocol

// Pure logic behind the Alarm screens (hero lines, row text, confirm and toast wording, swipe actions,
// the "Alarms not set" reason, the hero time transition, the edit draft). No SwiftUI, no BLE:
// unit-tested in AppTests/AlarmListLogicTests. Everything time-dependent takes `now` and `calendar`.

// MARK: - Timings

enum AlarmListTiming {
    /// How long the undo toast stays after a skip, turn-off or delete.
    static let toastSeconds: TimeInterval = 5
    /// How long a row stays highlighted after a tap on the hero time.
    static let highlightSeconds: TimeInterval = 1.8
    /// Length of the hero time transition.
    static let heroTransitionSeconds: Double = 0.45
    /// Alarms further out than this many days show a date instead of a weekday.
    static let weekdayWindowDays = 7
}

// MARK: - Wording

enum AlarmListText {
    private static let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let shortNameLength = 3

    /// "Today", "Tomorrow", a weekday within 7 days, else a date ("Mon 22 Dec").
    static func dayWord(of fire: Date, now: Date, calendar: Calendar) -> String {
        let days = dayDistance(from: now, to: fire, calendar: calendar)
        switch days {
        case ..<1: return "Today"
        case 1: return "Tomorrow"
        case 2..<AlarmListTiming.weekdayWindowDays: return AlarmDays.name(calendar.component(.weekday, from: fire))
        default: return dateWord(of: fire, calendar: calendar)
        }
    }

    /// "Mon 22 Dec", the date the Skip switch names.
    static func dateWord(of fire: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.weekday, .day, .month], from: fire)
        let weekday = String(AlarmDays.name(parts.weekday ?? 1).prefix(shortNameLength))
        let month = monthNames[((parts.month ?? 1) - 1) % monthNames.count]
        return "\(weekday) \(parts.day ?? 1) \(month)"
    }

    /// Calendar days from `now` to `fire`, by local midnight.
    static func dayDistance(from now: Date, to fire: Date, calendar: Calendar) -> Int {
        let start = calendar.startOfDay(for: now), end = calendar.startOfDay(for: fire)
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    /// Hero countdown line: "in 9 h 12 min".
    static func heroCountdown(fire: Date, now: Date) -> String {
        AlarmText.countdown(from: now, to: fire)
    }

    /// "Daily", "Weekdays", "Weekends" or "Tue, Thu"; a one-off says when it rings, or nothing once it won't
    /// (the owner wants no "Once" label).
    static func days(of alarm: StrapAlarm, next: Date?, now: Date, calendar: Calendar) -> String {
        if alarm.isOneOff {
            guard let next else { return "" }
            return dayWord(of: next, now: now, calendar: calendar)
        }
        let set = alarm.weekdays
        if set == AlarmDays.all { return "Daily" }
        if set == Set([2, 3, 4, 5, 6]) { return "Weekdays" }
        if set == Set([7, 1]) { return "Weekends" }
        return AlarmDays.displayOrder.filter { set.contains($0) }
            .map { String(AlarmDays.name($0).prefix(shortNameLength)) }.joined(separator: ", ")
    }

    /// "Work · Weekdays"; just the days when there is no label.
    static func subtitle(of alarm: StrapAlarm, next: Date?, now: Date, calendar: Calendar) -> String {
        let daysText = days(of: alarm, next: next, now: now, calendar: calendar)
        let label = alarm.label.trimmingCharacters(in: .whitespaces)
        return [label, daysText].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The amber pill beside a skipped alarm's time: "Skips tomorrow", "Skips Tue".
    static func skipPill(skipped: Date, now: Date, calendar: Calendar) -> String {
        let days = dayDistance(from: now, to: skipped, calendar: calendar)
        switch days {
        case ..<1: return "Skips today"
        case 1: return "Skips tomorrow"
        case 2..<AlarmListTiming.weekdayWindowDays:
            return "Skips " + String(AlarmDays.name(calendar.component(.weekday, from: skipped)).prefix(shortNameLength))
        default: return "Skips " + dateWord(of: skipped, calendar: calendar)
        }
    }

    /// Lower-case day word for use inside a sentence ("tomorrow", "Tuesday").
    private static func inline(_ word: String) -> String {
        word == "Today" || word == "Tomorrow" ? word.lowercased() : word
    }

    // MARK: Ringing

    /// "06:45" of the instant the strap fired.
    static func ringingTime(fire: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: fire)
        return AlarmText.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }

    /// The labels of the alarms that share the ring, or "Alarm" when none has one.
    static func ringingLabel(_ labels: [String]) -> String {
        let named = labels.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return named.isEmpty ? "Alarm" : named.joined(separator: " · ")
    }

    // MARK: Confirm and toast

    /// "Skip 06:45 tomorrow?"
    static func skipTitle(minutes: Int, fire: Date, now: Date, calendar: Calendar) -> String {
        "Skip \(skipPhrase(minutes: minutes, fire: fire, now: now, calendar: calendar))?"
    }

    /// "Skipped 06:45 tomorrow"
    static func skippedToast(minutes: Int, fire: Date, now: Date, calendar: Calendar) -> String {
        "Skipped \(skipPhrase(minutes: minutes, fire: fire, now: now, calendar: calendar))"
    }

    private static func skipPhrase(minutes: Int, fire: Date, now: Date, calendar: Calendar) -> String {
        "\(AlarmText.clock(minutes)) \(inline(dayWord(of: fire, now: now, calendar: calendar)))"
    }

    static func turnOffTitle(minutes: Int) -> String { "Turn off \(AlarmText.clock(minutes)) alarm?" }
    static func turnedOffToast(minutes: Int) -> String { "\(AlarmText.clock(minutes)) alarm off" }
    static func deletedToast(minutes: Int) -> String { "\(AlarmText.clock(minutes)) alarm deleted" }
}

// MARK: - Confirm and swipe

/// What the bottom confirmation sheet is about.
/// It carries every alarm of the occurrence it was opened for (the hero merges alarms that ring together).
/// `.skip` skips the repeating ones and turns off the one-offs; `.turnOff` turns them all off.
enum AlarmConfirm: Equatable, Identifiable {
    case skip([UUID])
    case turnOff([UUID])

    var id: String {
        switch self {
        case .skip(let ids): return "skip-" + ids.map(\.uuidString).joined(separator: ",")
        case .turnOff(let ids): return "off-" + ids.map(\.uuidString).joined(separator: ",")
        }
    }

    var alarmIds: [UUID] {
        switch self {
        case .skip(let ids), .turnOff(let ids): return ids
        }
    }

    var actionTitle: String {
        switch self {
        case .skip: return "Skip"
        case .turnOff: return "Turn off"
        }
    }

    /// The question; a skip without an upcoming ring to name falls back to the bare time.
    func title(alarm: StrapAlarm, now: Date, calendar: Calendar) -> String {
        switch self {
        case .turnOff:
            return AlarmListText.turnOffTitle(minutes: alarm.minutes)
        case .skip:
            guard let fire = AlarmPlanner.nextOccurrence(of: alarm, after: now, calendar: calendar) else {
                return "Skip \(AlarmText.clock(alarm.minutes))?"
            }
            return AlarmListText.skipTitle(minutes: alarm.minutes, fire: fire, now: now, calendar: calendar)
        }
    }
}

enum AlarmSwipeAction: Equatable {
    case skipNext, undoSkip, delete
}

enum AlarmSwipe {
    /// Trailing swipe actions: a one-off or a disabled alarm can only be deleted; Undo skip shows only while the
    /// skipped ring is still ahead.
    static func actions(for alarm: StrapAlarm, now: Date) -> [AlarmSwipeAction] {
        if alarm.isOneOff || !alarm.enabled { return [.delete] }
        return [skippedRing(of: alarm, now: now) == nil ? .skipNext : .undoSkip, .delete]
    }

    /// The pill and amber switch show only while the skipped ring is still ahead.
    static func skippedRing(of alarm: StrapAlarm, now: Date) -> Date? {
        guard !alarm.isOneOff, let skipped = alarm.skippedOccurrence, skipped > now else { return nil }
        return skipped
    }
}

/// Rules for the one skipped ring a repeating alarm can hold.
enum AlarmSkip {
    /// The skip if it is still one of the alarm's upcoming rings (within the planner's lookahead), else nil.
    /// A skip names one instant, so after a retime it may point at a time the new schedule never rings; keeping
    /// it would hide nothing and show a pill for a ring that does not exist. Switched-off alarms are judged as if
    /// on, since saving switches them on.
    static func standing(of alarm: StrapAlarm, now: Date, calendar: Calendar) -> Date? {
        guard !alarm.isOneOff, let skipped = alarm.skippedOccurrence, skipped > now else { return nil }
        var open = alarm
        open.enabled = true
        open.skippedOccurrence = nil
        let rings = AlarmPlanner.occurrences(of: [open], after: now, limit: AlarmPlanner.lookaheadDays + 2,
                                             calendar: calendar)
        let skippedMinute = Int((skipped.timeIntervalSince1970 / secondsPerMinute).rounded(.down))
        let isRing = rings.contains {
            Int(($0.fireAt.timeIntervalSince1970 / secondsPerMinute).rounded(.down)) == skippedMinute
        }
        return isRing ? skipped : nil
    }

    /// Skips the alarm's next ring in place. False for a one-off, an alarm that already holds a skip still ahead,
    /// or one with no ring to skip.
    static func skipNext(_ alarm: inout StrapAlarm, now: Date, calendar: Calendar) -> Bool {
        guard !alarm.isOneOff, AlarmSwipe.skippedRing(of: alarm, now: now) == nil,
              let next = AlarmPlanner.nextOccurrence(of: alarm, after: now, calendar: calendar) else { return false }
        alarm.skippedOccurrence = next
        return true
    }

    private static let secondsPerMinute: TimeInterval = 60
}

/// The undo toast: its text and what to put back. Only the alarms the action touched are restored, so edits
/// made meanwhile to other alarms survive the undo.
struct AlarmToastContent: Equatable, Identifiable {
    let id = UUID()
    let text: String
    /// Old values of the alarms the action changed (or the deleted alarm).
    let previous: [StrapAlarm]
    /// Where a deleted alarm sat in the list; nil for a skip or turn-off.
    let deletedIndex: Int?

    init(text: String, previous: [StrapAlarm], deletedIndex: Int? = nil) {
        self.text = text
        self.previous = previous
        self.deletedIndex = deletedIndex
    }
}

enum AlarmUndo {
    /// Puts `previous` back by id: an alarm still in the list gets its old value, a missing one (deleted) is
    /// reinserted at `deletedIndex`, clamped to the list.
    static func apply(_ previous: [StrapAlarm], deletedIndex: Int?, to alarms: [StrapAlarm]) -> [StrapAlarm] {
        var result = alarms
        for old in previous {
            if let index = result.firstIndex(where: { $0.id == old.id }) {
                result[index] = old
            } else {
                result.insert(old, at: min(max(deletedIndex ?? result.count, 0), result.count))
            }
        }
        return result
    }
}

// MARK: - Alarms not set

enum AlarmNotSetReason: Equatable {
    case strapNotConnected, bluetoothOff, bluetoothNotAllowed, notWrittenYet, notConfirmed

    private static let offMarker = "Bluetooth is off"
    private static let deniedMarker = "allowed to use Bluetooth"

    /// BLEManager reports the radio state only as a `lastSyncError` message, so the reason is read from it.
    /// A connected strap that still lacks the list was not written to yet: retrying is the only useful action.
    /// `writeFailed`: the strap did not confirm the last writes. Without a link, the link is what to fix first.
    static func choose(lastSyncError: String?, connected: Bool, writeFailed: Bool = false) -> AlarmNotSetReason {
        if connected { return writeFailed ? .notConfirmed : .notWrittenYet }
        guard let message = lastSyncError else { return .strapNotConnected }
        if message.contains(deniedMarker) { return .bluetoothNotAllowed }
        if message.contains(offMarker) { return .bluetoothOff }
        return .strapNotConnected
    }

    var text: String {
        switch self {
        case .strapNotConnected: return "Strap not connected"
        case .bluetoothOff: return "Bluetooth is off"
        case .bluetoothNotAllowed: return "Bluetooth not allowed"
        case .notWrittenYet: return "Not written to the strap yet"
        case .notConfirmed: return "Not confirmed by the strap"
        }
    }

    /// Reconnect cannot help; iOS Settings can.
    var opensSettings: Bool { self == .bluetoothOff || self == .bluetoothNotAllowed }

    /// The card's button.
    var actionTitle: String {
        switch self {
        case .notWrittenYet, .notConfirmed: return "Retry"
        case .strapNotConnected: return "Reconnect"
        case .bluetoothOff, .bluetoothNotAllowed: return "Open Settings"
        }
    }
}

// MARK: - Hero transition

/// How the hero time changes when the next alarm changes. Five looks, one picked at random.
enum AlarmHeroTransition: CaseIterable, Equatable {
    case slideUp, blurCrossfade, digitRoll, flip, zoom

    /// A random look other than `previous` (so two changes in a row never repeat); `generator` is injected for tests.
    static func random<G: RandomNumberGenerator>(avoiding previous: AlarmHeroTransition?,
                                                 using generator: inout G) -> AlarmHeroTransition {
        let choices = allCases.filter { $0 != previous }
        return choices.randomElement(using: &generator) ?? .slideUp
    }
}

// MARK: - Edit draft

/// The edit sheet's working copy of one alarm.
struct AlarmDraft: Equatable {
    var id: UUID
    var minutes: Int
    var weekdays: Set<Int>
    var label: String
    var crescendo: Bool
    var enabled: Bool
    var skipNext: Bool
    private let heldSkip: Date?
    private let originalMinutes: Int?
    private let originalWeekdays: Set<Int>?

    /// A new alarm starts at 07:00, one-off, enabled.
    static let defaultMinutes = 7 * 60

    /// `now` decides whether a held skip is still ahead: a past skip starts the Skip switch off, so a
    /// label-only edit can't skip the next ring by accident.
    init(_ alarm: StrapAlarm?, now: Date) {
        id = alarm?.id ?? UUID()
        minutes = alarm?.minutes ?? Self.defaultMinutes
        weekdays = alarm?.weekdays ?? []
        label = alarm?.label ?? ""
        crescendo = alarm?.crescendo ?? false
        enabled = alarm?.enabled ?? true
        skipNext = alarm?.skippedOccurrence.map { $0 > now } ?? false
        heldSkip = alarm?.skippedOccurrence
        originalMinutes = alarm?.minutes
        originalWeekdays = alarm?.weekdays
    }

    /// The held skip names one instant, so it only stands while the time and days are the original ones and
    /// the instant is still ahead.
    private func validHeldSkip(now: Date) -> Date? {
        guard minutes == originalMinutes, weekdays == originalWeekdays, let heldSkip, heldSkip > now else { return nil }
        return heldSkip
    }

    var isOneOff: Bool { weekdays.isEmpty }

    /// Flip one day; unlike `AlarmDays.toggled` the set may become empty (a one-off).
    mutating func toggleDay(_ day: Int) {
        guard (1...7).contains(day) else { return }
        if weekdays.contains(day) { weekdays.remove(day) } else { weekdays.insert(day) }
    }

    /// The ring the Skip switch refers to: the held skip while time and days are unchanged, else the next ring
    /// of this draft.
    func skipTarget(now: Date, calendar: Calendar) -> Date? {
        if let held = validHeldSkip(now: now) { return held }
        return AlarmPlanner.nextOccurrence(of: build(enabled: true, skip: nil), after: now, calendar: calendar)
    }

    func alarm(now: Date, calendar: Calendar) -> StrapAlarm {
        build(enabled: enabled, skip: skipNext && !isOneOff ? skipTarget(now: now, calendar: calendar) : nil)
    }

    /// What Save stores: like iOS Clock, saving switches the alarm on. The skip is computed for the switched-on
    /// alarm, because a switched-off one has no rings to skip.
    func savedAlarm(now: Date, calendar: Calendar) -> StrapAlarm {
        build(enabled: true, skip: skipNext && !isOneOff ? skipTarget(now: now, calendar: calendar) : nil)
    }

    private func build(enabled: Bool, skip: Date?) -> StrapAlarm {
        StrapAlarm(id: id, minutes: minutes, weekdays: weekdays, label: label.trimmingCharacters(in: .whitespaces),
                   enabled: enabled, skippedOccurrence: skip, crescendo: crescendo)
    }

    // MARK: Wheel conversion

    /// Today's date at the given time, for the wheel picker.
    static func wheelDate(minutes: Int, now: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: now) ?? now
    }

    static func minutes(of wheel: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: wheel)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
