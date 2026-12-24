import Foundation
import WhoopProtocol

/// Whether the strap acknowledged the last alarm writes. `LoadedAlarms` only says what was sent.
enum AlarmWriteState: Codable, Equatable {
    case confirmed
    case pending
    case failed(reason: String)

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

/// Who asked for a rewrite, weakest first; a stronger request is kept when rewrites merge.
enum AlarmWriteTrigger: Int, Comparable {
    /// Connect, sync, wake, foreground, clock change.
    case background
    /// The user changed the list.
    case listEdit
    /// The Alarm page's sync button, or Retry on the "Alarms not set" card: a press that asks for proof.
    case manual

    static func < (lhs: AlarmWriteTrigger, rhs: AlarmWriteTrigger) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What an outcome or a timeout did to the pending write.
enum AlarmWriteResolution: Equatable {
    case confirmed(count: Int, buzz: Bool)
    case failed(reason: String)
}

/// Follows the latest alarm burst until the strap confirms it or it fails. Pure: `AppModel` owns the timer,
/// the log lines and the buzz.
struct AlarmWriteConfirmation: Equatable {
    /// The acks of a burst take well under a second on a working link, so this much silence means it is lost.
    static let confirmTimeoutSeconds: TimeInterval = 10
    static let timeoutReason = "no confirmation in \(Int(confirmTimeoutSeconds)) s"
    static let interruptedReason = "app closed before the confirmation"

    struct Pending: Equatable {
        let batch: UUID
        let startedAt: Date
        let trigger: AlarmWriteTrigger

        var deadline: Date { startedAt.addingTimeInterval(AlarmWriteConfirmation.confirmTimeoutSeconds) }
    }

    private(set) var state: AlarmWriteState
    private(set) var pending: Pending?
    /// A request the ring guard held back, so the retry still counts as the user's.
    private(set) var heldTrigger = AlarmWriteTrigger.background

    /// A saved `pending` has no burst left to wait for, so it comes back as failed.
    init(restoring saved: AlarmWriteState = .confirmed) {
        state = saved == .pending ? .failed(reason: Self.interruptedReason) : saved
    }

    /// The trigger a refresh acts for, counting what an earlier one had to hold back.
    func effectiveTrigger(_ trigger: AlarmWriteTrigger) -> AlarmWriteTrigger { max(trigger, heldTrigger) }

    mutating func hold(_ trigger: AlarmWriteTrigger) { heldTrigger = trigger }

    mutating func dropHeld() { heldTrigger = .background }

    /// A new burst replaces the pending one, whose outcome is then ignored; it carries the same list, so it
    /// inherits the stronger trigger.
    mutating func sent(batch: UUID, trigger: AlarmWriteTrigger, now: Date) {
        let inherited = max(trigger, pending?.trigger ?? .background)
        pending = Pending(batch: batch, startedAt: now, trigger: inherited)
        heldTrigger = .background
        state = .pending
    }

    /// nil when the outcome is for a burst that is no longer awaited.
    mutating func resolve(_ outcome: AlarmWriteOutcome, confirmBuzz: Bool) -> AlarmWriteResolution? {
        guard let pending else { return nil }
        switch outcome {
        case .confirmed(let batch, let count):
            guard batch == pending.batch else { return nil }
            self.pending = nil
            state = .confirmed
            return .confirmed(count: count, buzz: Self.shouldBuzz(trigger: pending.trigger, confirmBuzz: confirmBuzz))
        case .failed(let batch, let reason):
            guard batch == pending.batch else { return nil }
            return fail(reason: reason)
        }
    }

    /// A manual sync that could not even be sent (strap not connected) must show, not vanish into a log line.
    mutating func failUnsent(reason: String) {
        _ = fail(reason: reason)
    }

    /// Fails the pending burst once its deadline has passed.
    mutating func timeOut(now: Date) -> AlarmWriteResolution? {
        guard let pending, now >= pending.deadline else { return nil }
        return fail(reason: Self.timeoutReason)
    }

    private mutating func fail(reason: String) -> AlarmWriteResolution {
        pending = nil
        state = .failed(reason: reason)
        return .failed(reason: reason)
    }

    /// Failures a rewrite can't fix: the burst already went out unacknowledged by design (no encrypted bond,
    /// e.g. a hello-suppressed strap) or there are no slots. Rewriting after those would hit the strap with a full
    /// slot rewrite on every sync, all night, and fail the same way each time.
    static let notRetryableReasons: Set<String> = [AlarmWriteOutcome.notPairedReason, AlarmWriteOutcome.noSlotsReason]

    static func shouldRewrite(afterFailure reason: String) -> Bool { !notRetryableReasons.contains(reason) }

    /// The buzz says "your alarms are on the strap": always after the sync button, after a list edit only with
    /// the confirm-buzz switch, never for rewrites the user did not ask for (they would buzz all night).
    static func shouldBuzz(trigger: AlarmWriteTrigger, confirmBuzz: Bool) -> Bool {
        switch trigger {
        case .manual: return true
        case .listEdit: return confirmBuzz
        case .background: return false
        }
    }

    /// `AlarmPlanner.alarmsNotSet`, plus: an unconfirmed write leaves any wanted alarm not known to be set.
    static func alarmsNotSet(state: AlarmWriteState, alarms: [StrapAlarm], loaded: LoadedAlarms?, now: Date,
                             calendar: Calendar) -> Bool {
        if state.isFailed, !AlarmPlanner.occurrences(of: alarms, after: now, limit: 1, calendar: calendar).isEmpty {
            return true
        }
        return AlarmPlanner.alarmsNotSet(alarms: alarms, loaded: loaded, now: now, calendar: calendar)
    }
}
