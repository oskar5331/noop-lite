import Foundation
import WhoopProtocol

/// What `AppModel.refreshAlarms` should do after planning; pure so it tests without BLE.
enum AlarmRefreshDecision: Equatable {
    /// A Strap-test slot test owns the strap's slots.
    case slotTestActive
    /// The strap already holds exactly the plan.
    case upToDate
    /// A held alarm is about to ring or just rang; try again at `retryAt`.
    case blocked(retryAt: Date)
    /// The plan differs but the command channel is down; the next connect retries.
    case notConnected
    case write(AlarmSlotPlan)

    /// Margin past the guard window so the retry lands outside it, not on its edge.
    static let retryMarginSeconds: TimeInterval = 1
    /// Past the post-fire guard (`AlarmPlanner.rewriteGuardAfterSeconds`), so the refresh after an alarm fired is not blocked.
    static let afterFireRefreshSeconds: TimeInterval = 90

    static func decide(slotTestActive: Bool, plan: AlarmSlotPlan, loaded: LoadedAlarms?,
                       channelReady: Bool, forceRewrite: Bool = false, now: Date) -> AlarmRefreshDecision {
        if slotTestActive { return .slotTestActive }
        guard forceRewrite || AlarmPlanner.needsRewrite(plan: plan, loaded: loaded) else { return .upToDate }
        if AlarmPlanner.isRewriteBlocked(loaded: loaded, now: now) {
            return .blocked(retryAt: blockedUntil(loaded: loaded, now: now))
        }
        return channelReady ? .write(plan) : .notConnected
    }

    /// End of the guard window of the latest held slot that blocks a rewrite now.
    static func blockedUntil(loaded: LoadedAlarms?, now: Date) -> Date {
        let ends = (loaded?.slots ?? []).compactMap { slot -> Date? in
            let delta = slot.occurrence.fireAt.timeIntervalSince(now)
            guard delta >= -AlarmPlanner.rewriteGuardAfterSeconds,
                  delta <= AlarmPlanner.rewriteGuardBeforeSeconds else { return nil }
            return slot.occurrence.fireAt.addingTimeInterval(AlarmPlanner.rewriteGuardAfterSeconds + retryMarginSeconds)
        }
        return ends.max() ?? now.addingTimeInterval(retryMarginSeconds)
    }

    /// When the app should look at the alarms again while it runs: the guard end if blocked, else just after the
    /// next held alarm fires (when its slot has gone and the list needs refilling). A ringing alarm's window end
    /// counts too: its slot leaves `LoadedAlarms` at the rewrite after the guard, long before the ring ends.
    static func nextWake(decision: AlarmRefreshDecision, loaded: LoadedAlarms?, ringing: AlarmOccurrence? = nil,
                         now: Date) -> Date? {
        let ringEnd = ringing.map {
            $0.fireAt.addingTimeInterval(AlarmAftermath.ringingWindowSeconds + retryMarginSeconds)
        }.flatMap { $0 > now ? $0 : nil }
        let held: Date?
        if case .blocked(let retryAt) = decision {
            held = retryAt
        } else {
            held = (loaded?.slots ?? [])
                .map { $0.occurrence.fireAt.addingTimeInterval(afterFireRefreshSeconds) }
                .filter { $0 > now }
                .min()
        }
        return [held, ringEnd].compactMap { $0 }.min()
    }
}

/// Pure helpers for the occurrence the strap just fired.
enum AlarmFiredMatch {
    /// Event 57 carries no slot id, so the loaded occurrence closest to now within this window is the one.
    static let windowSeconds: TimeInterval = 300
    /// A buzz never starts before its slot; this small slack only absorbs phone/strap clock skew, so a
    /// double-tap minutes BEFORE an alarm (e.g. a workout marker) never cancels that alarm's phone backup.
    static let earlySlackSeconds: TimeInterval = 5

    static func occurrence(in loaded: LoadedAlarms?, now: Date) -> AlarmOccurrence? {
        (loaded?.slots ?? [])
            .map(\.occurrence)
            .filter {
                let sinceFire = now.timeIntervalSince($0.fireAt)
                return sinceFire >= -earlySlackSeconds && sinceFire <= windowSeconds
            }
            .min { abs($0.fireAt.timeIntervalSince(now)) < abs($1.fireAt.timeIntervalSince(now)) }
    }
}

/// Pure rules for what the app remembers about slots that have already rung.
enum AlarmAftermath {
    /// Slots whose ring and post-fire guard are over. Dropped from `LoadedAlarms` once their one-offs are retired,
    /// so a one-off the user turns back on is not matched to the old slot and switched off again.
    static func droppingSpent(_ loaded: LoadedAlarms?, now: Date) -> LoadedAlarms? {
        guard let loaded else { return nil }
        let live = loaded.slots.filter {
            $0.occurrence.fireAt.addingTimeInterval(AlarmPlanner.rewriteGuardAfterSeconds) >= now
        }
        return live.count == loaded.slots.count ? loaded : LoadedAlarms(slots: live, writtenAt: loaded.writtenAt)
    }

    /// How long a fired alarm counts as ringing: past the phone backup (60 s after the strap) so a late
    /// double-tap or Stop still cancels it, and under the +90 s wake (`afterFireRefreshSeconds`) that ends it.
    static let ringingWindowSeconds: TimeInterval = 85

    /// The ring state after time passes: event 57 is not reliable live and a double-tap may never come, so a
    /// ringing alarm ends by itself once its ring window is over (the +90 s wake timer calls this).
    static func ringing(_ ringing: AlarmOccurrence?, now: Date) -> AlarmOccurrence? {
        guard let ringing else { return nil }
        let end = ringing.fireAt.addingTimeInterval(ringingWindowSeconds)
        return now > end ? nil : ringing
    }
}

/// Wording of the "open the app" reminder, kept apart so it tests without notifications.
enum AlarmReminderText {
    /// "Alarms after 07:00 Mon aren't on the strap"; the last held alarm is the end of coverage.
    static func detail(lastFireAt: Date, calendar: Calendar, locale: Locale) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = locale
        f.dateFormat = "HH:mm EEE"
        return "Alarms after \(f.string(from: lastFireAt)) aren't on the strap"
    }
}

extension BLEManager {
    /// Writes the plan to the strap: clear every slot, then arm each planned one. The strap has no per-slot
    /// clear that is known to work, so a rewrite always starts from DISABLE. The writes are acknowledged
    /// (writes were lost unnoticed on a weak link, and the 5.0 sends no reply to SET_ALARM_TIME), and
    /// `onAlarmWriteOutcome` reports the returned batch once: confirmed or failed.
    @discardableResult
    func loadAlarmSlots(_ plan: AlarmSlotPlan) -> UUID {
        let batch = alarmWrites.beginBatch(expected: 1 + plan.slots.count)   // DISABLE + one SET per slot
        let blocker = alarmAcknowledgeBlocker
        let acknowledged = blocker == nil
        alarmWriteBatch = acknowledged ? batch : nil
        disableStrapAlarm(acknowledged: acknowledged)
        for slot in plan.slots {
            armStrapAlarmSlot(slot.slotId, at: slot.occurrence.fireAt,
                              pattern: AlarmPlanner.slotPattern(slot.occurrence), label: "list",
                              acknowledged: acknowledged)
        }
        alarmWriteBatch = nil
        if let blocker {
            // Next main-actor turn, so the caller holds the batch id before its outcome arrives.
            Task { @MainActor [weak self] in
                guard let self, let outcome = self.alarmWrites.fail(batch, reason: blocker) else { return }
                self.onAlarmWriteOutcome?(outcome)
            }
        }
        return batch
    }

    /// One ATT write acknowledgement on the 5/MG command characteristic; tests call it in place of CoreBluetooth.
    func ingestWriteCompletion(error: String?) {
        if let outcome = alarmWrites.didComplete(error: error) { onAlarmWriteOutcome?(outcome) }
    }

    /// Every acknowledged 5/MG write owes one completion, so foreign ones are queued too, to keep the order.
    func trackWrite(acknowledged: Bool) {
        guard acknowledged, selectedModel.deviceFamily == .whoop5 else { return }
        alarmWrites.didSend(batch: alarmWriteBatch)
    }

    /// The link is gone: no further completions will arrive.
    func resetAlarmWrites() {
        alarmWrites.reset(reason: "disconnected").forEach { onAlarmWriteOutcome?($0) }
    }

    /// Why this burst cannot be confirmed, or nil. Until the encrypted bond is proven the writes stay
    /// unacknowledged: an acknowledged one would complete on the CLIENT_HELLO's characteristic and could
    /// pass for its ack (upstream #1635).
    private var alarmAcknowledgeBlocker: String? {
        if selectedModel.deviceFamily != .whoop5 { return AlarmWriteOutcome.noSlotsReason }
        if !commandChannelReady { return "strap not connected" }
        if !state.encryptedBond { return AlarmWriteOutcome.notPairedReason }
        return nil
    }
}
