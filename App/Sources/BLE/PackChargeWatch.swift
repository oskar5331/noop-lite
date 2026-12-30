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
    /// The pack loses about 1 % a minute at work, so its charge standing still for this long means it is idle.
    static let idleSeconds: TimeInterval = 5 * 60
    /// A message already on its way when the pack came off must not bring the bolt back.
    static let afterRemovalSeconds: TimeInterval = 15

    /// When the pack was last heard from.
    private(set) var heardAt: Date?
    private(set) var chargePct: Double?
    private var movedAt: Date?
    private var endedAt: Date?

    /// The pack went on, or the strap reported that charging began.
    mutating func began(at now: Date) {
        endedAt = nil
        movedAt = now
    }

    /// The pack came off, or the strap reported that charging ended.
    mutating func ended(at now: Date) {
        self = PackChargeWatch()
        endedAt = now
    }

    /// A message from the pack; `chargePct` is nil when it carries none. Returns false if it came too late to count.
    mutating func heard(chargePct: Double?, at now: Date) -> Bool {
        if let endedAt, now.timeIntervalSince(endedAt) < Self.afterRemovalSeconds { return false }
        heardAt = now
        if let chargePct {
            let known = self.chargePct
            self.chargePct = chargePct
            if let known, known != chargePct { movedAt = now }
        }
        // The first message after a connect counts as charging until the charge had time to move. After an
        // explicit end only a moving charge does.
        if movedAt == nil, endedAt == nil { movedAt = now }
        return true
    }

    func isCharging(now: Date) -> Bool {
        guard let heardAt, let movedAt else { return false }
        return now.timeIntervalSince(heardAt) < Self.silenceSeconds
            && now.timeIntervalSince(movedAt) < Self.idleSeconds
    }
}
