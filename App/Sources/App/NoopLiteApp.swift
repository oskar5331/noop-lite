import SwiftUI
import DebugLog

@main
struct NoopLiteApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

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
                model.enterLiveMode()
                model.ble.requestSync(.foreground)
            case .background:
                model.exitLiveMode()
                // Give buffered standard-HR rows a persistence attempt before suspension.
                Task { await model.ble.flushStandardHRForLifecycle(reason: .background) }
                model.debugLogger?.record(.state, "app background")
                model.debugLogger?.flush()
            default:
                break
            }
        }
    }
}
