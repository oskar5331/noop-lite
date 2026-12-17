import SwiftUI
import UIKit
import DebugLog

@main
struct NoopLiteApp: App {
    @StateObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    /// Live mode exit is debounced: iOS can report background and active again within ~100 ms (seen in
    /// a strap log: live mode on→off in 77 ms), which used to send the motion stop to the strap.
    @State private var pendingLiveExit: DispatchWorkItem?
    @State private var liveExitTask = UIBackgroundTaskIdentifier.invalid
    static let liveExitDelay: TimeInterval = 3

    init() {
        let model = AppModel()
        _model = StateObject(wrappedValue: model)
        // iOS only delivers a BGAppRefreshTask whose handler was registered before launch finished.
        model.backgroundSync.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.live)
                .environmentObject(model.repo)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                model.debugLogger?.record(.state, "app active")
                // Upstream: re-arm the single-instant firmware alarm and pull a fresh sync on open
                // (BackfillPolicy floors the foreground trigger, so rapid re-opens are a no-op).
                if model.alarmEnabled { model.applySmartAlarm() }
                cancelPendingLiveExit()
                model.backgroundSync.appBecameActive()
                model.enterLiveMode()
                model.ble.requestSync(.foreground)
            case .background:
                // Keep the app alive just long enough to run the debounced exit, then stop the heavy
                // streams. Continuous sync (HR + R-R) is unaffected either way.
                cancelPendingLiveExit()
                model.backgroundSync.appEnteredBackground()
                let task = UIApplication.shared.beginBackgroundTask(withName: "live-exit") {
                    // Expiry: stop the streams now rather than leave them running while suspended.
                    MainActor.assumeIsolated { model.exitLiveMode() }
                }
                liveExitTask = task
                let work = DispatchWorkItem {
                    MainActor.assumeIsolated {
                        model.exitLiveMode()
                        UIApplication.shared.endBackgroundTask(task)
                        liveExitTask = .invalid
                    }
                }
                pendingLiveExit = work
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.liveExitDelay, execute: work)
                // Give buffered standard-HR rows a persistence attempt before suspension.
                Task { await model.ble.flushStandardHRForLifecycle(reason: .background) }
                model.debugLogger?.record(.state, "app background")
                model.debugLogger?.flush()
            default:
                break
            }
        }
    }

    private func cancelPendingLiveExit() {
        pendingLiveExit?.cancel()
        pendingLiveExit = nil
        if liveExitTask != .invalid {
            UIApplication.shared.endBackgroundTask(liveExitTask)
            liveExitTask = .invalid
        }
    }
}
