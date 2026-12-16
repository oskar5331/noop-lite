import SwiftUI

/// One row per night: sleep duration, resting HR, HRV (RMSSD). Numbers come from NightMetrics.
struct HistoryView: View {
    @EnvironmentObject private var repo: Repository

    var body: some View {
        NavigationStack {
            List {
                if repo.nights.isEmpty {
                    ContentUnavailableView("No nights yet",
                                           systemImage: "moon.zzz",
                                           description: Text("Wear the strap overnight, then sync. Nights appear here once history has been offloaded."))
                }
                ForEach(repo.nights) { night in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Self.title(night.day)).font(.headline)
                        HStack(spacing: 16) {
                            metric("Sleep", Self.duration(night.sleepSeconds))
                            metric("Resting HR", night.restingHR.map { "\($0) bpm" } ?? "--")
                            metric("HRV", night.hrvRmssd.map { String(format: "%.0f ms", $0) } ?? "--")
                        }
                    }
                    .padding(.vertical, 4)
                }
                if let err = repo.lastError {
                    Text(err).font(.footnote).foregroundStyle(.red)
                }
            }
            .navigationTitle("History")
            .refreshable { await repo.refresh() }
            .task { await repo.refresh() }
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }

    static func duration(_ seconds: Int?) -> String {
        guard let s = seconds else { return "--" }
        return "\(s / 3600)h \(String(format: "%02d", (s % 3600) / 60))m"
    }

    static func title(_ day: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return day }
        return d.formatted(.dateTime.weekday(.wide).day().month())
    }
}
