import SwiftUI
import Charts

/// Night: last night's sleep, sleep and wake times, resting HR, HRV (RMSSD) and a 7-night sleep chart.
struct NightView: View {
    @EnvironmentObject private var repo: Repository
    let onSettings: () -> Void

    private var latest: NightSummary? { repo.nights.first }

    private var bars: [NightBar] {
        let end = latest.flatMap { Self.date(fromKey: $0.day) } ?? Date()
        return NightSeries.lastSeven(repo.nights, endingOn: end)
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(onSettings: onSettings) {
                HStack(spacing: 8) {
                    StatusDot(color: latest == nil ? Glance.muted : Glance.accent)
                    Text(headerText)
                }
            }
            ScrollView {
                VStack(spacing: 24) {
                    slept
                    HStack(spacing: 10) {
                        metricTile("Resting HR", latest?.restingHR.map(String.init), unit: "bpm",
                                   series: bars.map { $0.restingHR.map(Double.init) })
                        metricTile("HRV · RMSSD", latest?.hrvRmssd.map { String(Int($0.rounded())) }, unit: "ms",
                                   series: bars.map(\.hrvRmssd))
                    }
                    weekChart
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 12)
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
        VStack(spacing: 2) {
            Text("Slept").font(.system(size: 14)).foregroundStyle(Glance.secondary)
            Text(NightSeries.duration(latest?.sleepSeconds))
                .font(.system(size: 88, weight: .bold))
                .tracking(-4)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let a = latest?.sleepStart, let b = latest?.sleepEnd {
                Text("\(Self.clock(a)) – \(Self.clock(b))")
                    .font(.system(size: 15))
                    .foregroundStyle(Glance.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func metricTile(_ label: String, _ value: String?, unit: String, series: [Double?]) -> some View {
        GlanceCard {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.system(size: 13)).foregroundStyle(Glance.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value ?? "--").font(.system(size: 44, weight: .bold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(unit).font(.system(size: 15)).foregroundStyle(Glance.secondary)
                }
                Sparkline(values: series).frame(height: 32)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var weekChart: some View {
        GlanceCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Sleep · 7 nights")
                    Spacer()
                    if let avg = NightSeries.averageSleep(bars) { Text("avg \(NightSeries.duration(avg))") }
                }
                .font(.system(size: 13))
                .foregroundStyle(Glance.secondary)
                Chart(Array(bars.enumerated()), id: \.element.id) { i, bar in
                    BarMark(x: .value("Night", bar.day),
                            y: .value("Hours", Double(bar.sleepSeconds ?? 0) / 3600),
                            width: .ratio(0.82))
                        .cornerRadius(4)
                        .foregroundStyle(i == bars.count - 1 ? Glance.accent : Glance.muted)
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let key = value.as(String.self), let bar = bars.first(where: { $0.day == key }) {
                                Text(bar.letter).font(.system(size: 11)).foregroundStyle(Glance.secondary)
                            }
                        }
                    }
                }
                .frame(height: 110)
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
    let values: [Double?]

    var body: some View {
        let pts = values.enumerated().compactMap { i, v in v.map { (i, $0) } }
        Chart {
            ForEach(pts, id: \.0) { i, v in
                LineMark(x: .value("i", i), y: .value("v", v))
                    .interpolationMethod(.linear)
                    .foregroundStyle(Glance.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let last = pts.last {
                PointMark(x: .value("i", last.0), y: .value("v", last.1))
                    .foregroundStyle(Glance.accent)
                    .symbolSize(40)
            }
        }
        .chartXScale(domain: 0...max(1, values.count - 1))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityHidden(true)
    }
}
