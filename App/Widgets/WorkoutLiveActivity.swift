import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen banner and Dynamic Island for a recording workout: activity name, REC, bpm with a pulsing
/// heart, and a stopwatch that counts whole seconds (system-driven, so it ticks without app pushes).
/// Colours are the dark theme roles from `ThemeTokens.swift`, which this extension compiles too.
struct WorkoutLiveActivity: Widget {
    private static let palette = ThemePalette.dark
    /// Placeholder when there is no reading, or iOS marked the content stale (strap off, app suspended).
    private static let noReading = "--"
    /// Room for "1:23:45" in the compact Dynamic Island; the timer text would otherwise take all the width.
    private static let compactTimerWidthPt: CGFloat = 64

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            lockScreen(context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { bpmView(context) }
                DynamicIslandExpandedRegion(.trailing) { timerView(context.attributes) }
                DynamicIslandExpandedRegion(.bottom) { titleView(context.attributes) }
            } compactLeading: {
                HStack(spacing: ThemeSpace.s1) {
                    heartIcon
                    Text(Self.bpmText(context)).monospacedDigit()
                }
            } compactTrailing: {
                Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: Self.compactTimerWidthPt)
            } minimal: {
                heartIcon
            }
            .keylineTint(Color(rgb: Self.palette.heart))
        }
    }

    // MARK: - Pieces

    static func bpmText(_ context: ActivityViewContext<WorkoutActivityAttributes>) -> String {
        if context.isStale { return noReading }
        return context.state.bpm.map(String.init) ?? noReading
    }

    private func lockScreen(_ context: ActivityViewContext<WorkoutActivityAttributes>) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: ThemeSpace.s1) {
                titleView(context.attributes)
                bpmView(context)
            }
            Spacer()
            timerView(context.attributes)
        }
        .padding(ThemeSpace.s4)
        .foregroundStyle(Color(rgb: Self.palette.ink))
        .activityBackgroundTint(Color(rgb: Self.palette.bg))
        .activitySystemActionForegroundColor(Color(rgb: Self.palette.ink))
    }

    private func titleView(_ attributes: WorkoutActivityAttributes) -> some View {
        HStack(spacing: ThemeSpace.s2) {
            Text(attributes.activity)
                .font(.subheadline)
                .foregroundStyle(Color(rgb: Self.palette.inkMuted))
            Text("REC")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(rgb: Self.palette.accent))
        }
    }

    private func bpmView(_ context: ActivityViewContext<WorkoutActivityAttributes>) -> some View {
        HStack(spacing: ThemeSpace.s2) {
            Text(Self.bpmText(context))
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
            heartIcon
        }
    }

    /// iOS may not animate this on the Lock Screen (it does in the Dynamic Island): verify on a device.
    private var heartIcon: some View {
        Image(systemName: "heart.fill")
            .foregroundStyle(Color(rgb: Self.palette.heart))
            .symbolEffect(.pulse, options: .repeating)
    }

    /// Whole seconds (no tenths), with the stopwatch icon after the time and no caption.
    private func timerView(_ attributes: WorkoutActivityAttributes) -> some View {
        HStack(spacing: ThemeSpace.s2) {
            Text(timerInterval: attributes.startedAt...Date.distantFuture, countsDown: false)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: Self.timerWidthPt)
            Image(systemName: "stopwatch")
                .foregroundStyle(Color(rgb: Self.palette.inkMuted))
        }
    }

    /// Room for "1:23:45" in title2 semibold in the expanded Dynamic Island's trailing region.
    private static let timerWidthPt: CGFloat = 110
}

private extension Color {
    /// A 0xRRGGBB palette value (the app's own copy lives in UI/Theme/Theme.swift, which needs the whole app).
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255, opacity: 1)
    }
}
