import Foundation

/// Pure policy for the iOS background app refresh that keeps history syncing while the app is
/// suspended. `BackgroundSync` does the BGTaskScheduler and UIKit calls; everything it decides comes
/// from here so it tests without a device.
enum BackgroundSyncScheduler {
    /// The owner's target cadence. iOS treats `earliestBeginDate` as a floor, not a promise: it runs the
    /// task when its own budget (usage pattern, battery, Low Power Mode) allows.
    static let refreshIntervalSeconds: TimeInterval = 15 * 60

    /// Appended to the bundle id. Info.plist lists `$(PRODUCT_BUNDLE_IDENTIFIER).bgsync` in
    /// BGTaskSchedulerPermittedIdentifiers (project.yml); the two must match or `submit` fails.
    static let taskIdentifierSuffix = ".bgsync"

    /// Fallback when the bundle id can't be read (tests); matches the project's default prefix.
    static let fallbackBundleId = "com.example.nooplite"

    /// What a background refresh does with the link it finds.
    enum RefreshPlan: String, Equatable {
        /// Connected and bonded, nothing running: kick a history offload and wait for it to end.
        case startOffload
        /// An offload is already running (a strap event or reconnect started it): wait for it to end.
        case joinOffload
        /// No usable link: CoreBluetooth's pending connect / auto-reconnect brings the strap back and its
        /// on-connect sync runs then, so the task completes straight away.
        case awaitReconnect
        /// No link and auto-reconnect is paused by the bond-loop guard: re-park the quiet standing connect
        /// (BLEManager keeps its 10-minute floor). Without this a pause tripped at night stranded the strap
        /// until the app was opened (field log 20 Dec 2026: 9.5 hours without history).
        case retryPausedReconnect
    }

    static func taskIdentifier(bundleId: String?) -> String {
        (bundleId ?? fallbackBundleId) + taskIdentifierSuffix
    }

    /// When the next refresh may run, counted from `now`.
    static func earliestBeginDate(now: Date) -> Date {
        now.addingTimeInterval(refreshIntervalSeconds)
    }

    static func plan(connected: Bool, bonded: Bool, backfilling: Bool,
                     reconnectPaused: Bool = false) -> RefreshPlan {
        guard connected, bonded else {
            return reconnectPaused && !connected ? .retryPausedReconnect : .awaitReconnect
        }
        return backfilling ? .joinOffload : .startOffload
    }

    /// iOS cuts a suspended-then-woken app off about 10 s after a Bluetooth wake; an offload takes up to
    /// a minute, so one that starts in the background needs a background-task assertion. Only one is
    /// held at a time; in the foreground there is no limit to extend.
    static func needsBackgroundTask(inBackground: Bool, offloadRunning: Bool, alreadyHeld: Bool) -> Bool {
        inBackground && offloadRunning && !alreadyHeld
    }
}
