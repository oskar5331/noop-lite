import SwiftUI
import Charts

/// Names a stored workout for `.sheet(item:)`.
struct WorkoutRef: Identifiable, Equatable {
    let id: Int64
}

/// Read-only overview of a stored workout: when and how long, heart rate tiles, the whole-session
/// graph from the store with the marks as vertical lines. Shown right after End and from the list.
struct WorkoutSummaryView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    let workoutId: Int64
    @State private var detail: WorkoutDetail?
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: ThemeSpace.s4) {
                    if let detail {
                        header(detail)
                        tiles(detail)
                        graph(detail)
                        facts(detail)
                    } else if loaded {
                        Text("Workout not found").textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
                    }
                }
                .padding(.horizontal, ThemeSpace.s5)
                .padding(.top, ThemeSpace.s6)
            }
            .refreshable { await load() }
            Button("Done") { dismiss() }
                .buttonStyle(.primary)
                .padding(.horizontal, ThemeSpace.s5)
                .padding(.vertical, ThemeSpace.s3)
        }
        .background(theme.bg.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .task { await load() }
    }

    private func load() async {
        detail = await model.loadWorkoutDetail(id: workoutId)
        loaded = true
    }

    private func header(_ detail: WorkoutDetail) -> some View {
        VStack(alignment: .leading, spacing: ThemeSpace.s1) {
            Text(detail.record.activity ?? "Workout").textStyle(ThemeType.title).lineLimit(1)
            Text("\(detail.startDate.formatted(date: .abbreviated, time: .shortened)) · "
                 + WorkoutText.duration(seconds: detail.durationSeconds))
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.inkMuted)
                .monospacedDigit()
        }
    }

    private func tiles(_ detail: WorkoutDetail) -> some View {
        HStack(spacing: ThemeSpace.s3) {
            Tile(label: "Avg", value: bpm(detail.avgBpm))
            Tile(label: "Max", value: bpm(detail.maxBpm))
            Tile(label: "Min", value: bpm(detail.minBpm))
        }
    }

    private func bpm(_ value: Int?) -> String { value.map(String.init) ?? "--" }

    @ViewBuilder private func graph(_ detail: WorkoutDetail) -> some View {
        let points = detail.chartPoints
        Card {
            if points.isEmpty {
                Text("No heart rate recorded")
                    .textStyle(ThemeType.callout)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: ComponentMetrics.liveChartHeight)
            } else {
                Chart {
                    ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("Minutes", p.minutes), y: .value("bpm", p.bpm))
                            .lineStyle(StrokeStyle(lineWidth: ComponentMetrics.chartLine, lineCap: .round,
                                                   lineJoin: .round))
                            .foregroundStyle(theme.heart)
                    }
                    ForEach(Array(detail.markMinutes.enumerated()), id: \.offset) { _, minutes in
                        RuleMark(x: .value("Mark", minutes))
                            .lineStyle(StrokeStyle(lineWidth: ComponentMetrics.hairline))
                            .foregroundStyle(theme.accent)
                    }
                }
                .chartXScale(domain: 0...detail.axisMaxMinutes)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks { value in
                        AxisGridLine().foregroundStyle(theme.surface2)
                        AxisValueLabel {
                            Text(minuteLabel(value.as(Double.self)))
                                .textStyle(ThemeType.micro)
                                .foregroundStyle(theme.inkMuted)
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(theme.surface2)
                        AxisValueLabel().foregroundStyle(theme.inkMuted)
                    }
                }
                .frame(height: ComponentMetrics.liveChartHeight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Heart rate over the workout, \(detail.marks.count) marks")
            }
        }
    }

    private func minuteLabel(_ minutes: Double?) -> String {
        guard let minutes else { return "" }
        return "\(Int(minutes.rounded())) min"
    }

    private func facts(_ detail: WorkoutDetail) -> some View {
        Text("Gaps over \(WorkoutFacts.gapThresholdSeconds) s: \(detail.gapsOverThreshold)")
            .textStyle(ThemeType.callout)
            .foregroundStyle(theme.inkMuted)
            .monospacedDigit()
    }
}
