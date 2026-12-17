import SwiftUI
import Charts

/// Night: last night's sleep, sleep and wake times, resting HR, HRV (RMSSD) and a 7-night sleep chart.
struct NightView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var repo: Repository
    let onSettings: () -> Void

    private var latest: NightSummary? { repo.nights.first }

    private var bars: [NightBar] {
        let end = latest.flatMap { Self.date(fromKey: $0.day) } ?? Date()
        return NightSeries.lastSeven(repo.nights, endingOn: end)
    }

    var body: some View {
        VStack(spacing: 0) {
            StatusLine(onSettings: onSettings) {
                StatusDot(color: latest == nil ? theme.inkFaint : theme.accent)
                Text(headerText)
            }
            ScrollView {
                VStack(spacing: ThemeSpace.s6) {
                    slept
                    HStack(spacing: ThemeSpace.s3) {
                        metricTile("Resting HR", latest?.restingHR.map(String.init), unit: "bpm",
                                   series: bars.map { $0.restingHR.map(Double.init) })
                        metricTile("HRV · RMSSD", latest?.hrvRmssd.map { String(Int($0.rounded())) }, unit: "ms",
                                   series: bars.map(\.hrvRmssd))
                    }
                    weekChart
                }
                .padding(.horizontal, ThemeSpace.s5)
                .padding(.top, ThemeSpace.s6)
                .padding(.bottom, ThemeSpace.s3)
            }
            .refreshable { await repo.refresh() }
        }
        .task { await repo.refresh() }
    }

    private var headerText: String {
        guard let latest, let ending = Self.date(fromKey: latest.day),
              let evening = Calendar.current.date(byAdding: .day, value: -1, to: ending) else { return "No nights yet" }
        return "Night of \(evening.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
    }

    private var slept: some View {
        VStack(spacing: ThemeSpace.s1) {
            Text("Slept").textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
            Text(NightSeries.duration(latest?.sleepSeconds))
                .textStyle(ThemeType.displayLarge)
                .foregroundStyle(theme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(ComponentMetrics.displayMinScale)
            if let a = latest?.sleepStart, let b = latest?.sleepEnd {
                Text("\(Self.clock(a)) – \(Self.clock(b))")
                    .textStyle(ThemeType.callout)
                    .foregroundStyle(theme.inkMuted)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func metricTile(_ label: String, _ value: String?, unit: String, series: [Double?]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: ThemeSpace.s1) {
                Text(label).textStyle(ThemeType.overline.regular).foregroundStyle(theme.inkMuted)
                HStack(alignment: .firstTextBaseline, spacing: ThemeSpace.s1) {
                    Text(value ?? "--").textStyle(ThemeType.metric).foregroundStyle(theme.ink).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(ComponentMetrics.metricMinScale)
                    Text(unit).textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
                }
                Sparkline(values: series).frame(height: ComponentMetrics.sparklineHeight)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var weekChart: some View {
        Card {
            VStack(alignment: .leading, spacing: ThemeSpace.s3) {
                HStack {
                    Text("Sleep · 7 nights")
                    Spacer()
                    if let avg = NightSeries.averageSleep(bars) { Text("avg \(NightSeries.duration(avg))") }
                }
                .textStyle(ThemeType.overline.regular)
                .foregroundStyle(theme.inkMuted)
                Chart(Array(bars.enumerated()), id: \.element.id) { i, bar in
                    BarMark(x: .value("Night", bar.day),
                            y: .value("Hours", Double(bar.sleepSeconds ?? 0) / 3600),
                            width: .ratio(ComponentMetrics.weekBarRatio))
                        .cornerRadius(ComponentMetrics.weekBarRadius)
                        .foregroundStyle(i == bars.count - 1 ? theme.accent : theme.inkFaint)
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let key = value.as(String.self), let bar = bars.first(where: { $0.day == key }) {
                                Text(bar.letter).textStyle(ThemeType.micro).foregroundStyle(theme.inkMuted)
                            }
                        }
                    }
                }
                .frame(height: ComponentMetrics.weekChartHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep, last 7 nights"
                            + (NightSeries.averageSleep(bars).map { ", average \(NightSeries.duration($0))" } ?? ""))
    }

    static func date(fromKey key: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: key).map { $0.addingTimeInterval(12 * 3600) }  // midday, safe across DST
    }

    static func clock(_ unix: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }
}

/// Tiny trend line for the last nights; gaps are skipped, the newest point gets a dot.
struct Sparkline: View {
    @Environment(\.theme) private var theme
    let values: [Double?]

    var body: some View {
        let pts = values.enumerated().compactMap { i, v in v.map { (i, $0) } }
        Chart {
            ForEach(pts, id: \.0) { i, v in
                LineMark(x: .value("i", i), y: .value("v", v))
                    .interpolationMethod(.linear)
                    .foregroundStyle(theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: ComponentMetrics.chartLine, lineCap: .round, lineJoin: .round))
            }
            if let last = pts.last {
                PointMark(x: .value("i", last.0), y: .value("v", last.1))
                    .foregroundStyle(theme.accent)
                    .symbolSize(ComponentMetrics.sparklineDotArea)
            }
        }
        .chartXScale(domain: 0...max(1, values.count - 1))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityHidden(true)
    }
}
