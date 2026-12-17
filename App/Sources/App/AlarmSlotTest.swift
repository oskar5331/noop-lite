import Foundation
import WhoopProtocol

/// The four opt-in "Alarm slots" tests on the Strap test screen.
enum AlarmSlotTestKind: CaseIterable {
    case sixSlots, collision, patterns, phoneAway

    /// Short name used in the probe log and the buttons.
    var name: String {
        switch self {
        case .sixSlots: return "six slots"
        case .collision: return "collision"
        case .patterns: return "patterns"
        case .phoneAway: return "phone away"
        }
    }
}

/// One armed slot of a slot test.
struct AlarmSlotStep: Equatable {
    let slotId: UInt8
    let fireAt: Date
    let pattern: AlarmHapticPattern
    let label: String
}

/// Pure schedule for a slot test: which slot fires when, with what pattern. Slot 1 belongs to the
/// daily alarm, so only the six-slot test uses it. Never reads the clock.
struct AlarmSlotTestPlan: Equatable {
    let kind: AlarmSlotTestKind
    let steps: [AlarmSlotStep]
    /// The test counts as running until this instant (last fire + `endGraceSeconds`).
    let endDate: Date

    static let minLeadSeconds: TimeInterval = 120
    static let phoneAwayLeadSeconds: TimeInterval = 180
    static let slotSpacingSeconds: TimeInterval = 60
    static let collisionOffsetSeconds: TimeInterval = 3
    static let endGraceSeconds: TimeInterval = 120
    /// Delay after `endDate` before the daily alarm is restored automatically.
    static let expiryMarginSeconds: TimeInterval = 1
    /// Slot 1 is the daily alarm's, so the pattern test starts at slot 2.
    static let patternsFirstSlot: UInt8 = 2
    static let collisionSlots: (UInt8, UInt8, UInt8) = (2, 3, 4)
    static let phoneAwaySlot: UInt8 = 6
    private static let secondsPerMinute: TimeInterval = 60

    /// True while the persisted "slot test active until" date is still in the future.
    static func isActive(until: Date?, now: Date) -> Bool {
        guard let until else { return false }
        return now < until
    }

    /// The first whole minute that is at least `leadSeconds` after `now`.
    static func firstWholeMinute(after now: Date, leadSeconds: TimeInterval, calendar: Calendar) -> Date {
        let ahead = now.addingTimeInterval(leadSeconds)
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: ahead)
        guard let floored = calendar.date(from: comps) else { return ahead }
        return floored < ahead ? floored.addingTimeInterval(secondsPerMinute) : floored
    }

    static func make(_ kind: AlarmSlotTestKind, now: Date, calendar: Calendar = .current) -> AlarmSlotTestPlan {
        let lead = kind == .phoneAway ? phoneAwayLeadSeconds : minLeadSeconds
        let t0 = firstWholeMinute(after: now, leadSeconds: lead, calendar: calendar)
        func at(_ offset: TimeInterval) -> Date { t0.addingTimeInterval(offset) }
        let steps: [AlarmSlotStep]
        switch kind {
        case .sixSlots:
            steps = AlarmPayload.alarmIdRange.map { id in
                AlarmSlotStep(slotId: id, fireAt: at(TimeInterval(id - 1) * slotSpacingSeconds),
                              pattern: .standard, label: "six slots \(id)/\(AlarmPayload.alarmIdRange.upperBound)")
            }
        case .collision:
            steps = [
                AlarmSlotStep(slotId: collisionSlots.0, fireAt: at(0), pattern: .standard, label: "collision A"),
                AlarmSlotStep(slotId: collisionSlots.1, fireAt: at(0), pattern: .standard, label: "collision B"),
                AlarmSlotStep(slotId: collisionSlots.2, fireAt: at(collisionOffsetSeconds), pattern: .standard,
                              label: "collision +\(Int(collisionOffsetSeconds)) s")
            ]
        case .patterns:
            let patterns: [AlarmHapticPattern] = [.standard, .standardCrescendo, .tripleBuzz, .effect152]
            steps = patterns.enumerated().map { index, pattern in
                AlarmSlotStep(slotId: patternsFirstSlot + UInt8(index), fireAt: at(TimeInterval(index) * slotSpacingSeconds),
                              pattern: pattern, label: "pattern \(pattern.name)")
            }
        case .phoneAway:
            steps = [AlarmSlotStep(slotId: phoneAwaySlot, fireAt: at(0), pattern: .standard, label: "phone away")]
        }
        let last = steps.map(\.fireAt).max() ?? t0
        return AlarmSlotTestPlan(kind: kind, steps: steps, endDate: last.addingTimeInterval(endGraceSeconds))
    }
}
