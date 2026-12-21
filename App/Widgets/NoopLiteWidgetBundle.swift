import SwiftUI
import WidgetKit

/// The widget extension's entry point: the workout Live Activity and the Strap test's Shortcuts test
/// card (AGENTS.md scope).
/// Based on upstream `NOOPWidgetBundle` (see UPSTREAM.md).
@main
struct NoopLiteWidgetBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
        TestCardLiveActivity()
    }
}
