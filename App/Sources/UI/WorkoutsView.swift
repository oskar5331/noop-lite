import SwiftUI
import WhoopStore

/// Workouts page: past workouts newest first, grouped by month. The play button opens the setup sheet, or the recording while a workout runs.
struct WorkoutsView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    /// The page is on screen: the list loads then, and again after a workout starts or ends.
    let isCurrent: Bool
    @ObservedObject var workout: WorkoutRecorder
    let onSettings: () -> Void
    let onNew: () -> Void
    let onRecording: () -> Void
    @State private var summaries: [WorkoutSummary]?
    @State private var loadedAt = Date()
    @State private var opened: WorkoutRef?

    private struct RefreshKey: Hashable {
        let isCurrent: Bool
        let activeWorkoutId: Int64?
    }

    var body: some View {
        VStack(spacing: 0) {
            StatusLine(onSettings: onSettings) { StrapStatusItems() }
            HStack {
                Text("Workouts").textStyle(ThemeType.title)
                Spacer()
                IconButton(systemImage: "play.fill", label: workout.active == nil ? "New workout" : "Open recording",
                           tint: theme.accent, action: workout.active == nil ? onNew : onRecording)
            }
            .padding(.horizontal, ThemeSpace.s5)
            .padding(.top, ThemeSpace.s3)
            content
        }
        .task(id: RefreshKey(isCurrent: isCurrent, activeWorkoutId: workout.active?.workoutId)) {
            guard isCurrent else { return }
            summaries = await model.loadWorkoutSummaries()
            loadedAt = Date()
        }
        .sheet(item: $opened) { WorkoutSummaryView(workoutId: $0.id).floatingMarkHost().themed() }
    }

    @ViewBuilder private var content: some View {
        if let summaries, !summaries.isEmpty {
            let groups = WorkoutText.groupedByMonth(summaries, date: { Self.start(of: $0) }, now: loadedAt,
                                                    calendar: .current)
            List {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group.items, id: \.record.id) { item in
                            Button { opened = WorkoutRef(id: item.record.id) } label: { row(item) }
                                .buttonStyle(.plain)
                        }
                    } header: {
                        GroupHeader(group.title)
                    }
                    .groupedRows()
                }
            }
            .groupedList()
        } else {
            Spacer()
            if summaries != nil {
                Text("No workouts yet").textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
            }
            Spacer()
        }
    }

    private static func start(of summary: WorkoutSummary) -> Date {
        Date(timeIntervalSince1970: TimeInterval(summary.record.startedAt))
    }

    private func row(_ summary: WorkoutSummary) -> some View {
        let record = summary.record
        return VStack(alignment: .leading, spacing: ThemeSpace.s1) {
            HStack(spacing: ThemeSpace.s2) {
                Text(record.activity ?? "Workout").textStyle(ThemeType.headline).lineLimit(1)
                if record.endedAt != nil && !record.reviewed {
                    ResultChip(kind: .waiting, text: "Review")
                }
            }
            Text(WorkoutText.summaryLine(startedAt: record.startedAt, endedAt: record.endedAt,
                                         avgBpm: summary.hr?.avgBpm, maxBpm: summary.hr?.maxBpm,
                                         now: loadedAt, calendar: .current))
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.inkMuted)
                .monospacedDigit()
        }
        .padding(.vertical, ThemeSpace.s1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
