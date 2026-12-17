import SwiftUI
import Charts

/// Live mode readout on Now: the last 5 minutes of heart rate, a rolling HRV (RMSSD) from the latest
/// beats, and the strap's motion stream while the app is open.
struct LiveSection: View {
    @EnvironmentObject private var live: LiveState

    var body: some View {
        Section("Live") {
            if live.hrRecent.count >= 2 {
                Chart(live.hrRecent, id: \.at) { p in
                    LineMark(x: .value("Time", p.at), y: .value("bpm", p.bpm))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(.red)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis(.hidden)
                .frame(height: 90)
            } else {
                Text("Heart rate chart starts once beats arrive.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            LabeledContent("HRV (last \(live.rrRecent.count) beats)",
                           value: LiveMetrics.rmssd(live.rrRecent).map { "\(Int($0.rounded())) ms" } ?? "--")
            if let hz = live.motionSamplesPerSecond {
                LabeledContent("Motion", value: motionLabel(live.motionIntensity))
                if live.motionRecent.count >= 2 {
                    Chart(Array(live.motionRecent.enumerated()), id: \.offset) { i, v in
                        BarMark(x: .value("s", i), y: .value("g", v))
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 40)
                }
                LabeledContent("Motion stream", value: "\(hz) readings/s")
            }
        }
    }

    private func motionLabel(_ g: Double?) -> String {
        guard let g else { return "--" }
        switch g {
        case ..<0.03: return "Still"
        case ..<0.15: return "Light"
        case ..<0.4: return "Moving"
        default: return "Vigorous"
        }
    }
}
