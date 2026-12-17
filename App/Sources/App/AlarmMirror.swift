import Foundation
import WhoopProtocol

/// One phone backup alarm: rings `AlarmMirrorPlan.backupDelaySeconds` after the strap alarm it mirrors.
struct MirrorAlarm: Codable, Equatable {
    let id: UUID
    /// The strap occurrence this backs up.
    let occurrenceFireAt: Date
    let title: String

    var ringsAt: Date { occurrenceFireAt.addingTimeInterval(AlarmMirrorPlan.backupDelaySeconds) }
}

/// Pure choice of which backup alarms to add and cancel.
enum AlarmMirrorPlan {
    /// Rings only if the strap alarm was not stopped within a minute (a double-tap cancels it first).
    static let backupDelaySeconds: TimeInterval = 60
    static let defaultTitle = "Alarm"

    /// Alarm labels of the occurrence joined, else "Alarm".
    static func title(for occurrence: AlarmOccurrence, labels: [UUID: String]) -> String {
        let names = occurrence.alarmIds.compactMap { labels[$0] }.filter { !$0.isEmpty }
        return names.isEmpty ? defaultTitle : names.joined(separator: ", ")
    }

    /// Wanted backups (fire, title) for the held slots that have not rung yet.
    static func desired(slots: [PlannedSlot], labels: [UUID: String], now: Date) -> [(fireAt: Date, title: String)] {
        slots.map(\.occurrence)
            .filter { $0.fireAt.addingTimeInterval(backupDelaySeconds) > now }
            .map { (fireAt: $0.fireAt, title: title(for: $0, labels: labels)) }
    }

    /// The ring of `alarm` that fired within the ring window, if no other alarm in `others` shares its minute
    /// (then the backup is still wanted for that one). One-offs count as on: the refresh at the fire already
    /// switched them off (`retireFinishedAlarms`), though they did ring.
    static func justFired(_ alarm: StrapAlarm, others: [StrapAlarm], now: Date, calendar: Calendar) -> Date? {
        let windowStart = now.addingTimeInterval(-AlarmAftermath.ringingWindowSeconds)
        func ring(of candidate: StrapAlarm) -> Date? {
            var rang = candidate
            if rang.isOneOff { rang.enabled = true }
            let next = AlarmPlanner.nextOccurrence(of: rang, after: windowStart, calendar: calendar)
            return next.flatMap { $0 <= now ? $0 : nil }
        }
        guard let fire = ring(of: alarm) else { return nil }
        let shared = others.contains { ring(of: $0).map { AlarmPlanner.sameMinute($0, fire) } ?? false }
        return shared ? nil : fire
    }

    /// Stored backups whose strap alarm fired within the ring window (or is just due): the ones a double-tap stops.
    static func firedRecently(_ existing: [MirrorAlarm], now: Date) -> [MirrorAlarm] {
        existing.filter {
            let sinceFire = now.timeIntervalSince($0.occurrenceFireAt)
            return sinceFire >= -AlarmFiredMatch.earlySlackSeconds && sinceFire <= AlarmAftermath.ringingWindowSeconds
        }
    }

    /// `cancel`: existing backups no longer wanted whose strap alarm has not fired yet. Once it fired, the diff
    /// leaves the backup alone (the slot leaves `LoadedAlarms` at the first rewrite after the short post-fire
    /// guard, before the backup's minute is up); a double-tap, Stop, or removing that alarm cancels it instead.
    /// `keep`: existing backups still wanted, and fired ones still inside the ring window, so a late double-tap
    /// can still find and cancel them. `add`: wanted ones missing whose strap alarm has not fired yet (a
    /// backup cancelled by a double-tap stays gone while its 60 s window is still open).
    static func diff(desired: [(fireAt: Date, title: String)], existing: [MirrorAlarm], now: Date)
        -> (cancel: [MirrorAlarm], keep: [MirrorAlarm], add: [(fireAt: Date, title: String)]) {
        var cancel: [MirrorAlarm] = [], keep: [MirrorAlarm] = []
        var missing = desired
        for alarm in existing {
            if let index = missing.firstIndex(where: { $0.fireAt == alarm.occurrenceFireAt && $0.title == alarm.title }) {
                missing.remove(at: index)
                keep.append(alarm)
            } else if alarm.occurrenceFireAt > now {
                cancel.append(alarm)
            } else if alarm.occurrenceFireAt.addingTimeInterval(AlarmAftermath.ringingWindowSeconds) > now {
                keep.append(alarm)
            }
        }
        return (cancel, keep, missing.filter { $0.fireAt > now })
    }
}

/// The platform side (AlarmKit); absent where it does not exist.
protocol PhoneAlarmScheduler {
    func requestAuthorization() async -> String
    func schedule(id: UUID, at date: Date, title: String) async throws
    func cancel(id: UUID) throws
}

/// Set once at launch by the SwiftUI app (AlarmKit needs SwiftUI's `Color`, which the Linux check can't build).
enum PhoneAlarmBackend {
    @MainActor static var make: () -> PhoneAlarmScheduler? = { nil }
}

/// Phone backup for strap alarms: one AlarmKit alarm per held slot, so a strap alarm nobody stopped still wakes
/// the user. Its own bookkeeping lives in the injected defaults.
@MainActor
final class AlarmMirror {
    static let storedKey = "noopLite.mirrorAlarms"

    private let defaults: UserDefaults
    private let log: (String) -> Void
    private var scheduler: PhoneAlarmScheduler?
    private var resolved = false
    /// Occurrences whose backup is being scheduled; stops a second refresh from adding it twice.
    private var scheduling: Set<Date> = []

    init(defaults: UserDefaults, log: @escaping (String) -> Void) {
        self.defaults = defaults
        self.log = log
    }

    /// The scheduler is looked up lazily so the app can install `PhoneAlarmBackend.make` before first use.
    private func backend() -> PhoneAlarmScheduler? {
        if !resolved {
            resolved = true
            scheduler = PhoneAlarmBackend.make()
            if scheduler == nil { log("Alarm: phone backup unavailable on this iOS/SDK") }
        }
        return scheduler
    }

    func requestAuthorization() {
        guard let backend = backend() else { return }
        Task { [log] in log("Alarm: phone backup permission \(await backend.requestAuthorization())") }
    }

    func sync(loaded: LoadedAlarms?, labels: [UUID: String], now: Date) {
        guard let backend = backend() else { return }
        let wanted = AlarmMirrorPlan.desired(slots: loaded?.slots ?? [], labels: labels, now: now)
        let change = AlarmMirrorPlan.diff(desired: wanted, existing: stored(), now: now)
        for alarm in change.cancel { cancelNow(alarm, with: backend) }
        var kept = change.keep
        for item in change.add where !scheduling.contains(item.fireAt) {
            scheduling.insert(item.fireAt)
            let alarm = MirrorAlarm(id: UUID(), occurrenceFireAt: item.fireAt, title: item.title)
            // Saved only once scheduled: a failure leaves it unsaved, so the next refresh retries.
            Task { @MainActor [weak self, log] in
                defer { self?.scheduling.remove(alarm.occurrenceFireAt) }
                do {
                    try await backend.schedule(id: alarm.id, at: alarm.ringsAt, title: alarm.title)
                    guard let self else { return }
                    self.save(self.stored() + [alarm])
                } catch {
                    log("Alarm: phone backup not scheduled: \(error)")
                }
            }
        }
        save(kept)
        if !change.add.isEmpty { log("Alarm: phone backup scheduled for \(change.add.count) alarm(s)") }
    }

    /// The strap alarm was stopped on the phone side (double-tap or Stop): its backup must not ring.
    func cancel(for occurrence: AlarmOccurrence) {
        cancel(fireAt: occurrence.fireAt)
    }

    func cancel(fireAt: Date) {
        cancel { $0.occurrenceFireAt == fireAt }
    }

    /// A double-tap stops every backup whose strap alarm just fired. Matched by time, because event 57 is not
    /// reliable live and the fired slot leaves `LoadedAlarms` at the rewrite after the guard.
    func cancelFired(now: Date) {
        let fired = Set(AlarmMirrorPlan.firedRecently(stored(), now: now).map(\.id))
        cancel { fired.contains($0.id) }
    }

    private func cancel(where matches: (MirrorAlarm) -> Bool) {
        guard let backend = backend() else { return }
        let all = stored()
        for alarm in all where matches(alarm) { cancelNow(alarm, with: backend) }
        save(all.filter { !matches($0) })
    }

    private func cancelNow(_ alarm: MirrorAlarm, with backend: PhoneAlarmScheduler) {
        do { try backend.cancel(id: alarm.id) } catch {
            log("Alarm: phone backup cancel failed: \(error)")
        }
    }

    private func stored() -> [MirrorAlarm] {
        guard let data = defaults.data(forKey: Self.storedKey) else { return [] }
        do { return try JSONDecoder().decode([MirrorAlarm].self, from: data) } catch {
            log("Alarm: saved phone backups are corrupt, starting empty: \(error)")
            return []
        }
    }

    private func save(_ alarms: [MirrorAlarm]) {
        do { defaults.set(try JSONEncoder().encode(alarms), forKey: Self.storedKey) } catch {
            log("Alarm: could not save phone backups: \(error)")
        }
    }
}
