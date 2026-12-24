import Foundation
import WhoopProtocol

/// The alarm list: it lives on the phone and `refreshAlarms` keeps it loaded into the strap's six one-shot
/// slots (see `AlarmPlanner`). Decision logic is in `AlarmRefreshDecision`; this file only wires it to BLE,
/// reminders and the phone backup.
@MainActor
extension AppModel {
    // MARK: - Triggers

    /// Everything that makes the strap's slots worth a second look. Called once from `init`.
    func installAlarmTriggers() {
        // #34 / #730: apply once a connect has SETTLED (cmd-notify confirmed), never mid-handshake.
        live.$connectSettled.dropFirst().sink { [weak self] _ in
            guard let self else { return }
            self.refreshAlarms(reason: "connected", forceRewrite: true)
        }.store(in: &cancellables)
        live.$lastSyncedAt.dropFirst().removeDuplicates().sink { [weak self] _ in
            self?.refreshAlarms(reason: "sync finished")
        }.store(in: &cancellables)
        ble.onAlarmWriteOutcome = { [weak self] outcome in self?.alarmWriteEnded(outcome) }
        live.onSmartAlarmFired = { [weak self] in self?.strapAlarmFired() }
        live.onStrapAlarmTriggered = { [weak self] slot in
            guard let self else { return }
            self.live.append(log: Self.stamped("Alarm: slot \(slot) fired (strap console)"))
            self.refreshAlarms(reason: "strap console")
        }
        for name in Self.clockChangeNames {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshAlarms(reason: "clock or time zone changed") }
            }
            alarmObservers.append(token)
        }
    }

    /// The phone's clock or time zone moved, so wall-clock alarms land on different instants.
    /// Foundation on Linux (the type-check container) has no such names.
    private static var clockChangeNames: [Notification.Name] {
        #if canImport(Darwin)
        [.NSSystemClockDidChange, .NSSystemTimeZoneDidChange]
        #else
        []
        #endif
    }

    /// Event 57: the strap's alarm is buzzing now. Marks the loaded occurrence as ringing, then refills.
    private func strapAlarmFired(now: Date = Date()) {
        if let occurrence = AlarmFiredMatch.occurrence(in: loadedAlarms, now: now) { ringing = occurrence }
        refreshAlarms(reason: "strap alarm fired")
    }

    // MARK: - Refresh

    /// Brings the strap in line with the list. Safe to call often: it writes only when the plan changed.
    /// `forceRewrite` writes even when the plan equals what we recorded, because nothing reads the strap back: a
    /// connect re-applies the whole list (upstream #34 / #730). The rewrite guard still holds.
    /// `trigger` says whether the user asked, which decides the confirm buzz.
    func refreshAlarms(reason: String, forceRewrite: Bool = false, trigger: AlarmWriteTrigger = .background,
                       now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
        let trigger = alarmWrite.effectiveTrigger(trigger)
        let testActive = AlarmSlotTestPlan.isActive(until: slotTestActiveUntil, now: now)
        // Before planning: a rewrite drops the past slots, and then their one-offs could no longer be matched.
        if !testActive {
            retireFinishedAlarms(now: now)
            let kept = AlarmAftermath.droppingSpent(loadedAlarms, now: now)
            if kept != loadedAlarms { loadedAlarms = kept }
            let stillRinging = AlarmAftermath.ringing(ringing, now: now)
            if stillRinging != ringing { ringing = stillRinging }
        }
        if forceRewrite { alarmRewritePending = true }
        let plan = AlarmPlanner.plan(alarms: alarms, now: now, calendar: calendar)
        let decision = AlarmRefreshDecision.decide(slotTestActive: testActive, plan: plan, loaded: loadedAlarms,
                                                   channelReady: ble.commandChannelReady, forceRewrite: alarmRewritePending,
                                                   now: now)
        switch decision {
        case .slotTestActive:
            alarmWrite.dropHeld()
            live.append(log: Self.stamped("Alarm: list not applied, an alarm slot test is running"))
            return
        case .upToDate:
            alarmWrite.dropHeld()
        case .blocked(let retryAt):
            alarmWrite.hold(trigger)
            live.append(log: Self.stamped("Alarm: list change held back, an alarm is ringing or about to; "
                + "retry at \(Self.logTimeFormatter.string(from: retryAt))"))
        case .notConnected:
            alarmWrite.dropHeld()   // the write on the next connect is a background one
            live.append(log: Self.stamped("Alarm: list changed, strap not connected"))
        case .write(let planned):
            alarmRewritePending = false
            writeAlarmSlots(planned, reason: reason, trigger: trigger, now: now)
        }
        updateAlarmCompanions(now: now, calendar: calendar)
        scheduleAlarmWake(for: AlarmRefreshDecision.nextWake(decision: decision, loaded: loadedAlarms, ringing: ringing,
                                                            now: now), now: now)
    }

    /// Switches off one-offs that fired and drops skips that are over.
    private func retireFinishedAlarms(now: Date) {
        let expired = Set(AlarmPlanner.expiredOneOffs(alarms: alarms, now: now, loaded: loadedAlarms))
        let skipsOver = Set(AlarmPlanner.clearedSkips(alarms: alarms, now: now))
        guard !expired.isEmpty || !skipsOver.isEmpty else { return }
        var updated = alarms
        for index in updated.indices {
            if expired.contains(updated[index].id) { updated[index].enabled = false }
            if skipsOver.contains(updated[index].id) { updated[index].skippedOccurrence = nil }
        }
        alarms = updated
        if !expired.isEmpty { live.append(log: Self.stamped("Alarm: \(expired.count) one-off alarm(s) switched off after firing")) }
    }

    private func writeAlarmSlots(_ plan: AlarmSlotPlan, reason: String, trigger: AlarmWriteTrigger, now: Date) {
        let batch = ble.loadAlarmSlots(plan)
        loadedAlarms = LoadedAlarms(slots: plan.slots, writtenAt: now)
        alarmWrite.sent(batch: batch, trigger: trigger, now: now)
        scheduleAlarmConfirmTimeout()
        live.append(log: Self.stamped("Alarm: wrote \(plan.slots.count) slots (\(reason))"))
    }

    /// The Alarm page's sync button: rewrites the list and buzzes once the strap confirms it.
    func syncAlarmsNow() {
        if !ble.commandChannelReady {
            live.append(log: Self.stamped("Alarm: manual sync, strap not connected"))
            alarmWrite.failUnsent(reason: "strap not connected")
        }
        refreshAlarms(reason: "manual sync", forceRewrite: true, trigger: .manual)
    }

    // MARK: - Confirmation

    private func scheduleAlarmConfirmTimeout() {
        alarmConfirmTimer?.invalidate()
        alarmConfirmTimer = nil
        guard let deadline = alarmWrite.pending?.deadline else { return }
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, let resolution = self.alarmWrite.timeOut(now: Date()) else { return }
                self.apply(resolution)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        alarmConfirmTimer = timer
    }

    private func alarmWriteEnded(_ outcome: AlarmWriteOutcome) {
        guard let resolution = alarmWrite.resolve(outcome, confirmBuzz: confirmBuzz) else { return }
        apply(resolution)
    }

    /// Never rewrites here: a failure can arrive from inside the disconnect handler. The next trigger does it.
    private func apply(_ resolution: AlarmWriteResolution) {
        alarmConfirmTimer?.invalidate()
        alarmConfirmTimer = nil
        switch resolution {
        case .confirmed(let count, let buzz):
            live.append(log: Self.stamped("Alarm: strap confirmed \(count)/\(count) writes"))
            if buzz { ble.buzzStrap(loops: 1, source: "Alarm") }   // logs its own line
        case .failed(let reason):
            if AlarmWriteConfirmation.shouldRewrite(afterFailure: reason) { alarmRewritePending = true }
            live.append(log: Self.stamped("Alarm: strap did not confirm the alarm writes (\(reason))"))
        }
    }

    /// The "open the app" reminder and the phone backup follow what the strap holds.
    private func updateAlarmCompanions(now: Date, calendar: Calendar) {
        var labels: [UUID: String] = [:]
        for alarm in alarms { labels[alarm.id] = alarm.label }
        alarmMirror.sync(loaded: loadedAlarms, labels: labels, now: now)
        if let date = AlarmPlanner.reminderDate(alarms: alarms, loaded: loadedAlarms, now: now, calendar: calendar),
           let last = loadedAlarms?.lastFireAt {
            reminders.schedule(kind: .alarmsCoverage, at: date,
                               detail: AlarmReminderText.detail(lastFireAt: last, calendar: calendar, locale: .current),
                               key: last, now: now)
        } else {
            reminders.cancel(kind: .alarmsCoverage)
        }
    }

    private func scheduleAlarmWake(for date: Date?, now: Date) {
        alarmWakeTimer?.invalidate()
        alarmWakeTimer = nil
        guard let date else { return }
        let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refreshAlarms(reason: "alarm time passed") }
        }
        RunLoop.main.add(timer, forMode: .common)
        alarmWakeTimer = timer
    }

    // MARK: - Hero

    /// The next alarm that will ring, for the hero.
    func nextOccurrence(now: Date, calendar: Calendar = .autoupdatingCurrent) -> AlarmOccurrence? {
        AlarmPlanner.occurrences(of: alarms, after: now, limit: 1, calendar: calendar).first
    }

    /// True when the next alarm is not on the strap (not connected yet, the list changed offline, or the strap
    /// did not confirm the writes).
    func alarmsNotSet(now: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        AlarmWriteConfirmation.alarmsNotSet(state: alarmWrite.state, alarms: alarms, loaded: loadedAlarms, now: now,
                                            calendar: calendar)
    }

    // MARK: - Editing

    func addAlarm(_ alarm: StrapAlarm) {
        alarms.append(alarm)
        alarmsEdited()
    }

    /// Stores the edited alarm as given (the edit sheet retargets the skip itself); a skip that is not a ring of
    /// the new schedule is dropped as a safety net.
    func updateAlarm(_ alarm: StrapAlarm, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
        guard let index = alarms.firstIndex(where: { $0.id == alarm.id }) else { return }
        if alarms[index].minutes != alarm.minutes { cancelFiredBackup(of: alarm.id, now: now, calendar: calendar) }
        var edited = alarm
        edited.skippedOccurrence = AlarmSkip.standing(of: alarm, now: now, calendar: calendar)
        alarms[index] = edited
        alarmsEdited()
    }

    func deleteAlarm(id: UUID, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
        cancelFiredBackup(of: id, now: now, calendar: calendar)
        alarms.removeAll { $0.id == id }
        alarmsEdited()
    }

    func setEnabled(id: UUID, _ enabled: Bool, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
        guard let index = alarms.firstIndex(where: { $0.id == id }) else { return }
        if !enabled { cancelFiredBackup(of: id, now: now, calendar: calendar) }
        alarms[index].enabled = enabled
        alarmsEdited()
    }

    /// Removing or retiming an alarm that just rang must also stop its pending phone backup: the refresh keeps
    /// fired backups, so it would otherwise ring for an alarm the user removed.
    private func cancelFiredBackup(of id: UUID, now: Date, calendar: Calendar) {
        guard let alarm = alarms.first(where: { $0.id == id }),
              let fire = AlarmMirrorPlan.justFired(alarm, others: alarms.filter { $0.id != id }, now: now,
                                                   calendar: calendar) else { return }
        alarmMirror.cancel(fireAt: fire)
    }

    /// Skips the next ring of a repeating alarm; one skip at a time. Returns whether anything changed.
    @discardableResult
    func skipNext(id: UUID, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> Bool {
        editAlarms(ids: [id]) { AlarmSkip.skipNext(&$0, now: now, calendar: calendar) }
    }

    /// Applies `transform` to each listed alarm and writes the list once. `transform` returns whether it changed
    /// the alarm; the result says whether any did.
    @discardableResult
    func editAlarms(ids: [UUID], _ transform: (inout StrapAlarm) -> Bool) -> Bool {
        var changed = false
        for index in alarms.indices where ids.contains(alarms[index].id) {
            if transform(&alarms[index]) { changed = true }
        }
        if changed { alarmsEdited() }
        return changed
    }

    func undoSkip(id: UUID) {
        guard let index = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[index].skippedOccurrence = nil
        alarmsEdited()
    }

    /// The undo toast: put back only the alarms the action touched (a deleted one at `deletedIndex`).
    func restore(alarms previous: [StrapAlarm], deletedIndex: Int? = nil) {
        alarms = AlarmUndo.apply(previous, deletedIndex: deletedIndex, to: alarms)
        alarmsEdited()
    }

    private func alarmsEdited() {
        requestAlarmPermissionsOnce()
        refreshAlarms(reason: "list edited", trigger: .listEdit)
    }

    /// The first saved alarm is the moment the user can tell why we ask.
    private func requestAlarmPermissionsOnce() {
        guard !alarmBook.permissionsAsked else { return }
        alarmBook.permissionsAsked = true
        reminders.requestAuthorization()
        alarmMirror.requestAuthorization()
    }

    // MARK: - Ringing

    /// The user dismissed the ring screen. The strap's buzz is stopped by a double-tap on the strap (no stop
    /// command is allowed); this only silences the phone side.
    func stopRinging() {
        guard let occurrence = ringing else { return }
        ringing = nil
        alarmMirror.cancel(for: occurrence)
        live.append(log: Self.stamped("Alarm: ringing stopped on the phone"))
    }
}
