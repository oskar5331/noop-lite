import SwiftUI
import Charts

/// Live: heart rate graph over a fixed range, HRV from the latest beats, and motion while the motion
/// stream is on. The range's time axis is a `LiveTimeAxis` strategy (see `LiveRange`).
struct LiveView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @Environment(\.dismiss) private var dismiss
    @State private var range: LiveRange = .fiveMinutes

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Live").font(.system(size: 28, weight: .bold))
                Spacer()
                CircleIconButton(systemImage: "xmark", label: "Close", tint: Glance.text) { dismiss() }
            }
            .padding(.top, 16)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(live.heartRate.map(String.init) ?? "--")
                    .font(.system(size: 64, weight: .bold))
                    .tracking(-3)
                    .monospacedDigit()
                Text("bpm").font(.system(size: 18)).foregroundStyle(Glance.secondary)
            }
            .accessibilityElement(children: .combine)

            Picker("Range", selection: $range) {
                ForEach(LiveRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            GlanceCard { hrChart }

            HStack(spacing: 10) {
                ValueTile(label: "HRV · RMSSD",
                          value: LiveMetrics.rmssd(live.rrRecent).map { "\(Int($0.rounded())) ms" } ?? "--")
                if model.liveMotion {
                    ValueTile(label: "Motion", value: MotionText.label(live.motionIntensity))
                }
            }

            if model.liveMotion && live.motionRecent.count >= 2 {
                GlanceCard {
                    Chart(Array(live.motionRecent.enumerated()), id: \.offset) { i, v in
                        BarMark(x: .value("s", i), y: .value("g", v))
                            .foregroundStyle(Glance.ring)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 48)
                    .accessibilityLabel("Motion, last minute")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .background(Glance.bg.ignoresSafeArea())
        .foregroundStyle(Glance.text)
        .tint(Glance.accent)
        .presentationDragIndicator(.visible)
    }

    private var hrChart: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let axis = range.axis
            let points = axis.visible(live.hrRecent, now: ctx.date)
            Group {
                if points.count >= 2 {
                    Chart(points, id: \.at) { p in
                        LineMark(x: .value("Time", p.at), y: .value("bpm", p.bpm))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(Glance.pulse)
                    }
                    .chartXScale(domain: axis.domain(now: ctx.date))
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .minute)) { _ in
                            AxisGridLine().foregroundStyle(Glance.divider)
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                            AxisGridLine().foregroundStyle(Glance.divider)
                            AxisValueLabel().foregroundStyle(Glance.secondary)
                        }
                    }
                } else {
                    Text("--")
                        .font(.system(size: 15))
                        .foregroundStyle(Glance.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 180)
            .accessibilityLabel("Heart rate, \(range.title)")
        }
    }
}
