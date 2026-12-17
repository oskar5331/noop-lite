import SwiftUI
import Charts

/// The heart rate graph of the Live and workout screens: the session buffer (optionally only from
/// `since` on) drawn on a `LiveRange` time axis, rebuilt once a second. Each range's axis is a
/// `LiveTimeAxis` strategy.
struct HRGraphCard: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var live: LiveState
    let range: LiveRange
    /// Only samples from this moment on (a workout's start); nil draws the whole session.
    var since: Date?
    @State private var axis: any LiveTimeAxis
    @State private var plot: LivePlot?
    @State private var chartWidth: CGFloat = ComponentMetrics.defaultChartWidth

    /// The graph is rebuilt once a second, the session buffer's rate.
    static let refreshSeconds: TimeInterval = 1
    private let tick = Timer.publish(every: HRGraphCard.refreshSeconds, on: .main, in: .common).autoconnect()

    init(range: LiveRange, since: Date? = nil) {
        self.range = range
        self.since = since
        _axis = State(initialValue: range.makeAxis())
    }

    var body: some View {
        Card { chart }
            .onAppear(perform: redraw)
            .onReceive(tick) { _ in redraw() }
            .onChange(of: range) { _, newRange in
                axis = newRange.makeAxis()
                redraw()
            }
            .onChange(of: chartWidth) { _, _ in redraw() }
    }

    private func redraw() {
        let session = since.map { WorkoutHRWindow.samples(live.hrSession, since: $0) } ?? live.hrSession
        let values = SessionHR.perSecond(session, now: Date())
        plot = axis.plot(values, widthPt: Double(chartWidth))
    }

    private var chart: some View {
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
