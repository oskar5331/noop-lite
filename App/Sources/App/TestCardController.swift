import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Starts and ends the Strap test's Shortcuts test card and writes its `Probe:` lines. The question it
/// answers: can a Shortcuts personal automation start a Live Activity while noop-lite is suspended, or
/// swiped away? (Upstream's "Sync Strap" shortcut "didn't work at all when it was not open".) Trimmed from
/// upstream `SyncLiveActivityController.startFromShortcut` and `AppModel.startStrapSyncFromShortcut`'s
/// wait-for-model loop (see UPSTREAM.md). Content and wording come from `TestCardPlan`.
@MainActor
enum TestCardController {
    /// Lines from a run that found no `AppModel` (cold launch before the scene built one); `AppModel`
    /// writes them into the strap log as soon as it exists.
    private(set) static var pendingLines: [String] = []
    /// Upstream: a cold launch can hand the intent its first tick before the model exists, so wait briefly.
    static let modelWaitSeconds: Double = 5
    static let modelPollMs: UInt64 = 250

    /// The intent's entry. Returns the sentence Shortcuts shows.
    static func showFromShortcut() async -> String {
        let appState = applicationStateText()
        let model = await waitForModel()
        return show(source: "shortcut", model: model, appState: appState)
    }

    /// Writes the entry line, requests the card, logs the outcome and the strap link, then flushes the
    /// debug log so the lines survive the process being suspended right after.
    @discardableResult
    static func show(source: String, model: AppModel?, appState: String, now: Date = Date()) -> String {
        let age = model.map { now.timeIntervalSince($0.createdAt) }
        let kind = TestCardPlan.launchKind(modelAgeSeconds: age, everForeground: model?.everForeground ?? false)
        log(TestCardPlan.entryLine(source: source, launchKind: kind, modelAgeSeconds: age, appState: appState), model)
        let plan = TestCardPlan.make(nextAlarm: model?.nextOccurrence(now: now)?.fireAt, now: now, calendar: .current)
        let outcome = start(plan, model: model)
        if let model {
            log(TestCardPlan.linkLine(connected: model.live.connected, bonded: model.live.encryptedBond), model)
        } else {
            log("Probe: test card strap link unknown, no app model yet", nil)
        }
        model?.debugLogger?.flush()
        return outcome
    }

    /// Moves lines written before the model existed into its strap log.
    static func drainPending(into model: AppModel) {
        let lines = pendingLines
        pendingLines = []
        for line in lines { model.live.append(log: line) }
    }

    private static func log(_ line: String, _ model: AppModel?) {
        let stamped = AppModel.stamped(line)
        if let model { model.live.append(log: stamped) } else { pendingLines.append(stamped) }
    }

    private static func waitForModel() async -> AppModel? {
        let polls = Int(modelWaitSeconds * 1_000 / Double(modelPollMs))
        for _ in 0..<polls {
            if let model = AppModel.shared { return model }
            do {
                try await Task.sleep(nanoseconds: modelPollMs * 1_000_000)
            } catch {
                break   // cancelled: go on without a model; the run still logs that it had none
            }
        }
        return AppModel.shared
    }

    private static func applicationStateText() -> String {
#if canImport(UIKit)
        switch UIApplication.shared.applicationState {
        case .active: return "active"
        case .inactive: return "inactive"
        case .background: return "background"
        @unknown default: return "unknown"
        }
#else
        return "unknown"
#endif
    }

#if canImport(ActivityKit)
    private static func start(_ plan: TestCardPlan, model: AppModel?) -> String {
        let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
        log("Probe: test card activitiesEnabled=\(enabled ? "yes" : "no")", model)
        let previous = Activity<TestCardActivityAttributes>.activities
        let attributes = TestCardActivityAttributes(title: plan.title, alarmText: plan.alarmText,
                                                    countdownTo: plan.countdownTo, startedAt: plan.startedAt)
        let content = ActivityContent(state: TestCardActivityAttributes.ContentState(), staleDate: plan.staleAt)
        do {
            let activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            log("Probe: test card started id=\(activity.id)", model)
            Task { for each in previous { await each.end(nil, dismissalPolicy: .immediate) } }
            scheduleEnd(activity, after: TestCardPlan.staleAfterSeconds)
            return "Test card started."
        } catch {
            log("Probe: test card request failed: \(error.localizedDescription) [\(String(describing: error))]", model)
            return "Test card not started: \(error.localizedDescription)"
        }
    }

    /// Takes the card down after its stale time, if this process is still running then. A suspended
    /// process can't, so `endExpired` also runs on every foreground.
    private static func scheduleEnd(_ activity: Activity<TestCardActivityAttributes>, after seconds: Double) {
        Task {
            do {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            } catch {
                return   // cancelled: the foreground sweep or End test cards removes it instead
            }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// The End test cards button: remove every test card now.
    static func endAll(model: AppModel) {
        let all = Activity<TestCardActivityAttributes>.activities
        log("Probe: test card end requested, \(all.count) running", model)
        Task { for each in all { await each.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Foreground: remove cards past their stale time that a suspended process could not end.
    static func endExpired(model: AppModel, now: Date = Date()) {
        let expired = Activity<TestCardActivityAttributes>.activities.filter {
            TestCardPlan.isExpired(startedAt: $0.attributes.startedAt, now: now)
        }
        guard !expired.isEmpty else { return }
        log("Probe: test card \(expired.count) expired card(s) ended on foreground", model)
        Task { for each in expired { await each.end(nil, dismissalPolicy: .immediate) } }
    }
#else
    private static func start(_ plan: TestCardPlan, model: AppModel?) -> String {
        log("Probe: test card not started, ActivityKit is unavailable", model)
        return "Test card not started: ActivityKit is unavailable."
    }

    static func endAll(model: AppModel) {
        log("Probe: test card end requested, ActivityKit is unavailable", model)
    }

    static func endExpired(model: AppModel, now: Date = Date()) {}
#endif
}

@MainActor
extension AppModel {
    /// Strap test → Show test card now: the same path as the shortcut, from the foreground.
    func probeShowTestCard() {
        TestCardController.show(source: "button", model: self, appState: "active")
    }

    func probeEndTestCards() { TestCardController.endAll(model: self) }
}
