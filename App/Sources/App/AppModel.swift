import Foundation
import DebugLog
import Combine
import WhoopProtocol
import WhoopStore

/// App-wide model: owns the live state, the BLE engine and the read-side repository, and holds the
/// handful of user settings the MVP has (strap model, alarm list).
///
/// noop-lite replacement for upstream's 2.7k-line `AppModel`. Kept from upstream: `logTimeFormatter` /
/// `stamped` (the strap-log line format), `scan`/`disconnect`, `nextSmartAlarmDate` and the `connectSettled` +
/// `disarmPending` re-apply (#34/#730; the alarm list itself is in `AppModel+Alarms.swift`). Everything else (scoring, coach, imports, HealthKit, notifications, workouts,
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
    static let experimentsEnabledKey = "noopLite.experimentsEnabled"
    static let slotTestActiveUntilKey = "noopLite.slotTestActiveUntil"
    /// The old "Live HR in background" switch; no longer read (see `LiveHrMode.defaultsKey`).
    static let continuousSyncKey = "noopLite.continuousSync"
    static let strapOffReminderKey = "noopLite.strapOffReminder"
    static let strapOffDelayKey = "noopLite.strapOffDelayMinutes"
    static let chargedAlertKey = "noopLite.alert.charged"
    static let lowBatteryAlertKey = "noopLite.alert.lowBattery"
    static let liveMotionKey = "noopLite.liveMotion"
    static let broadcastHrKey = "noopLite.broadcastHr"
    static let alarmWeekdaysKey = AlarmBook.legacyWeekdaysKey
    static let ringTrackerKey = "noopLite.ringTracker"
    static let stepGoalKey = "noopLite.stepGoal"
    static let defaultStepGoal = 10_000

    /// The running model, for App Intents (Shortcuts) that run in this process without a scene reference.
    /// Upstream `AppModel.shared` (#42). Weak: the app's `@StateObject` owns it.
    static weak var shared: AppModel?
    /// When this model (so, near enough, this process) was created; the test card logs its age.
    let createdAt = Date()
    /// True once the app has been on screen in this process (test card launch diagnosis).
    private(set) var everForeground = false

    let live: LiveState
    let ble: BLEManager
    let repo: Repository
    /// Workout recording (Phase 1) and the Strap test's double-tap delay test.
    let workout: WorkoutRecorder
    /// Lock Screen / Dynamic Island banner while a workout records.
    let workoutLiveActivity: WorkoutLiveActivityController
    let doubleTapTest: DoubleTapTest
    /// Debug log › Options › Floating Mark button (off by default).
    let floatingMark: FloatingMarkSettings
    /// BGAppRefreshTask + background-task assertions around background offloads, and their log.
    let backgroundSync: BackgroundSync
    /// Battery: lines at every sync and the Debug log battery test.
    let battery: BatteryMonitor
    private let doubleTapNotifier: DoubleTapNotifier

    /// The strap family the user pairs. noop-lite targets WHOOP 5.0, so that is the default.
    @Published var selectedModel: WhoopModel {
        didSet { UserDefaults.standard.set(selectedModel.rawValue, forKey: Self.selectedModelKey) }
    }
    /// The alarm list; every change is saved and then loaded into the strap by `refreshAlarms`.
    @Published var alarms: [StrapAlarm] {
        didSet { alarmBook.saveAlarms(alarms) }
    }
    /// What was last sent to the strap: recorded when the writes go out, confirmed or not (see `alarmWrite`).
    /// Written only by `AppModel+Alarms` and the probes.
    @Published var loadedAlarms: LoadedAlarms? {
        didSet { alarmBook.saveLoaded(loadedAlarms) }
    }
    /// Whether the strap acknowledged the last alarm writes. Written only by `AppModel+Alarms`.
    @Published var alarmWrite: AlarmWriteConfirmation {
        didSet { if alarmWrite.state != oldValue.state { alarmBook.saveWriteState(alarmWrite.state) } }
    }
    /// Fails the pending alarm write after `AlarmWriteConfirmation.confirmTimeoutSeconds`.
    var alarmConfirmTimer: Timer?
    /// The strap alarm that is ringing now (event 57 arrived live); cleared by `stopRinging()`, or by
    /// `AlarmAftermath.ringing` once its ring window (`AlarmAftermath.ringingWindowSeconds`) is over.
    @Published var ringing: AlarmOccurrence?
    /// A full rewrite is owed: a connect or the sync button asked while the ring guard or a dropped link held it
    /// back, or the last write was not confirmed. Kept until a write goes out, so the retry isn't lost when it
    /// finds the plan unchanged.
    var alarmRewritePending = false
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
    /// While in the future, an Alarm slots test owns the strap's alarm slots: `refreshAlarms` must not
    /// disable or re-arm (it would wipe the test slots). Persisted so a relaunch honours it too.
    @Published var slotTestActiveUntil: Date? = UserDefaults.standard.object(forKey: AppModel.slotTestActiveUntilKey) as? Date {
        didSet { UserDefaults.standard.set(slotTestActiveUntil, forKey: Self.slotTestActiveUntilKey) }
    }
    /// Fires at the slot test's end time to put the alarm list back if the user never taps Restore.
    var slotTestEndTimer: Timer?
    /// Settings → Live heart rate (`LiveHrMode`). Always holds live heart rate + beat-to-beat on in the
    /// background too, so every beat is banked. Auto releases the stream when the app leaves the
    /// foreground (`exitLiveMode`) and `enterLiveMode` re-arms it on return; history still syncs on strap
    /// events, reconnects and background refresh. Auto also pauses the standard 0x2A37 heart rate in the
    /// background (`StandardHRPause`), so the app can sleep. Auto by default.
    @Published var liveHrMode: LiveHrMode {
        didSet {
            guard liveHrMode != oldValue else { return }   // re-tapping the selected segment
            UserDefaults.standard.set(liveHrMode.rawValue, forKey: LiveHrMode.defaultsKey)
            ble.setKeepRealtimeForData(liveHrMode.keepsLiveInBackground)
            applyStandardHRPause(workoutRecording: workout.active != nil)
            debugLogger?.record(.state, "live heart rate \(liveHrMode.rawValue)")
            battery.liveHrChanged(liveHr: liveHrWanted(workoutRecording: workout.active != nil))
        }
    }
    /// Settings → Notifications: remind when the strap has been off the wrist for `strapOffDelayMinutes`.
    @Published var strapOffReminderOn: Bool {
        didSet {
            UserDefaults.standard.set(strapOffReminderOn, forKey: Self.strapOffReminderKey)
            if strapOffReminderOn { strapOffReminder.requestAuthorization() }
            strapOffReminder.refresh(now: Date())
        }
    }
    /// Settings → Notifications: "Strap charged" at 100% and "Strap battery low" at 15% (`BatteryAlerts`).
    @Published var chargedAlertOn: Bool {
        didSet {
            UserDefaults.standard.set(chargedAlertOn, forKey: Self.chargedAlertKey)
            if chargedAlertOn { strapOffReminder.requestAuthorization() }
        }
    }
    @Published var lowBatteryAlertOn: Bool {
        didSet {
            UserDefaults.standard.set(lowBatteryAlertOn, forKey: Self.lowBatteryAlertKey)
            if lowBatteryAlertOn { strapOffReminder.requestAuthorization() }
        }
    }
    /// Notifications are off for the app in iOS Settings; refreshed at launch, on each return to the
    /// foreground (the user may have come back from iOS Settings; the permission alert also passes through
    /// inactive and back to active, so its answer lands here too).
    @Published private(set) var notificationsBlocked = false
    @Published var strapOffDelayMinutes: Int {
        didSet {
            UserDefaults.standard.set(strapOffDelayMinutes, forKey: Self.strapOffDelayKey)
            strapOffReminder.refresh(now: Date())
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

    var cancellables = Set<AnyCancellable>()
    let alarmBook: AlarmBook
    let reminders: Reminders
    let strapOffReminder: StrapOffReminder
    let batteryAlerts: BatteryAlerts
    let alarmMirror: AlarmMirror
    /// One timer for the next time the alarms need a look (guard window end or just after a held alarm fires).
    var alarmWakeTimer: Timer?
    var alarmObservers: [NSObjectProtocol] = []

    init() {
        let d = UserDefaults.standard
        if d.string(forKey: Self.selectedModelKey) == nil {
            d.set(WhoopModel.whoop5mg.rawValue, forKey: Self.selectedModelKey)
        }
        selectedModel = d.string(forKey: Self.selectedModelKey).flatMap(WhoopModel.init(rawValue:)) ?? .whoop5mg
        ringTracker = Self.loadRingTracker(d)
        stepGoal = Self.loadStepGoal(d)
        experimentsEnabled = d.bool(forKey: Self.experimentsEnabledKey)
        liveHrMode = LiveHrMode.load(d)
        liveMotion = d.object(forKey: Self.liveMotionKey) as? Bool ?? true
        broadcastHr = d.bool(forKey: Self.broadcastHrKey)
        strapOffReminderOn = d.object(forKey: Self.strapOffReminderKey) as? Bool ?? true
        strapOffDelayMinutes = d.object(forKey: Self.strapOffDelayKey) as? Int ?? StrapOffReminderPlan.defaultDelayMinutes
        chargedAlertOn = d.object(forKey: Self.chargedAlertKey) as? Bool ?? true
        lowBatteryAlertOn = d.object(forKey: Self.lowBatteryAlertKey) as? Bool ?? true

        let live = LiveState()
        self.live = live
        let alarmLog: (String) -> Void = { live.append(log: Self.stamped($0)) }
        let book = AlarmBook(defaults: d, log: alarmLog)
        self.alarmBook = book
        alarms = book.loadAlarms()
        loadedAlarms = book.loadLoaded()
        let restoredWrite = AlarmWriteConfirmation(restoring: book.loadWriteState())
        alarmWrite = restoredWrite
        if case .failed(let reason) = restoredWrite.state {
            alarmRewritePending = AlarmWriteConfirmation.shouldRewrite(afterFailure: reason)
        }
        reminders = Reminders(center: SystemReminderCenter(log: alarmLog), defaults: d, log: alarmLog)
        let offKey = Self.strapOffReminderKey, delayKey = Self.strapOffDelayKey
        strapOffReminder = StrapOffReminder(center: SystemReminderCenter(log: alarmLog), settings: {
            (d.object(forKey: offKey) as? Bool ?? true,
             d.object(forKey: delayKey) as? Int ?? StrapOffReminderPlan.defaultDelayMinutes)
        }, log: alarmLog)
        let chargedKey = Self.chargedAlertKey, lowKey = Self.lowBatteryAlertKey
        batteryAlerts = BatteryAlerts(center: SystemReminderCenter(log: alarmLog), defaults: d, settings: {
            (d.object(forKey: chargedKey) as? Bool ?? true, d.object(forKey: lowKey) as? Bool ?? true)
        }, log: alarmLog)
        alarmMirror = AlarmMirror(defaults: d, log: alarmLog)
        let ble = BLEManager(state: live, deviceId: "my-whoop")
        self.ble = ble
        self.repo = Repository(deviceId: "my-whoop")
        let log: (String) -> Void = { live.append(log: Self.stamped($0)) }   // also lands in the debug log
        self.workout = WorkoutRecorder(
            store: nil, defaults: d, deviceId: { ble.deviceId },
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            setRealtime: { ble.setWorkoutWantsRealtime($0) }, buzz: { ble.buzzStrap(loops: $0, source: "Workout") },
            shortBuzz: { ble.playCustomHaptic(MaverickHaptics.shortBuzzSteps, source: "Workout") },
            requestSync: { ble.syncNow() }, log: log)
        self.workoutLiveActivity = WorkoutLiveActivityController(log: log)
        self.doubleTapTest = DoubleTapTest(defaults: d)
        self.floatingMark = FloatingMarkSettings(defaults: d)
        self.doubleTapNotifier = DoubleTapNotifier(log: log)
        let battery = BatteryMonitor(defaults: d, live: live, log: log)
        self.battery = battery
        self.backgroundSync = BackgroundSync(ble: ble, live: live) { LiveHrMode.load(d).keepsLiveInBackground }
        backgroundSync.onSyncEnded = { [weak self] in
            guard let self else { return }
            self.battery.syncEnded(liveHr: self.liveHrWanted(workoutRecording: self.workout.active != nil), mode: self.liveHrMode)
        }
        // Always holds the live stream open from launch (didSet doesn't run in init).
        ble.setKeepRealtimeForData(liveHrMode.keepsLiveInBackground)
        // Strap-off reminder: live wrist changes, banked ones caught up from history, and charging.
        live.onWristChange = { [weak self] on in self?.strapOffReminder.wrist(on: on, at: Date()) }
        live.onBankedWristEvent = { [weak self] on, at in self?.strapOffReminder.bankedWrist(on: on, at: at) }
        live.$lastSyncedAt.dropFirst().removeDuplicates().sink { [weak self] _ in
            guard let self, let worn = self.strapOffReminder.historySyncCompleted(now: Date()) else { return }
            // The live wrist handler fires only on a change of `worn`; keep it in step with what history showed.
            self.live.worn = worn
        }.store(in: &cancellables)
        live.$charging.removeDuplicates().sink { [weak self] value in
            self?.strapOffReminder.charging(value, at: Date())
        }.store(in: &cancellables)
        // Battery alerts follow each new strap reading (whole percent, so a tenths wobble doesn't re-run it).
        live.$batteryPct.compactMap { $0.map { Int($0.rounded()) } }.removeDuplicates().sink { [weak self] pct in
            guard let self else { return }
            self.batteryAlerts.update(pct: pct, charging: self.live.charging, now: Date())
        }.store(in: &cancellables)
        // On by default, so ask once at launch (iOS shows the prompt only the first time).
        if strapOffReminderOn || chargedAlertOn || lowBatteryAlertOn { strapOffReminder.requestAuthorization() }
        refreshNotificationPermission()
        // A background launch (Bluetooth restore, refresh) never runs exitLiveMode, so apply the pause now.
        applyStandardHRPause(workoutRecording: false)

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
            self.applyStandardHRPause(workoutRecording: state != nil)
            self.battery.liveHrChanged(liveHr: self.liveHrWanted(workoutRecording: state != nil))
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
        installAlarmTriggers()
        // Live double-tap (FrameRouter dedups replays). Counted and logged so the Strap test screen can
        // answer "does a 5.0 report double-tap at all?"; then it marks an active workout and feeds the test.
        live.onDoubleTap = { [weak self] strapTs in self?.handleDoubleTap(strapTs: strapTs) }
        startDebugLog()
        AppModel.shared = self
        TestCardController.drainPending(into: self)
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
        // Event 57 is not reliable live on the 5.0, so a double-tap stops the phone backup of the alarm that is
        // about to ring or just rang, whether or not `ringing` was set.
        if let rung = AlarmFiredMatch.occurrence(in: loadedAlarms, now: now) { alarmMirror.cancel(for: rung) }
        alarmMirror.cancelFired(now: now)
        if ringing != nil { stopRinging() }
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

    func refreshNotificationPermission() {
        SystemReminderCenter(log: { _ in }).notificationsBlocked { blocked in
            Task { @MainActor [weak self] in self?.notificationsBlocked = blocked }
        }
    }

    /// The app came to the foreground: ask for the full live stream, plus motion if enabled.
    func enterLiveMode() {
        appActive = true
        everForeground = true
        applyStandardHRPause(workoutRecording: workout.active != nil)
        TestCardController.endExpired(model: self)
        ble.startRealtime()
        if liveMotion { ble.startLiveMotion() }
        refreshAlarms(reason: "app foreground")
        refreshNotificationPermission()
        if LiveActivityIntent.onForeground(workoutId: workout.active?.workoutId) == .ensureRunning,
           let state = workout.active {
            workoutLiveActivity.ensureRunning(activity: state.activity, startedAt: state.startedAt, bpm: workout.currentBpm)
        }
        if workout.active != nil { startWorkoutClock() }
        battery.liveHrChanged(liveHr: true)
        debugLogger?.record(.state, "live mode on (motion \(liveMotion ? "on" : "off"))")
    }

    /// The app left the foreground: drop the heavy streams. Continuous sync keeps HR + R-R flowing.
    func exitLiveMode() {
        appActive = false
        stopWorkoutClock()
        ble.stopLiveMotion()
        ble.stopRealtime()
        applyStandardHRPause(workoutRecording: workout.active != nil)
        battery.liveHrChanged(liveHr: liveHrWanted(workoutRecording: workout.active != nil))
        debugLogger?.record(.state, "live mode off")
    }

    /// Live heart rate wanted right now (Battery log, battery test live hours); see `LiveHrMode`.
    func liveHrWanted(workoutRecording: Bool) -> Bool {
        liveHrMode.liveHrWanted(appActive: appActive, workoutRecording: workoutRecording)
    }

    /// Debug log › Battery test Start / End.
    func startBatteryTest() {
        battery.start(liveHr: liveHrWanted(workoutRecording: workout.active != nil), mode: liveHrMode)
    }

    func endBatteryTest() {
        battery.end(liveHr: liveHrWanted(workoutRecording: workout.active != nil), mode: liveHrMode)
    }

    /// Takes `workoutRecording` from the caller because the workout sink runs in willSet (see above).
    private func applyStandardHRPause(workoutRecording: Bool) {
        ble.setStandardHRPaused(StandardHRPause.shouldPause(
            appActive: appActive, liveHrInBackground: liveHrMode.keepsLiveInBackground, workoutRecording: workoutRecording))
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

    func checkHistoryLicense() { ble.checkHistoryLicenseNow() }

    func buzz() { ble.buzzStrapOnce() }

    /// Alarm → Test buzz: a single pulse over the same acked notify buzz the Strap test uses.
    func testBuzz() { ble.buzzStrap(loops: 1) }

    // MARK: - Settings loaders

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
