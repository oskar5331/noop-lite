import SwiftUI
import WidgetKit

/// The widget extension's entry point. Only the workout Live Activity lives here (AGENTS.md scope).
/// Based on upstream `NOOPWidgetBundle` (see UPSTREAM.md).
@main
struct NoopLiteWidgetBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
    }
}
