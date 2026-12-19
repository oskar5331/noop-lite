import Foundation
import Combine
import DebugLog
#if canImport(UIKit)
import UIKit
#endif

/// Battery test plan (2026-12-19): a `Battery:` line at every sync with phone and strap battery, and a
/// Start/End battery test in Debug log whose End writes a one-line summary. The maths is in
/// `BatteryTestRun` (DebugLog package, tested); this only reads iOS and the strap and keeps the run
/// across relaunches.
@MainActor
final class BatteryMonitor: ObservableObject {
    static let runKey = "noopLite.batteryTestRun"
    static let summaryKey = "noopLite.batteryTestSummary"

    @Published private(set) var run: BatteryTestRun?
    @Published private(set) var lastSummary: String?

    private let defaults: UserDefaults
    private let live: LiveState
    private let log: (String) -> Void

    init(defaults: UserDefaults, live: LiveState, log: @escaping (String) -> Void) {
        self.defaults = defaults
        self.live = live
        self.log = log
        run = Self.loadRun(defaults, log: log)
        lastSummary = defaults.string(forKey: Self.summaryKey)
        #if canImport(UIKit)
        UIDevice.current.isBatteryMonitoringEnabled = true   // batteryLevel reads -1 without it
        #endif
    }

    func reading(liveHr: Bool) -> BatteryReading {
        var phonePct: Int?
        var charging = false
        #if canImport(UIKit)
        let level = UIDevice.current.batteryLevel
        if level >= 0 { phonePct = Int((level * 100).rounded()) }
        charging = [.charging, .full].contains(UIDevice.current.batteryState)
        #endif
        return BatteryReading(phonePct: phonePct, phoneCharging: charging, strapPct: live.batteryPct,
                              strapMv: live.batteryMv, liveHr: liveHr)
    }

    /// After every sync: one `Battery:` line, and the running test counts the time since its last look.
    func syncEnded(liveHr: Bool, mode: LiveHrMode, now: Date = Date()) {
        let r = reading(liveHr: liveHr)
        log(BatteryLog.line(r, mode: mode.rawValue))
        sample(r, now: now)
    }

    /// Live HR turned on or off (mode, app open/closed, workout): closes the interval at the old state.
    func liveHrChanged(liveHr: Bool, now: Date = Date()) {
        guard run != nil else { return }
        sample(reading(liveHr: liveHr), now: now)
    }

    func start(liveHr: Bool, mode: LiveHrMode, now: Date = Date()) {
        let r = reading(liveHr: liveHr)
        run = BatteryTestRun(now: now, start: r, mode: mode.rawValue)
        save()
        log("BATTERY TEST START: " + BatteryLog.line(r, mode: mode.rawValue))
    }

    func end(liveHr: Bool, mode: LiveHrMode, now: Date = Date()) {
        guard var current = run else { return }
        let r = reading(liveHr: liveHr)
        current.sample(r, now: now)
        let summary = current.summary(end: r, now: now, mode: mode.rawValue)
        log(summary)
        lastSummary = summary
        run = nil
        defaults.set(summary, forKey: Self.summaryKey)
        save()
    }

    private func sample(_ r: BatteryReading, now: Date) {
        guard var current = run else { return }
        current.sample(r, now: now)
        run = current
        save()
    }

    private func save() {
        guard let run else {
            defaults.removeObject(forKey: Self.runKey)
            return
        }
        do {
            defaults.set(try JSONEncoder().encode(run), forKey: Self.runKey)
        } catch {
            log("Battery test: could not save the run (\(error.localizedDescription))")
        }
    }

    private static func loadRun(_ defaults: UserDefaults, log: (String) -> Void) -> BatteryTestRun? {
        guard let data = defaults.data(forKey: runKey) else { return nil }
        do {
            return try JSONDecoder().decode(BatteryTestRun.self, from: data)
        } catch {
            log("Battery test: saved run unreadable, dropped (\(error.localizedDescription))")
            return nil
        }
    }
}
