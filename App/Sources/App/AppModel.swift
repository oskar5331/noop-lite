import Foundation
import DebugLog
import Combine
import WhoopProtocol
import WhoopStore

/// App-wide model: owns the live state, the BLE engine and the read-side repository, and holds the
/// handful of user settings the MVP has (strap model, silent alarm).
///
/// noop-lite replacement for upstream's 2.7k-line `AppModel`. Kept from upstream: `logTimeFormatter` /
/// `stamped` (the strap-log line format), `scan`/`disconnect`, the alarm apply / re-arm wiring
/// (`applySmartAlarm`, `nextSmartAlarmDate`, the `connectSettled` + `disarmPending` re-apply and the daily
/// re-arm timer, #34/#730). Everything else (scoring, coach, imports, HealthKit, notifications, workouts,
/// source coordinator) is gone.
@MainActor
final class AppModel: ObservableObject {
    /// `HH:mm:ss`, matching `BLEManager.logTimeFormatter`, so every strap-log line reads the same.
    static let logTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    /// One of our own strap-log lines, stamped like the lines around it.
    static func stamped(_ line: String) -> String {
        "[\(logTimeFormatter.string(from: Date()))] \(line)"
    }

    static let selectedModelKey = "selectedWhoopModel"   // the key `WhoopModel.persisted` reads
    static let alarmEnabledKey = "noopLite.alarmEnabled"
    static let alarmMinutesKey = "noopLite.alarmMinutes"
    static let experimentsEnabledKey = "noopLite.experimentsEnabled"
    static let slotTestActiveUntilKey = "noopLite.slotTestActiveUntil"
    static let continuousSyncKey = "noopLite.continuousSync"
    static let liveMotionKey = "noopLite.liveMotion"
    static let broadcastHrKey = "noopLite.broadcastHr"
    static let alarmWeekdaysKey = "noopLite.alarmWeekdays"
    static let ringTrackerKey = "noopLite.ringTracker"
    static let stepGoalKey = "noopLite.stepGoal"
    static let defaultStepGoal = 10_000

    let live: LiveState
    let ble: BLEManager
    let repo: Repository
    /// Workout recording (Phase 1) and the Strap test's double-tap delay test.
    let workout: WorkoutRecorder
    /// Lock Screen / Dynamic Island banner while a workout records.
    let workoutLiveActivity: WorkoutLiveActivityController
    let doubleTapTest: DoubleTapTest
    private let doubleTapNotifier: DoubleTapNotifier

    /// The strap family the user pairs. noop-lite targets WHOOP 5.0, so that is the default.
    @Published var selectedModel: WhoopModel {
        didSet { UserDefaults.standard.set(selectedModel.rawValue, forKey: Self.selectedModelKey) }
    }
    @Published var alarmEnabled: Bool {
        didSet { UserDefaults.standard.set(alarmEnabled, forKey: Self.alarmEnabledKey) }
    }
    /// Wake time as minutes after local midnight.
    @Published var alarmMinutes: Int {
        didSet { UserDefaults.standard.set(alarmMinutes, forKey: Self.alarmMinutesKey) }
    }
    /// Alarm repeat days as `Calendar` weekdays (1 = Sunday … 7 = Saturday); never empty, all seven =
    /// every day. Passed to `nextSmartAlarmDate(minutes:weekdays:)`.
    @Published var alarmWeekdays: Set<Int> {
        didSet { UserDefaults.standard.set(AlarmDays.encode(alarmWeekdays), forKey: Self.alarmWeekdaysKey) }
    }
    /// What the ring around the heart rate on Now shows.
    @Published var ringTracker: RingTracker {
        didSet { UserDefaults.standard.set(ringTracker.rawValue, forKey: Self.ringTrackerKey) }
    }
    /// Daily step goal for the Steps ring.
    @Published var stepGoal: Int {
        didSet { UserDefaults.standard.set(stepGoal, forKey: Self.stepGoalKey) }
    }
    /// Settings → Experiments. Off by default; shows the Strap test screen (see StrapProbe.swift).
    @Published var experimentsEnabled: Bool {
        didSet { UserDefaults.standard.set(experimentsEnabled, forKey: Self.experimentsEnabledKey) }
    }
    /// While in the future, an Alarm slots test owns the strap's alarm slots: `applySmartAlarm` must not
    /// disable or re-arm (it would wipe the test slots). Persisted so a relaunch honours it too.
    @Published var slotTestActiveUntil: Date? = UserDefaults.standard.object(forKey: AppModel.slotTestActiveUntilKey) as? Date {
        didSet { UserDefaults.standard.set(slotTestActiveUntil, forKey: Self.slotTestActiveUntilKey) }
    }
    /// Fires at the slot test's end time to put the daily alarm back if the user never taps End test.
    var slotTestEndTimer: Timer?
    /// Continuous sync (the baseline): live heart rate + beat-to-beat stay on in the background too, so
    /// every beat is banked, and history is pulled every 5 minutes. On by default.
    @Published var continuousSync: Bool {
        didSet {
            UserDefaults.standard.set(continuousSync, forKey: Self.continuousSyncKey)
            ble.setKeepRealtimeForData(continuousSync)
            debugLogger?.record(.state, "continuous sync \(continuousSync ? "on" : "off")")
        }
    }
    /// Live mode extra: the strap's 100 Hz motion sensor streams while the app is open. On by default.
    @Published var liveMotion: Bool {
        didSet {
            UserDefaults.standard.set(liveMotion, forKey: Self.liveMotionKey)
            if appActive { liveMotion ? ble.startLiveMotion() : ble.stopLiveMotion() }
        }
    }
    /// Standard Bluetooth heart rate broadcast (a persistent strap setting). Off by default; written to
    /// the strap with a read-back when toggled, and re-applied on connect while on.
    @Published var broadcastHr: Bool {
        didSet {
            UserDefaults.standard.set(broadcastHr, forKey: Self.broadcastHrKey)
            ble.setBroadcastHr(broadcastHr)
        }
    }
    /// True while the app is in the foreground (Live mode).
    private(set) var appActive = false
    /// Paces the workout's clock tick, which strap frames and a foreground timer both drive.
    private var workoutTickThrottle = WorkoutTickThrottle()
    private var workoutClock: Timer?
    /// Double-taps the strap reported live since launch (Strap test screen readout).
    @Published var doubleTapCount = 0

    private var cancellables = Set<AnyCancellable>()
    private var alarmRearmTimer: Timer?

    init() {
        let d = UserDefaults.standard
        if d.string(forKey: Self.selectedModelKey) == nil {
            d.set(WhoopModel.whoop5mg.rawValue, forKey: Self.selectedModelKey)
        }
        selectedModel = d.string(forKey: Self.selectedModelKey).flatMap(WhoopModel.init(rawValue:)) ?? .whoop5mg
        alarmEnabled = d.bool(forKey: Self.alarmEnabledKey)
        alarmMinutes = d.object(forKey: Self.alarmMinutesKey) as? Int ?? 7 * 60
        alarmWeekdays = Self.loadAlarmWeekdays(d)
        ringTracker = Self.loadRingTracker(d)
        stepGoal = Self.loadStepGoal(d)
        experimentsEnabled = d.bool(forKey: Self.experimentsEnabledKey)
        continuousSync = d.object(forKey: Self.continuousSyncKey) as? Bool ?? true
        liveMotion = d.object(forKey: Self.liveMotionKey) as? Bool ?? true
        broadcastHr = d.bool(forKey: Self.broadcastHrKey)

        let live = LiveState()
        self.live = live
        let ble = BLEManager(state: live, deviceId: "my-whoop")
        self.ble = ble
        self.repo = Repository(deviceId: "my-whoop")
        let log: (String) -> Void = { live.append(log: Self.stamped($0)) }   // also lands in the debug log
        self.workout = WorkoutRecorder(
            store: nil, defaults: d, deviceId: { ble.deviceId },
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            setRealtime: { ble.setWorkoutWantsRealtime($0) }, buzz: { ble.buzzStrap(loops: $0, source: "Workout") },
            requestSync: { ble.syncNow() }, log: log)
        self.workoutLiveActivity = WorkoutLiveActivityController(log: log)
        self.doubleTapTest = DoubleTapTest(defaults: d)
        self.doubleTapNotifier = DoubleTapNotifier(log: log)
        // Continuous sync is the baseline: hold the live stream open from launch (didSet doesn't run in init).
        ble.setKeepRealtimeForData(continuousSync)

        // One store per process: BLEManager opens it (on Bluetooth poweredOn); the read side follows.
        ble.$openStore.compactMap { $0 }.sink { [weak self] store in
            guard let self else { return }
            self.repo.attach(store: store)
            self.repo.deviceId = self.ble.deviceId
            Task { await self.repo.refresh() }
            self.workout.attach(store: store)
            Task {   // a workout the app was killed in
                await self.workout.resume(now: Date())
                if self.workout.active == nil { self.workoutLiveActivity.endLeftovers() }
            }
        }.store(in: &cancellables)
        // Live HR drives the workout's max / rest timer; BLE notifications wake the app, so this also runs locked.
        live.$heartRate.sink { [weak self] bpm in self?.workout.tick(now: Date(), bpm: bpm) }.store(in: &cancellables)
        // Live Activity follows the recorder; iOS starts it only in the foreground (`enterLiveMode`).
        // Marks and rest timers re-publish `active`; the reducer turns an unchanged workout id into `.none`.
        // The sink reads the value it is handed, never `workout.active`: `$active` fires in willSet, so that
        // property still holds the previous workout (the activity started at End and ended at Start).
        workout.$active.dropFirst().sink { [weak self] state in
            guard let self else { return }
            switch LiveActivityIntent.onWorkoutChange(previousId: self.liveActivityWorkoutId, newId: state?.workoutId) {
            case .end: self.workoutLiveActivity.end()
            case .start:
                guard let state else { return }
                self.workoutLiveActivity.start(activity: state.activity, startedAt: state.startedAt, bpm: self.workout.currentBpm)
            case .none, .ensureRunning: break
            }
            self.liveActivityWorkoutId = state?.workoutId
            // The value handed in, not `workout.active` (willSet): the clock runs only while recording in the foreground.
            if state == nil { self.stopWorkoutClock() } else if self.appActive, self.workoutClock == nil { self.startWorkoutClock() }
        }.store(in: &cancellables)
        // Frames arrive while locked too, so the rest cues stay on time between HR samples.
        live.onFrameRouted = { [weak self] in self?.clockTick() }
        // Rest of a recorded workout: re-count its HR once the sync requested at End completes.
        live.$lastSyncedAt.dropFirst().removeDuplicates().sink { [weak self] _ in
            guard let self else { return }
            Task { await self.workout.historySyncCompleted(now: Date()) }
        }.store(in: &cancellables)
        workout.$currentBpm.sink { [weak self] bpm in self?.workoutLiveActivity.update(bpm: bpm) }.store(in: &cancellables)
        // #1303: the strap can re-key onto its serial identity; the read side follows it.
        ble.onSerialIdentityAdopted = { [weak self] serialId in
            guard let self else { return }
            self.repo.deviceId = serialId
            Task { await self.repo.refresh() }
        }
        // Each completed sync stamps lastSyncedAt; recompute the nights then.
        live.$lastSyncedAt.dropFirst().removeDuplicates().sink { [weak self] _ in
            guard let self else { return }
            Task {
                self.repo.deviceId = self.ble.deviceId
                await self.repo.refresh()
            }
        }.store(in: &cancellables)
        // Upstream #34 / #730: (re)apply the alarm once a connect has SETTLED (cmd-notify confirmed), never
        // mid-handshake; also re-send a dropped disarm. dropFirst skips the launch value.
        live.$connectSettled.dropFirst().sink { [weak self] _ in
            guard let self, self.alarmEnabled || self.ble.disarmPending else { return }
            self.applySmartAlarm()
        }.store(in: &cancellables)
        // Re-arm the next day's alarm the moment the strap reports it fired.
        live.onSmartAlarmFired = { [weak self] in
            guard let self, self.alarmEnabled else { return }
            self.applySmartAlarm()
        }
        // Live double-tap (FrameRouter dedups replays). Counted and logged so the Strap test screen can
        // answer "does a 5.0 report double-tap at all?"; then it marks an active workout and feeds the test.
        live.onDoubleTap = { [weak self] strapTs in self?.handleDoubleTap(strapTs: strapTs) }
        scheduleDailySmartAlarmRearm()
        startDebugLog()
    }

    /// Last workout id the Live Activity was told about (nil = none open).
    private var liveActivityWorkoutId: Int64?

    /// Feeds the recorder's clock (rest cues) without a heart rate; throttled, only while a workout records.
    private func clockTick() {
        guard workout.active != nil else { return }
        let now = Date()
        guard workoutTickThrottle.shouldRun(now: now) else { return }
        workout.tick(now: now, bpm: nil)
    }

    private func handleDoubleTap(strapTs: Int?) {
        let now = Date()
        doubleTapCount += 1
        live.append(log: Self.stamped("Probe: DOUBLE_TAP received (#\(doubleTapCount) this run)"))
        if workout.active != nil {
            Task { await workout.mark(source: .strap, strapTs: strapTs, now: now) }
        }
        guard doubleTapTest.isOn else { return }
        let number = doubleTapTest.record(strapTs: strapTs, receivedAt: now)
        doubleTapNotifier.post(number: number) { [weak self] notifiedAt in
            guard let self else { return }
            self.doubleTapTest.noteNotified(number: number, at: notifiedAt)
            if let line = self.doubleTapTest.tapLogLine(number: number) {
                self.live.append(log: Self.stamped(line))
            }
            self.live.append(log: Self.stamped(self.doubleTapTest.summaryLogLine))
        }
    }

    /// The switch turned on: ask for notification permission now, and log it.
    func setDoubleTapTest(_ on: Bool) {
        doubleTapTest.isOn = on
        live.append(log: Self.stamped("Probe: Double-tap test \(on ? "on" : "off")"))
        if on { doubleTapNotifier.requestAuthorization() }
    }

    /// The Reset button: forget this run's taps and say so in the strap log.
    func resetDoubleTapTest() {
        doubleTapTest.reset()
        live.append(log: Self.stamped("Probe: Double-tap test reset"))
    }

    /// Debug log (Strap test → Debug): persistent per-launch files plus state lines on link changes.
    private func startDebugLog() {
        guard let logger = DebugLogger.makeDefault() else { return }
        live.debugLogger = logger
        live.$connected.dropFirst().removeDuplicates().sink { [weak self] up in
            guard let self else { return }
            logger.record(.state, up ? "link up" : "link down")
            if !up { logger.flush() }
        }.store(in: &cancellables)
        live.$connectSettled.dropFirst().sink { [weak self] _ in
            guard let self else { return }
            logger.record(.state, self.strapInfoLine(logger))
        }.store(in: &cancellables)
    }

    // MARK: - Live mode (app in the foreground)

    /// The 0.25 s clock behind the rest cues; invalidates first so it can never run twice.
    private func startWorkoutClock() {
        workoutClock?.invalidate()
        workoutClock = Timer.scheduledTimer(withTimeInterval: WorkoutTickThrottle.timerIntervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.clockTick() }
        }
    }

    private func stopWorkoutClock() {
        workoutClock?.invalidate()
        workoutClock = nil
    }

    /// The app came to the foreground: ask for the full live stream, plus motion if enabled.
    func enterLiveMode() {
        appActive = true
        ble.startRealtime()
        if liveMotion { ble.startLiveMotion() }
        if LiveActivityIntent.onForeground(workoutId: workout.active?.workoutId) == .ensureRunning,
           let state = workout.active {
            workoutLiveActivity.ensureRunning(activity: state.activity, startedAt: state.startedAt, bpm: workout.currentBpm)
        }
        if workout.active != nil { startWorkoutClock() }
        debugLogger?.record(.state, "live mode on (motion \(liveMotion ? "on" : "off"))")
    }

    /// The app left the foreground: drop the heavy streams. Continuous sync keeps HR + R-R flowing.
    func exitLiveMode() {
        appActive = false
        stopWorkoutClock()
        ble.stopLiveMotion()
        ble.stopRealtime()
        debugLogger?.record(.state, "live mode off")
    }

    // MARK: - Strap

    /// Start scanning for (and connect to) a strap of the chosen model.
    func scan(model: WhoopModel? = nil) {
        let chosen = model ?? selectedModel
        if chosen != selectedModel { selectedModel = chosen }
        ble.connect(model: chosen)
    }

    func disconnect() { ble.disconnect() }

    /// Release the strap entirely: stop auto-reconnect and forget its identity (upstream "Remove").
    func forgetStrap() { ble.forgetDevice(nil) }

    func syncNow() { ble.syncNow() }

    func buzz() { ble.buzzStrapOnce() }

    /// Alarm → Test buzz: a single pulse over the same acked notify buzz the Strap test uses.
    func testBuzz() { ble.buzzStrap(loops: 1) }

    // MARK: - Silent alarm

    /// Persisted alarm repeat days (missing or malformed → every day).
    nonisolated static func loadAlarmWeekdays(_ d: UserDefaults) -> Set<Int> {
        AlarmDays.decode(d.object(forKey: alarmWeekdaysKey))
    }

    nonisolated static func loadRingTracker(_ d: UserDefaults) -> RingTracker {
        d.string(forKey: ringTrackerKey).flatMap(RingTracker.init(rawValue:)) ?? .steps
    }

    nonisolated static func loadStepGoal(_ d: UserDefaults) -> Int {
        let v = d.integer(forKey: stepGoalKey)
        return v > 0 ? v : defaultStepGoal
    }

    /// The next instant the alarm will fire with the current settings (nil when off).
    var nextAlarmDate: Date? {
        guard alarmEnabled else { return nil }
        return Self.nextSmartAlarmDate(minutes: alarmMinutes, weekdays: alarmWeekdays)
    }

    /// Arm (or disarm) the strap's firmware alarm from the current settings. Upstream `applySmartAlarm`
    /// minus per-day overrides and the backup phone notification.
    func applySmartAlarm() {
        if AlarmSlotTestPlan.isActive(until: slotTestActiveUntil, now: Date()) {
            live.append(log: Self.stamped("Alarm: daily alarm not applied, an alarm slot test is running"))
            return
        }
        guard alarmEnabled else {
            ble.disableStrapAlarm()
            return
        }
        guard let next = Self.nextSmartAlarmDate(minutes: alarmMinutes, weekdays: alarmWeekdays) else {
            ble.disableStrapAlarm()
            return
        }
        ble.armStrapAlarm(at: next)
    }

    /// The next strictly-future local time at `minutes` after midnight on an allowed weekday (empty =
    /// every day). Copied from upstream unchanged (minus per-day overrides).
    nonisolated static func nextSmartAlarmDate(minutes: Int,
                                               weekdays: Set<Int>,
                                               from now: Date = Date(),
                                               calendar cal: Calendar = .current) -> Date? {
        let valid = weekdays.filter { (1...7).contains($0) }
        if !weekdays.isEmpty && valid.isEmpty { return nil }
        for offset in 0...7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: now) else { continue }
            let dow = cal.component(.weekday, from: day)
            if !weekdays.isEmpty && !valid.contains(dow) { continue }
            let hour = minutes / 60
            let minute = minutes % 60
            guard let fire = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { continue }
            if fire <= now { continue }
            return fire
        }
        return nil
    }

    /// The firmware alarm is one absolute instant with no recurrence; re-arm daily so a strap that stays
    /// connected keeps waking the user after day one (upstream).
    private func scheduleDailySmartAlarmRearm() {
        alarmRearmTimer?.invalidate()
        let cal = Calendar.current
        guard let firstFire = cal.nextDate(after: Date(),
                                           matching: DateComponents(hour: 0, minute: 1, second: 0),
                                           matchingPolicy: .nextTime) else { return }
        let timer = Timer(fire: firstFire, interval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.applySmartAlarm() }
        }
        RunLoop.main.add(timer, forMode: .common)
        alarmRearmTimer = timer
    }

    // MARK: - Log

    /// The shareable strap log (PII-scrubbed as it is appended), written to a temp file for ShareLink.
    func exportLogFile() throws -> URL {
        // Prefer the on-disk log: it keeps earlier launches too, not just this run.
        if let logger = live.debugLogger { return try logger.exportFile(summary: debugSnapshotLines()) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("noop-lite-strap-log.txt")
        try Data(live.exportableLogText().utf8).write(to: url, options: .atomic)
        return url
    }
}
