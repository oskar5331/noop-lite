import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// The Strap test's Shortcuts test card (AGENTS.md experiments exception): a Lock Screen countdown that
/// answers "can a Shortcuts automation start a Live Activity while noop-lite is suspended or not running?".
/// Compiled into both the app (which requests it from `ShowTestCardIntent`) and the `NoopLiteWidgets`
/// extension (which draws it), so it stays tiny and Foundation-only. Shape based on upstream
/// `SyncActivityAttributes` (see UPSTREAM.md).
struct TestCardActivityAttributes: ActivityAttributes {
    /// Nothing changes after the card starts: the countdown ticks on the system clock.
    struct ContentState: Codable, Hashable {}

    /// Fixed for the life of the card.
    var title: String
    /// "Alarm 07:00" or "No alarm".
    var alarmText: String
    /// The countdown runs down to this instant.
    var countdownTo: Date
    /// When the card was requested, so the countdown range has a start.
    var startedAt: Date
}
#endif
