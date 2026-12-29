import Foundation
import Combine
#if canImport(UIKit)
import UIKit
#endif
#if canImport(BackgroundTasks)
import BackgroundTasks
#endif

/// iOS background allowances for history sync: a BGAppRefreshTask about every 15 minutes, and a
/// background-task assertion around every offload that runs while the app is in the background, so a
/// Bluetooth wake isn't cut off ~10 s in. Also writes the background-sync log (`SyncWakeLog`).
///
/// Thin adapter: decisions come from `BackgroundSyncScheduler` and `SyncWakeLog` (pure, tested). It only
/// starts offloads through BLEManager's existing gated `requestSync`; bond, reconnect and retry logic are
/// untouched.
@MainActor
final class BackgroundSync {
    private let ble: BLEManager
    private let live: LiveState
    /// Live heart rate mode Always (`LiveHrMode`), read at each wake.
    private let liveHrInBackground: () -> Bool
    private var wakes = SyncWakeLog()
    private var cancellables = Set<AnyCancellable>()
    #if canImport(UIKit)
    private var offloadTask = UIBackgroundTaskIdentifier.invalid
    private var offloadTaskBegunAt: Date?
    #endif
    #if canImport(BackgroundTasks)
    private var refreshTask: BGTask?
    #endif
    private var refreshBegunAt: Date?
    /// Runs after each offload ends (AppModel writes the `Battery:` line there).
    var onSyncEnded: (() -> Void)?

    init(ble: BLEManager, live: LiveState, liveHrInBackground: @escaping () -> Bool) {
        self.ble = ble
        self.live = live
        self.liveHrInBackground = liveHrInBackground
        // @Published delivers in willSet, so the new value comes from the sink, not `live.backfilling`.
        live.$backfilling.removeDuplicates().dropFirst().sink { [weak self] running in
            if running { self?.offloadStarted() } else { self?.offloadEnded() }
        }.store(in: &cancellables)
        live.$connected.removeDuplicates().dropFirst().filter { $0 }.sink { [weak self] _ in
            self?.wake(.connect)
        }.store(in: &cancellables)
        live.$heartRate.dropFirst().sink { [weak self] _ in self?.wake(.hrPacket) }.store(in: &cancellables)
        ble.onStrapEvent = { [weak self] in self?.wake(.strapEvent) }
    }

    private var taskIdentifier: String {
        BackgroundSyncScheduler.taskIdentifier(bundleId: Bundle.main.bundleIdentifier)
    }

    /// `applicationState` rather than scene phase: a CoreBluetooth relaunch into the background may
    /// never deliver a scene phase, and `.inactive` (transitions) is treated as background too.
    private var inBackground: Bool {
        #if canImport(UIKit)
        return UIApplication.shared.applicationState != .active
        #else
        return false
        #endif
    }

    // MARK: - App lifecycle

    /// Must run before launch finishes (NoopLiteApp.init): iOS throws if a handler is registered later.
    func register() {
        #if canImport(BackgroundTasks)
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: .main) { [weak self] task in
            MainActor.assumeIsolated { self?.handleRefresh(task) }
        }
        if !registered { log("BGRefresh: handler not registered (identifier missing from Info.plist?)") }
        #endif
    }

    func appBecameActive() {
        wake(.foreground)
        ble.pairingRetrier.check()
        // No time limit in the foreground; a held assertion would only count against the next one.
        endOffloadTask(reason: "app active")
    }

    func appEnteredBackground() {
        submitRefresh()
        // An offload that began in the foreground would otherwise be suspended with the app.
        beginOffloadTaskIfNeeded()
    }

    // MARK: - Background app refresh

    /// A signal reading plus an acknowledged handshake takes under a second in the field logs; iOS grants
    /// a refresh about 30 s.
    private static let pairingCheckHoldSeconds = 5

    private func submitRefresh() {
        #if canImport(BackgroundTasks)
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = BackgroundSyncScheduler.earliestBeginDate(now: Date())
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            log("BGRefresh: submit failed: \(error.localizedDescription)")
        }
        #endif
    }

    #if canImport(BackgroundTasks)
    private func handleRefresh(_ task: BGTask) {
        submitRefresh()   // single-shot: ask for the next one on every run
        if refreshTask != nil { completeRefresh(success: true, reason: "superseded") }
        refreshTask = task
        refreshBegunAt = Date()
        task.expirationHandler = { [weak self] in
            Task { @MainActor in self?.completeRefresh(success: false, reason: "expired") }
        }
        wake(.bgRefresh)
        let plan = BackgroundSyncScheduler.plan(connected: live.connected, bonded: live.bonded,
                                                backfilling: live.backfilling,
                                                reconnectPaused: ble.reconnectPausedForBondLoop)
        log("BGRefresh: granted, plan=\(plan.rawValue)")
        if ble.pairingRetrier.check() {
            // Stay awake for the signal reading and the handshake; an unpaired strap has nothing to sync yet.
            Task { @MainActor [weak self] in
                // bypass: only cancellation throws, and then finishing early is right.
                try? await Task.sleep(for: .seconds(Self.pairingCheckHoldSeconds))
                // The sleep can outlive this refresh when iOS suspends the app; leave a newer one alone.
                guard let self, self.refreshTask === task else { return }
                self.completeRefresh(success: true, reason: "checked pairing")
            }
            return
        }
        switch plan {
        case .startOffload:
            // .periodic keeps BackfillPolicy's empty-streak backoff and clock guard: a refresh replaces the
            // periodic timer that doesn't fire while suspended, it doesn't bypass the energy rules.
            ble.requestSync(.periodic)
            if !live.backfilling { completeRefresh(success: true, reason: "no offload started (rate-limited or busy)") }
        case .joinOffload:
            break   // offloadEnded completes it
        case .awaitReconnect:
            completeRefresh(success: true, reason: "no strap link, auto-reconnect pending")
        case .retryPausedReconnect:
            // Logs "parking a standing connect" when the floor allows; otherwise the floor holds.
            ble.standingConnectWhilePausedIfDue()
            completeRefresh(success: true, reason: "auto-reconnect paused, standing connect re-parked if due")
        }
    }
    #endif

    private func completeRefresh(success: Bool, reason: String) {
        #if canImport(BackgroundTasks)
        guard let task = refreshTask else { return }
        refreshTask = nil
        let held = refreshBegunAt.map { Date().timeIntervalSince($0) }
        refreshBegunAt = nil
        log("BGRefresh: done after \(SyncWakeLog.seconds(held)) success=\(success) (\(reason))")
        task.setTaskCompleted(success: success)
        #endif
    }

    // MARK: - Offload bookkeeping

    private func offloadStarted() {
        log(wakes.offloadStarted(now: Date(), inBackground: inBackground, batteryPct: live.batteryPct,
                                 lastSyncAt: lastSyncAt))
        beginOffloadTaskIfNeeded(offloadRunning: true)
    }

    private func offloadEnded() {
        log(wakes.offloadEnded(now: Date(), rows: ble.sessionRowsPersisted, batteryPct: live.batteryPct))
        onSyncEnded?()
        endOffloadTask(reason: "offload ended")
        completeRefresh(success: true, reason: "offload ended")
    }

    private func beginOffloadTaskIfNeeded(offloadRunning: Bool? = nil) {
        #if canImport(UIKit)
        guard BackgroundSyncScheduler.needsBackgroundTask(inBackground: inBackground,
                                                          offloadRunning: offloadRunning ?? live.backfilling,
                                                          alreadyHeld: offloadTask != .invalid) else { return }
        // UIKit calls the expiration handler on the main thread.
        let task = UIApplication.shared.beginBackgroundTask(withName: "noop-offload") { [weak self] in
            MainActor.assumeIsolated { self?.endOffloadTask(reason: "expired") }
        }
        guard task != .invalid else {
            log("BGTask: offload task refused by iOS")
            return
        }
        offloadTask = task
        offloadTaskBegunAt = Date()
        log("BGTask: granted, remaining \(SyncWakeLog.seconds(UIApplication.shared.backgroundTimeRemaining))")
        #endif
    }

    private func endOffloadTask(reason: String) {
        #if canImport(UIKit)
        guard offloadTask != .invalid else { return }
        let held = offloadTaskBegunAt.map { Date().timeIntervalSince($0) }
        log("BGTask: \(reason == "expired" ? "expired" : "ended") after \(SyncWakeLog.seconds(held)) (\(reason))")
        UIApplication.shared.endBackgroundTask(offloadTask)
        offloadTask = .invalid
        offloadTaskBegunAt = nil
        #endif
    }

    // MARK: - Log

    private var lastSyncAt: Date? { live.lastSyncedAt.map(Date.init(timeIntervalSince1970:)) }

    private func wake(_ source: WakeSource) {
        guard let line = wakes.wake(source, now: Date(), inBackground: inBackground,
                                    liveHrInBackground: liveHrInBackground(), lastSyncAt: lastSyncAt) else { return }
        log(line)
    }

    private func log(_ line: String) {
        live.append(log: AppModel.stamped(line))
    }
}
