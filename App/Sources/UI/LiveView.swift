import SwiftUI
import Charts

/// Live: heart rate graph over a range (5 min, 10 min or Squeezed), HRV from the latest beats, and
/// motion while the motion stream is on. The graph is `HRGraphCard`.
struct LiveView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @Environment(\.dismiss) private var dismiss
    @State private var range: LiveRange = .fiveMinutes

    var body: some View {
        VStack(alignment: .leading, spacing: ThemeSpace.s5) {
            HStack {
                Text("Live").textStyle(ThemeType.title)
                Spacer()
                IconButton(systemImage: "xmark", label: "Close", tint: theme.ink) { dismiss() }
            }
            .padding(.top, ThemeSpace.s4)

            HStack(alignment: .firstTextBaseline, spacing: ThemeSpace.s2) {
                Text(live.heartRate.map(String.init) ?? "--")
                    .textStyle(ThemeType.displayLarge)
                    .monospacedDigit()
                Text("bpm").textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
            }
            .accessibilityElement(children: .combine)

            SegmentedControl(label: "Range", options: LiveRange.allCases, title: \.title, selection: $range)

            HRGraphCard(range: range)

            HStack(spacing: ThemeSpace.s3) {
                Tile(label: "HRV · RMSSD",
                     value: LiveMetrics.rmssd(live.rrRecent).map { "\(Int($0.rounded())) ms" } ?? "--")
                if model.liveMotion {
                    Tile(label: "Motion", value: MotionText.label(live.motionIntensity))
                }
            }

            if model.liveMotion && live.motionRecent.count >= 2 { motionChart }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ThemeSpace.s5)
        .background(theme.bg.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .presentationDragIndicator(.visible)
    }

    private var motionChart: some View {
        Card {
            Chart(Array(live.motionRecent.enumerated()), id: \.offset) { i, v in
                BarMark(x: .value("s", i), y: .value("g", v))
                    .foregroundStyle(theme.tracker)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: ComponentMetrics.motionChartHeight)
            .accessibilityLabel("Motion, last minute")
        }
    }
}
