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
                DynamicIslandExpandedRegion(.leading) { bpmView(context, size: Self.islandNumberPt) }
                DynamicIslandExpandedRegion(.trailing) { timerView(context.attributes, size: Self.islandNumberPt) }
                DynamicIslandExpandedRegion(.bottom) { titleView(context.attributes) }
            } compactLeading: {
                HStack(spacing: ThemeSpace.s1) {
                    heartIcon
                    Text(Self.bpmText(context)).monospacedDigit()
                        .foregroundStyle(Color(rgb: Self.palette.heart))
                }
            } compactTrailing: {
                Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(Color(rgb: Self.palette.accent))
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

    /// Matches the "Workout Live Activity" mockup: activity + REC on top, then the pulsing heart and big
    /// bpm on the left and the big stopwatch on the right, on the dark surface.
    private func lockScreen(_ context: ActivityViewContext<WorkoutActivityAttributes>) -> some View {
        VStack(alignment: .leading, spacing: ThemeSpace.s3) {
            HStack {
                titleView(context.attributes)
                Spacer()
                recBadge
            }
            HStack(alignment: .firstTextBaseline) {
                bpmView(context, size: Self.bigNumberPt)
                Spacer()
                timerView(context.attributes, size: Self.bigNumberPt)
            }
        }
        .padding(ThemeSpace.s4)
        .foregroundStyle(Color(rgb: Self.palette.ink))
        .activityBackgroundTint(Color(rgb: Self.palette.surface))
        .activitySystemActionForegroundColor(Color(rgb: Self.palette.ink))
    }

    private func titleView(_ attributes: WorkoutActivityAttributes) -> some View {
        HStack(spacing: ThemeSpace.s2) {
            Image(systemName: "figure.mixed.cardio")
            Text(attributes.activity).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
    }

    /// Red dot + REC, as on the in-app recording screen.
    private var recBadge: some View {
        HStack(spacing: ThemeSpace.s1) {
            Circle().fill(Color(rgb: Self.palette.heart)).frame(width: Self.recDotPt, height: Self.recDotPt)
            Text("REC").font(.caption.weight(.semibold))
        }
        .foregroundStyle(Color(rgb: Self.palette.heart))
    }

    private func bpmView(_ context: ActivityViewContext<WorkoutActivityAttributes>, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: ThemeSpace.s2) {
            heartIcon.font(.title3)
            Text(Self.bpmText(context))
                .font(.system(size: size, weight: .bold))
                .monospacedDigit()
            Text("bpm").font(.subheadline).foregroundStyle(Color(rgb: Self.palette.inkMuted))
        }
    }

    /// iOS may not animate this on the Lock Screen (it does in the Dynamic Island): verify on a device.
    private var heartIcon: some View {
        Image(systemName: "heart.fill")
            .foregroundStyle(Color(rgb: Self.palette.heart))
            .symbolEffect(.pulse, options: .repeating)
    }

    /// Whole seconds (no tenths), with the stopwatch icon after the time and no caption.
    private func timerView(_ attributes: WorkoutActivityAttributes, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: ThemeSpace.s2) {
            Text(timerInterval: attributes.startedAt...Date.distantFuture, countsDown: false)
                .font(.system(size: size, weight: .bold))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .minimumScaleFactor(Self.timerMinScale)
                .frame(maxWidth: Self.timerWidthPt)
            Image(systemName: "stopwatch")
                .font(.title3)
                .foregroundStyle(Color(rgb: Self.palette.accent))
        }
    }

    /// The mockup's 52 pt numbers on the Lock Screen; the expanded Dynamic Island uses a smaller size.
    private static let bigNumberPt: CGFloat = 52
    private static let islandNumberPt: CGFloat = 28
    /// The mockup's 7 pt REC dot.
    private static let recDotPt: CGFloat = 7

    /// Room for "42:18" at 52 pt beside the bpm; past an hour the text shrinks rather than wrapping.
    private static let timerWidthPt: CGFloat = 150
    /// "1:23:45" fits the same width at 60% size.
    private static let timerMinScale: CGFloat = 0.6
}

private extension Color {
    /// A 0xRRGGBB palette value (the app's own copy lives in UI/Theme/Theme.swift, which needs the whole app).
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255, opacity: 1)
    }
}
