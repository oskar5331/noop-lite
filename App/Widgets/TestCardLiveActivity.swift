import ActivityKit
import SwiftUI
import WidgetKit

/// The Strap test's Shortcuts test card (AGENTS.md experiments exception): title, the next alarm and a
/// countdown the system ticks, so it needs no pushes. Lock Screen plus a minimal Dynamic Island. Layout
/// after upstream `SyncLiveActivity` (see UPSTREAM.md); colours are the dark theme roles.
struct TestCardLiveActivity: Widget {
    private static let palette = ThemePalette.dark
    /// Shown instead of the countdown once iOS marks the card stale (past `TestCardPlan.staleAfterSeconds`).
    private static let staleText = "Ended"
    /// Room for "10:00" in the compact Dynamic Island; the timer text would otherwise take all the width.
    private static let compactTimerWidthPt: CGFloat = 48

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TestCardActivityAttributes.self) { context in
            lockScreen(context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text(context.attributes.title) }
                DynamicIslandExpandedRegion(.trailing) { countdown(context).monospacedDigit() }
                DynamicIslandExpandedRegion(.bottom) { Text(context.attributes.alarmText) }
            } compactLeading: {
                icon
            } compactTrailing: {
                countdown(context)
                    .monospacedDigit()
                    .frame(maxWidth: Self.compactTimerWidthPt)
            } minimal: {
                icon
            }
            .keylineTint(Color(rgb: Self.palette.accent))
        }
    }

    private func lockScreen(_ context: ActivityViewContext<TestCardActivityAttributes>) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: ThemeSpace.s1) {
                Text(context.attributes.title)
                    .font(.headline)
                Text(context.attributes.alarmText)
                    .font(.subheadline)
                    .foregroundStyle(Color(rgb: Self.palette.inkMuted))
            }
            Spacer()
            countdown(context)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .padding(ThemeSpace.s4)
        .foregroundStyle(Color(rgb: Self.palette.ink))
        .activityBackgroundTint(Color(rgb: Self.palette.bg))
        .activitySystemActionForegroundColor(Color(rgb: Self.palette.ink))
    }

    @ViewBuilder
    private func countdown(_ context: ActivityViewContext<TestCardActivityAttributes>) -> some View {
        if context.isStale {
            Text(Self.staleText)
        } else {
            Text(timerInterval: context.attributes.startedAt...context.attributes.countdownTo, countsDown: true)
        }
    }

    private var icon: some View {
        Image(systemName: "rectangle.badge.checkmark")
            .foregroundStyle(Color(rgb: Self.palette.accent))
    }
}
