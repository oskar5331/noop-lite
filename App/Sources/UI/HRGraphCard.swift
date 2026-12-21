import SwiftUI
import Charts

/// The heart rate graph of the Live and workout screens: the session buffer (optionally only from
/// `since` on) drawn on a `LiveTimeAxis`, rebuilt once a second. The Live screen picks the axis by
/// `LiveRange`, the workout recording by `WorkoutGraphRange`.
struct HRGraphCard: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var live: LiveState
    let title: String
    let makeAxis: () -> any LiveTimeAxis
    /// A new key means a different range: the axis is made afresh.
    let axisKey: AnyHashable
    /// Only samples from this moment on (a workout's start); nil draws the whole session.
    var since: Date?
    @State private var axis: any LiveTimeAxis
    @State private var plot: LivePlot?
    @State private var chartWidth: CGFloat = ComponentMetrics.defaultChartWidth

    /// The graph is rebuilt once a second, the session buffer's rate.
    static let refreshSeconds: TimeInterval = 1
    /// Held in @State so it survives the parent re-creating this view. As a plain `let`, every parent
    /// redraw (live bpm, ~1/s on the workout screen) made a new timer that restarted its 1 s wait, so it
    /// almost never fired and the graph froze for minutes (Oskar's 2026-12-18 recording).
    @State private var tick = Timer.publish(every: HRGraphCard.refreshSeconds, on: .main, in: .common).autoconnect()

    init(title: String, makeAxis: @escaping () -> any LiveTimeAxis, axisKey: AnyHashable, since: Date? = nil) {
        self.title = title
        self.makeAxis = makeAxis
        self.axisKey = axisKey
        self.since = since
        _axis = State(initialValue: makeAxis())
    }

    init(range: LiveRange, since: Date? = nil) {
        self.init(title: range.title, makeAxis: range.makeAxis, axisKey: AnyHashable(range), since: since)
    }

    var body: some View {
        Card { chart }
            .onAppear(perform: redraw)
            .onReceive(tick) { _ in redraw() }
            .onChange(of: axisKey) {
                axis = makeAxis()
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
            if let plot, !plot.points.isEmpty {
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
        .accessibilityLabel("Heart rate, \(title)")
    }
}

/// The heart rate line on a 0...1 x axis (left edge to now): left label, one time mark, "now"; bpm low and high.
private struct LiveHRChart: View {
    @Environment(\.theme) private var theme
    let plot: LivePlot

    var body: some View {
        let points = plot.points
        let lone = PlotSegments.lone(points)
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("Time", p.x), y: .value("bpm", p.bpm), series: .value("Segment", p.segment))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: ComponentMetrics.chartLine, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(theme.heart)
            }
            ForEach(Array(lone.enumerated()), id: \.offset) { _, p in
                PointMark(x: .value("Time", p.x), y: .value("bpm", p.bpm))
                    .symbolSize(ComponentMetrics.sparklineDotArea)
                    .foregroundStyle(theme.heart)
            }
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
            AxisMarks(position: .trailing, values: plot.yLabels) { value in
                AxisGridLine().foregroundStyle(theme.surface2)
                AxisValueLabel {
                    Text(value.as(Double.self).map { String(Int($0)) } ?? "")
                        .textStyle(ThemeType.micro)
                        .foregroundStyle(theme.inkMuted)
                }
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
        if x >= 1 { return .top }   // "now" centred under the newest point
        return .top
    }
}
