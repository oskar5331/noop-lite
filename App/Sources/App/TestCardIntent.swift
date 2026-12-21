#if canImport(AppIntents)
import AppIntents

/// Shortcuts action "Show test card" (Strap test experiment, AGENTS.md): starts the test card and logs
/// what happened. `AppIntents.LiveActivityIntent` (qualified: the workout code has its own enum of that
/// name), not plain `AppIntent`: ActivityKit refuses a plain intent running
/// in a background-launched app. Trimmed from upstream `SyncStrapIntent` (see UPSTREAM.md).
struct ShowTestCardIntent: AppIntents.LiveActivityIntent {
    static var title: LocalizedStringResource = "Show test card"
    static var description = IntentDescription(
        "noop-lite experiment: puts a 10-minute countdown card on the Lock Screen and logs whether it started.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await TestCardController.showFromShortcut()
        return .result(dialog: "\(outcome)")
    }
}

/// Lists the action in the Shortcuts app with no setup. Upstream `NOOPShortcuts`, trimmed to this one.
struct NoopLiteShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShowTestCardIntent(),
                    phrases: ["Show \(.applicationName) test card"],
                    shortTitle: "Show test card",
                    systemImageName: "rectangle.badge.checkmark")
    }
}
#endif
