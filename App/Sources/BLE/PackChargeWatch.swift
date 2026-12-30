import Foundation

/// Tells from the battery pack's own messages whether it is charging the strap. The strap's BATTERY_LEVEL event
/// says "not charging" on firmware 50.43.2.0 while it charges (field log 2026-12-30: strap 77 to 85 % as the
/// pack fell from 31.1 to 17.1 %), so its "no" cannot switch the bolt off while the pack is at work.
///
/// A pack that is merely attached proves nothing (upstream #1935: a flat pack kept a phone at "charging"), so
/// its charge has to keep moving.
struct PackChargeWatch: Equatable {
    /// Messages come every 10 to 20 s; this long without one means the pack is gone, even if its removal
    /// event got lost.
    static let silenceSeconds: TimeInterval = 60
    /// The pack loses about 1 % a minute at work, so less than `workingStepPct` in this time means it is idle.
    static let idleSeconds: TimeInterval = 5 * 60
    /// An idle pack's reading can wobble by a tenth.
    static let workingStepPct = 0.5
    /// A message already on its way when the pack came off must not bring the bolt back.
    static let afterRemovalSeconds: TimeInterval = 15

    /// When the pack was last heard from.
    private(set) var heardAt: Date?
    private var beganAt: Date?
    /// The charge the next step is measured from.
    private var stepFromPct: Double?
    private var movedAt: Date?
    private var endedAt: Date?

    /// The pack went on, or the strap reported that charging began.
    mutating func began(at now: Date) {
        endedAt = nil
        beganAt = now
        movedAt = now
    }

    /// The strap reported that charging ended; the pack may still be on, so `heardAt` stays.
    mutating func stopped(at now: Date) {
        beganAt = nil
        movedAt = nil
        endedAt = now
    }

    /// The pack came off.
    mutating func removed(at now: Date) {
        self = PackChargeWatch()
        endedAt = now
    }

    /// A message from the pack; `chargePct` is nil when it carries none. Returns false if it came too late to count.
    mutating func heard(chargePct: Double?, at now: Date) -> Bool {
        if let endedAt, now.timeIntervalSince(endedAt) < Self.afterRemovalSeconds { return false }
        heardAt = now
        if let chargePct {
            // Compared in tenths, the unit the pack reports in.
            let stepTenths = stepFromPct.map { abs(($0 - chargePct) * 10).rounded() }
            if let stepTenths, stepTenths >= Self.workingStepPct * 10 { movedAt = now }
            if stepTenths.map({ $0 >= Self.workingStepPct * 10 }) ?? true { stepFromPct = chargePct }
        }
        // The first message after a connect counts as charging until the charge had time to move. After an
        // explicit end only a moving charge does.
        if movedAt == nil, endedAt == nil { movedAt = now }
        return true
    }

    func isCharging(now: Date) -> Bool {
        // Right after it goes on, the pack has not spoken yet.
        guard let heardAt = heardAt ?? beganAt, let movedAt else { return false }
        return now.timeIntervalSince(heardAt) < Self.silenceSeconds
            && now.timeIntervalSince(movedAt) < Self.idleSeconds
    }
}
