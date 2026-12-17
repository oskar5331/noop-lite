import SwiftUI
import Charts

/// Live: heart rate graph over a range (5 min, 10 min or Squeezed), HRV from the latest beats, and
/// motion while the motion stream is on. Each range's time axis is a `LiveTimeAxis` strategy; the
/// graph is rebuilt once a second from the session buffer.
struct LiveView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @Environment(\.dismiss) private var dismiss
    @State private var range: LiveRange = .fiveMinutes
    @State private var axis: any LiveTimeAxis = LiveRange.fiveMinutes.makeAxis()
    @State private var plot: LivePlot?
    @State private var chartWidth: CGFloat = ComponentMetrics.defaultChartWidth

    /// The graph is rebuilt once a second, the session buffer's rate.
    static let refreshSeconds: TimeInterval = 1
    private let tick = Timer.publish(every: LiveView.refreshSeconds, on: .main, in: .common).autoconnect()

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

            Card { hrChart }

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
        .onAppear(perform: redraw)
        .onReceive(tick) { _ in redraw() }
        .onChange(of: range) { _, newRange in
            axis = newRange.makeAxis()
            redraw()
        }
        .onChange(of: chartWidth) { _, _ in redraw() }
    }

    private func redraw() {
        let values = SessionHR.perSecond(live.hrSession, now: Date())
        plot = axis.plot(values, widthPt: Double(chartWidth))
    }

    private var hrChart: some View {
        Group {
            if let plot, plot.points.count >= 2 {
                LiveHRChart(plot: plot)
            } else {
                Text("--")
                    .textStyle(ThemeType.callout)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: ComponentMetrics.liveChartHeight)
        .background(GeometryReader { geo in
            Color.clear.onAppear { chartWidth = geo.size.width }
                .onChange(of: geo.size.width) { _, w in chartWidth = w }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate, \(range.title)")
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

/// The heart rate line on a 0...1 x axis (left edge to now), with the range's uneven ticks.
private struct LiveHRChart: View {
    @Environment(\.theme) private var theme
    let plot: LivePlot

    var body: some View {
        Chart(Array(plot.points.enumerated()), id: \.offset) { _, p in
            LineMark(x: .value("Time", p.x), y: .value("bpm", p.bpm), series: .value("Segment", p.segment))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: ComponentMetrics.chartLine, lineCap: .round, lineJoin: .round))
                .foregroundStyle(theme.heart)
        }
        .chartXScale(domain: 0.0...1.0)
        .chartYScale(domain: plot.yRange)
        .chartXAxis {
            AxisMarks(values: [0] + plot.ticks.map(\.x) + [1]) { value in
                AxisGridLine().foregroundStyle(theme.surface2)
                AxisValueLabel(anchor: anchor(value.as(Double.self))) {
                    Text(label(value.as(Double.self)))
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
    }

    private func label(_ x: Double?) -> String {
        guard let x else { return "" }
        if x <= 0 { return plot.leftLabel }
        if x >= 1 { return "now" }
        return plot.ticks.first { $0.x == x }?.label ?? ""
    }

    private func anchor(_ x: Double?) -> UnitPoint {
        guard let x else { return .top }
        if x <= 0 { return .topLeading }
        if x >= 1 { return .topTrailing }
        return .top
    }
}
