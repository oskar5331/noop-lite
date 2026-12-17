import Foundation

/// One user alarm. `weekdays` uses Calendar weekdays (1 = Sunday ... 7 = Saturday); empty = one-off.
public struct StrapAlarm: Codable, Equatable, Sendable {
    public var id: UUID
    /// Minutes after local midnight, 0...1439.
    public var minutes: Int
    public var weekdays: Set<Int>
    public var label: String
    public var enabled: Bool
    /// Exact fire instant to skip; only meaningful for repeating alarms.
    public var skippedOccurrence: Date?
    public var crescendo: Bool

    public init(id: UUID = UUID(), minutes: Int, weekdays: Set<Int> = [], label: String = "",
                enabled: Bool = true, skippedOccurrence: Date? = nil, crescendo: Bool = false) {
        self.id = id
        self.minutes = minutes
        self.weekdays = weekdays
        self.label = label
        self.enabled = enabled
        self.skippedOccurrence = skippedOccurrence
        self.crescendo = crescendo
    }

    public var isOneOff: Bool { weekdays.isEmpty }
}

/// One strap fire instant; same-minute alarms share it because the strap gives one buzz per slot.
public struct AlarmOccurrence: Codable, Equatable, Sendable {
    public let fireAt: Date
    /// Sorted by uuidString so the result is deterministic.
    public let alarmIds: [UUID]
    /// True only when every merged alarm wants it.
    public let crescendo: Bool

    public init(fireAt: Date, alarmIds: [UUID], crescendo: Bool) {
        self.fireAt = fireAt
        self.alarmIds = alarmIds
        self.crescendo = crescendo
    }
}

public struct PlannedSlot: Codable, Equatable, Sendable {
    public let slotId: UInt8
    public let occurrence: AlarmOccurrence

    public init(slotId: UInt8, occurrence: AlarmOccurrence) {
        self.slotId = slotId
        self.occurrence = occurrence
    }
}

public struct AlarmSlotPlan: Codable, Equatable, Sendable {
    public let slots: [PlannedSlot]

    public init(slots: [PlannedSlot]) {
        self.slots = slots
    }
}

/// What the strap holds, tracked from our own acknowledged writes (GET_ALARM_TIME is unsupported).
public struct LoadedAlarms: Codable, Equatable, Sendable {
    public let slots: [PlannedSlot]
    public let writtenAt: Date

    public init(slots: [PlannedSlot], writtenAt: Date) {
        self.slots = slots
        self.writtenAt = writtenAt
    }

    public var lastFireAt: Date? { slots.map(\.occurrence.fireAt).max() }

    public func contains(fireAt: Date) -> Bool {
        slots.contains { AlarmPlanner.sameMinute($0.occurrence.fireAt, fireAt) }
    }
}

public enum AlarmPlanner {
    /// How far ahead occurrences are searched; 8 covers a full week plus today's already-passed time.
    public static let lookaheadDays = 8
    /// Never rewrite while an alarm is about to ring. A DISABLE + SET takes about a second; 120 s held every
    /// write back when alarms sat 1-3 min apart (field test 2026-12-17), so the margin stays small.
    public static let rewriteGuardBeforeSeconds: TimeInterval = 30
    /// A standard buzz lasts 30 s and a rewrite during it is untested; 5 s covers phone/strap clock skew.
    public static let rewriteGuardAfterSeconds: TimeInterval = 35
    /// The owner wants time to open the app before coverage ends.
    public static let reminderLeadSeconds: TimeInterval = 10_800
    private static let secondsPerDay: TimeInterval = 86_400
    private static let secondsPerMinute: TimeInterval = 60
    private static let minutesPerHour = 60
    private static let minutesPerDay = 1_440

    static func sameMinute(_ a: Date, _ b: Date) -> Bool {
        minuteKey(a) == minuteKey(b)
    }

    private static func minuteKey(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 / secondsPerMinute).rounded(.down))
    }

    /// Fire instants after `now` within the lookahead, ascending, skipped instant removed.
    private static func candidates(of alarm: StrapAlarm, after now: Date, calendar: Calendar) -> [Date] {
        // A corrupt stored value must not wrap into another time of day.
        guard alarm.enabled, (0..<minutesPerDay).contains(alarm.minutes) else { return [] }
        let match = DateComponents(hour: alarm.minutes / minutesPerHour,
                                   minute: alarm.minutes % minutesPerHour, second: 0)
        let horizon = now.addingTimeInterval(Double(lookaheadDays) * secondsPerDay)
        var found: [Date] = []
        var cursor = now
        // nextDate returns one match per day and stops past the horizon, so lookaheadDays + 2 steps always reach it.
        for _ in 0...(lookaheadDays + 1) {
            guard let next = calendar.nextDate(after: cursor, matching: match,
                                               matchingPolicy: .nextTime), next <= horizon else { break }
            cursor = next
            let weekday = calendar.component(.weekday, from: next)
            guard alarm.isOneOff || alarm.weekdays.contains(weekday) else { continue }
            if !alarm.isOneOff, let skipped = alarm.skippedOccurrence, sameMinute(skipped, next) { continue }
            found.append(next)
            if alarm.isOneOff { break }
        }
        return found
    }

    public static func nextOccurrence(of alarm: StrapAlarm, after now: Date, calendar: Calendar) -> Date? {
        candidates(of: alarm, after: now, calendar: calendar).first
    }

    public static func occurrences(of alarms: [StrapAlarm], after now: Date, limit: Int,
                                   calendar: Calendar) -> [AlarmOccurrence] {
        var byMinute: [Int: (fireAt: Date, alarms: [StrapAlarm])] = [:]
        for alarm in alarms {
            for date in candidates(of: alarm, after: now, calendar: calendar) {
                let key = minuteKey(date)
                var entry = byMinute[key] ?? (fireAt: date, alarms: [])
                entry.alarms.append(alarm)
                byMinute[key] = entry
            }
        }
        let merged = byMinute.values.sorted { $0.fireAt < $1.fireAt }.map { entry in
            AlarmOccurrence(fireAt: entry.fireAt,
                            alarmIds: entry.alarms.map(\.id).sorted { $0.uuidString < $1.uuidString },
                            crescendo: entry.alarms.allSatisfy(\.crescendo))
        }
        return Array(merged.prefix(max(0, limit)))
    }

    public static func plan(alarms: [StrapAlarm], now: Date, calendar: Calendar) -> AlarmSlotPlan {
        let ids = AlarmPayload.alarmIdRange
        let upcoming = occurrences(of: alarms, after: now, limit: ids.count, calendar: calendar)
        let slots = zip(ids, upcoming).map { PlannedSlot(slotId: $0, occurrence: $1) }
        return AlarmSlotPlan(slots: slots)
    }

    private struct SlotKey: Hashable {
        let minute: Int
        let crescendo: Bool
        /// Without the ids, adding a one-off at a loaded repeating minute would not rewrite and never expire.
        let alarmIds: [UUID]
    }

    public static func needsRewrite(plan: AlarmSlotPlan, loaded: LoadedAlarms?) -> Bool {
        guard let loaded else { return true }
        func keys(_ slots: [PlannedSlot]) -> Set<SlotKey> {
            Set(slots.map { SlotKey(minute: minuteKey($0.occurrence.fireAt), crescendo: $0.occurrence.crescendo,
                        alarmIds: $0.occurrence.alarmIds.sorted { $0.uuidString < $1.uuidString }) })
        }
        return keys(plan.slots) != keys(loaded.slots)
    }

    public static func isRewriteBlocked(loaded: LoadedAlarms?, now: Date) -> Bool {
        guard let loaded else { return false }
        return loaded.slots.contains {
            let delta = $0.occurrence.fireAt.timeIntervalSince(now)
            return delta >= -rewriteGuardAfterSeconds && delta <= rewriteGuardBeforeSeconds
        }
    }

    public static func alarmsNotSet(alarms: [StrapAlarm], loaded: LoadedAlarms?, now: Date,
                                    calendar: Calendar) -> Bool {
        let planned = occurrences(of: alarms, after: now, limit: AlarmPayload.alarmIdRange.count, calendar: calendar)
        if let next = planned.first, !(loaded?.contains(fireAt: next.fireAt) ?? false) { return true }
        return heldStaleRing(planned: planned, loaded: loaded, now: now)
    }

    /// A ring the strap still holds that the list no longer wants (skipped, switched off or deleted while away)
    /// buzzes anyway. Only held rings up to the last planned one count: a new earlier alarm pushes later rings out.
    private static func heldStaleRing(planned: [AlarmOccurrence], loaded: LoadedAlarms?, now: Date) -> Bool {
        let plannedMinutes = Set(planned.map { minuteKey($0.fireAt) })
        let horizon = planned.count < AlarmPayload.alarmIdRange.count ? nil : planned.last?.fireAt
        return (loaded?.slots ?? []).contains { slot in
            let fire = slot.occurrence.fireAt
            let inPlanWindow = horizon.map { fire <= $0 } ?? true
            return fire > now && inPlanWindow && !plannedMinutes.contains(minuteKey(fire))
        }
    }

    public static func reminderDate(alarms: [StrapAlarm], loaded: LoadedAlarms?, now: Date,
                                    calendar: Calendar) -> Date? {
        guard let loaded, let last = loaded.lastFireAt else { return nil }
        // Search after the last held slot, not after now: a weekly alarm held only for next Monday still needs the one after.
        // A held one-off has no later occurrence: the app switches it off after it fires.
        let heldIds = Set(loaded.slots.flatMap(\.occurrence.alarmIds))
        let pending = alarms.filter { !($0.isOneOff && heldIds.contains($0.id)) }
        guard let missing = occurrences(of: pending, after: last, limit: 1, calendar: calendar).first,
              !loaded.contains(fireAt: missing.fireAt) else { return nil }
        return max(now, last.addingTimeInterval(-reminderLeadSeconds))
    }

    /// Must run before plan/write: a rewrite drops past slots from `LoadedAlarms`, so their one-offs could no longer be matched.
    public static func expiredOneOffs(alarms: [StrapAlarm], now: Date,
                                      loaded: LoadedAlarms?) -> [UUID] {
        guard let loaded else { return [] }
        let past = loaded.slots.filter { $0.occurrence.fireAt <= now }
        let pastIds = Set(past.flatMap(\.occurrence.alarmIds))
        return alarms.filter { $0.isOneOff && pastIds.contains($0.id) }.map(\.id)
    }

    public static func clearedSkips(alarms: [StrapAlarm], now: Date) -> [UUID] {
        alarms.filter { alarm in alarm.skippedOccurrence.map { $0 <= now } ?? false }.map(\.id)
    }

    public static func slotPattern(_ occurrence: AlarmOccurrence) -> AlarmHapticPattern {
        occurrence.crescendo ? .standardCrescendo : .standard
    }
}

/// Parses the strap firmware console line announcing a fired alarm slot.
public enum StrapAlarmConsole {
    public static func triggeredSlot(in line: String) -> UInt8? {
        let lower = line.lowercased()
        guard let range = lower.range(of: "alarm id") else { return nil }
        let afterLabel = lower[range.upperBound...].drop { $0.isWhitespace }
        let digits = afterLabel.prefix { $0.isNumber }
        // Set/cleared lines name the same slot; only "triggered" means the alarm fired.
        guard afterLabel.dropFirst(digits.count).drop(while: { $0.isWhitespace }).hasPrefix("triggered"),
              let value = UInt8(digits), AlarmPayload.alarmIdRange.contains(value) else { return nil }
        return value
    }
}
