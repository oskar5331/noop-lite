import Foundation
import Combine
import WhoopProtocol
import WhoopStore

/// Records one workout at a time: start / mark / rest timer / end, and resume after the app is killed.
/// Everything the strap or the store does goes through injected closures so tests run without
/// CoreBluetooth. No SwiftUI: the workout screens read the published state.
@MainActor
final class WorkoutRecorder: ObservableObject {
    /// Pulse counts the workout sends to the strap. Each is clamped again by `cappedPulses`, because a
    /// x8 buzz left a WHOOP 5.0 buzzing continuously and the 5/MG has no confirmed stop command.
    static let startBuzzPulses = 1
    static let endBuzzPulses = 2
    static let restEndBuzzPulses = RestCueSchedule.finalPulses

    /// More than any realistic workout stores at 1 Hz (10 h = 36 000), so the facts see every sample.
    static let factsSampleLimit = 100_000

    enum MarkSource: String {
        case button
        case strap
    }

    /// Never more than the Strap test's own cap, whatever a caller passes.
    static func cappedPulses(_ pulses: Int) -> Int {
        min(max(pulses, 1), StrapProbe.maxBuzzLoops)
    }

    @Published private(set) var active: ActiveWorkoutState?
    @Published private(set) var markCount = 0
    @Published private(set) var maxBpm: Int?
    @Published private(set) var currentBpm: Int?
    @Published private(set) var restRemaining: TimeInterval?

    private var store: WhoopStore?
    private let defaults: UserDefaults
    private let deviceId: () -> String
    private let appVersion: String?
    private let setRealtime: (Bool) -> Void
    private let buzz: (Int) -> Void
    /// One short buzz for the rest countdown's warn cues (see `MaverickHaptics.shortBuzzSteps`).
    private let shortBuzz: () -> Void
    private let requestSync: () -> Void
    private let log: (String) -> Void
    /// Set while a start is awaiting the store, so a double tap on Start cannot open two workouts.
    private var starting = false
    /// The HR re-count owed after the End sync (nil when none is waiting).
    private var pendingRecount: PostSyncRecount?

    init(store: WhoopStore?, defaults: UserDefaults, deviceId: @escaping () -> String, appVersion: String? = nil,
         setRealtime: @escaping (Bool) -> Void, buzz: @escaping (Int) -> Void,
         shortBuzz: @escaping () -> Void = {},
         requestSync: @escaping () -> Void, log: @escaping (String) -> Void) {
        self.store = store
        self.defaults = defaults
        self.deviceId = deviceId
        self.appVersion = appVersion
        self.setRealtime = setRealtime
        self.buzz = buzz
        self.shortBuzz = shortBuzz
        self.requestSync = requestSync
        self.log = log
    }

    /// The store opens after launch (on Bluetooth power-on); the app model hands it over then.
    func attach(store: WhoopStore) { self.store = store }

    private var liveSetup: WorkoutSetup { active?.setup ?? WorkoutSetup.load(defaults) }

    // MARK: - Start

    func start(setup: WorkoutSetup, activity: String?, now: Date) async {
        guard active == nil, !starting else {
            log("Workout: start ignored, one is already recording")
            return
        }
        guard setup.canStart else {
            log("Workout: start refused, the rest timer needs a duration")
            return
        }
        guard let store else {
            log("Workout: start refused, the store is not open yet")
            return
        }
        starting = true
        defer { starting = false }
        do {
            let id = try await store.startWorkout(
                deviceId: deviceId(), activity: activity, placement: setup.placement.rawValue,
                heavyData: setup.heavyData, startedAt: Self.seconds(now), appVersion: appVersion)
            let state = ActiveWorkoutState(workoutId: id, startedAt: now, activity: activity,
                                           placement: setup.placement, restTimer: RestTimer(), setup: setup)
            adopt(state, marks: 0)
            maxBpm = nil
            setup.save(defaults)
            if let activity { WorkoutRecents.recordSelection(activity, in: defaults) }
            setRealtime(true)
            if setup.buzzOnStartEnd { buzz(Self.cappedPulses(Self.startBuzzPulses)) }
            log("Workout: start #\(id) \(activity ?? "quick start") \(setup.placement.rawValue)")
        } catch {
            log("Workout: start failed: \(error)")
        }
    }

    // MARK: - Marks

    func mark(source: MarkSource, strapTs: Int?, now: Date) async {
        guard var state = active, let store else { return }
        let setup = liveSetup
        if source == .strap, !setup.doubleTapMarks {
            log("Workout: strap mark ignored, double-tap marks are off for this workout")
            return
        }
        do {
            try await store.addWorkoutMark(workoutId: state.workoutId, tsMs: Self.milliseconds(now),
                                           source: source.rawValue, strapTs: strapTs)
        } catch {
            log("Workout: mark failed: \(error)")
            return
        }
        guard active?.workoutId == state.workoutId else { return }   // ended while the write was in flight
        markCount += 1
        if setup.restTimerOn, let restSeconds = setup.restSeconds {
            state.restTimer.start(at: now, seconds: restSeconds)
        }
        update(state, now: now)
        log("Workout: mark #\(markCount) \(source.rawValue)\(state.restTimer.startedAt == nil ? "" : ", rest timer restarted")")
    }

    // MARK: - Live tick

    /// Call on every live HR sample, on strap frames and from the app's 0.25 s timer (bpm nil), so rest cues
    /// land on time even when HR samples have gaps.
    func tick(now: Date, bpm: Int?) {
        if let bpm {
            currentBpm = bpm
            if active != nil { maxBpm = max(maxBpm ?? bpm, bpm) }
        }
        expirePendingRecount(now: now)
        guard var state = active else { return }
        let remaining = Self.wholeSeconds(state.restTimer.remaining(now: now))
        if restRemaining != remaining { restRemaining = remaining }   // publishes once a second at most
        if let cue = state.restTimer.nextCue(now: now) {
            update(state, now: now)
            if cue.pulses == RestCueSchedule.warnPulses {
                // Warn cues are 1 s apart near the end: a short buzz is done before the next one arrives.
                shortBuzz()
                log("Workout: rest cue \(cue.remainingSeconds) s, short buzz")
            } else {
                let pulses = Self.cappedPulses(cue.pulses)
                buzz(pulses)
                log("Workout: rest cue \(cue.remainingSeconds) s, buzz x\(pulses)")
            }
        }
    }

    // MARK: - End

    /// `syncInProgress`: a history sync was already running when End was pressed. It may have started
    /// before the workout's last samples were on the strap, so the re-count waits for the next one.
    func end(now: Date, syncInProgress: Bool = false) async {
        guard let state = active, let store else { return }
        let endedAt = Self.seconds(now)
        do {
            try await store.endWorkout(id: state.workoutId, endedAt: endedAt)
        } catch {
            log("Workout: end failed, still recording: \(error)")
            return
        }
        setRealtime(false)
        if state.setup?.buzzOnStartEnd ?? false { buzz(Self.cappedPulses(Self.endBuzzPulses)) }
        ActiveWorkoutState.clear(from: defaults)
        active = nil
        restRemaining = nil
        pendingRecount = PostSyncRecount(workoutId: state.workoutId, startedAt: Self.seconds(state.startedAt),
                                         endedAt: endedAt, requestedAt: now,
                                         requiredCompletions: PostSyncRecount.completions(syncInProgress: syncInProgress))
        requestSync()
        log("Workout: end #\(state.workoutId), \(markCount) marks")
        if let facts = await facts(from: Self.seconds(state.startedAt), to: endedAt, store: store) {
            log(facts.logLine)
        }
    }

    private func facts(from start: Int, to end: Int, store: WhoopStore) async -> WorkoutFacts? {
        do {
            let samples = try await store.hrSamples(deviceId: deviceId(), from: start, to: end,
                                                    limit: Self.factsSampleLimit)
            return WorkoutFacts.compute(samples)
        } catch {
            log("Workout: HR facts unavailable: \(error)")
            return nil
        }
    }

    // MARK: - Re-count after the End sync

    /// A history sync finished. The first one after End (the second when one was already running at End) has delivered the strap's stored HR for the workout,
    /// which the facts logged at End could not see: re-read and log them once.
    func historySyncCompleted(now: Date) async {
        expirePendingRecount(now: now)
        guard var pending = pendingRecount, let store else { return }
        guard pending.recordCompletion() else {
            pendingRecount = pending
            return
        }
        pendingRecount = nil
        if let facts = await facts(from: pending.startedAt, to: pending.endedAt, store: store) {
            log("Workout: #\(pending.workoutId) after sync: \(facts.summary)")
        }
    }

    private func expirePendingRecount(now: Date) {
        guard let pending = pendingRecount, pending.isExpired(now: now) else { return }
        pendingRecount = nil
        log("Workout: #\(pending.workoutId) after-sync re-count timed out, no sync completed in \(Int(PostSyncRecount.timeoutSeconds)) s")
    }

    // MARK: - Resume

    /// On launch: pick up the workout the store still has open (the app was killed mid-workout).
    func resume(now: Date) async {
        guard active == nil, let store else { return }
        do {
            guard let open = try await store.openWorkout() else {
                if ActiveWorkoutState.load(from: defaults) != nil {
                    ActiveWorkoutState.clear(from: defaults)
                    log("Workout: dropped a leftover snapshot, no open workout")
                }
                return
            }
            let marks = try await store.workoutMarks(workoutId: open.id).count
            guard active == nil else { return }
            adopt(snapshotOrRebuilt(for: open), marks: marks)
            maxBpm = nil
            setRealtime(true)
            log("Workout: resumed #\(open.id) after app restart")
        } catch {
            log("Workout: resume failed: \(error)")
        }
    }

    /// The snapshot when it belongs to this workout; otherwise a state rebuilt from the record with the
    /// rest timer off (the countdown lives only in the snapshot).
    private func snapshotOrRebuilt(for record: WorkoutRecord) -> ActiveWorkoutState {
        if let snapshot = ActiveWorkoutState.load(from: defaults), snapshot.workoutId == record.id {
            return snapshot
        }
        var setup = WorkoutSetup.load(defaults)
        setup.placement = WorkoutPlacement(rawValue: record.placement) ?? setup.placement
        setup.heavyData = record.heavyData
        setup.restTimerOn = false
        return ActiveWorkoutState(workoutId: record.id, startedAt: Date(timeIntervalSince1970: TimeInterval(record.startedAt)),
                                  activity: record.activity, placement: setup.placement,
                                  restTimer: RestTimer(), setup: setup)
    }

    // MARK: - State

    private func adopt(_ state: ActiveWorkoutState, marks: Int) {
        markCount = marks
        update(state, now: state.startedAt)
        restRemaining = nil
    }

    /// Publishes `state` and persists it for resume.
    private func update(_ state: ActiveWorkoutState, now: Date) {
        active = state
        restRemaining = Self.wholeSeconds(state.restTimer.remaining(now: now))
        state.store(in: defaults)
    }

    /// Rounded up, so the countdown shows 1 until it ends and the view redraws once a second, not per tick.
    /// nil once it reaches 0: a finished rest hides its chip instead of sitting at "0:00" (Oskar, run 110).
    private static func wholeSeconds(_ remaining: TimeInterval?) -> TimeInterval? {
        guard let remaining, remaining > 0 else { return nil }
        return remaining.rounded(.up)
    }

    private static func seconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970) }
    private static func milliseconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1_000) }
}
