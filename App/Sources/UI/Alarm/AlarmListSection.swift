import SwiftUI
import WhoopProtocol

/// The alarm rows with their swipe actions, ordered by time of day. The list scrolls under whatever
/// the caller puts in a bottom safe-area inset.
struct AlarmListSection: View {
    @Environment(\.theme) private var theme
    let alarms: [StrapAlarm]
    let now: Date
    let calendar: Calendar
    let highlighted: UUID?
    let onEdit: (StrapAlarm) -> Void
    let onToggle: (StrapAlarm, Bool) -> Void
    let onSkip: (StrapAlarm) -> Void
    let onUndoSkip: (StrapAlarm) -> Void
    let onDelete: (StrapAlarm) -> Void

    private var sorted: [StrapAlarm] {
        alarms.sorted { ($0.minutes, $0.id.uuidString) < ($1.minutes, $1.id.uuidString) }
    }

    var body: some View {
        List {
            ForEach(sorted, id: \.id) { alarm in
                row(alarm)
                    .listRowBackground(highlighted == alarm.id ? theme.successSoft : theme.surface)
                    .listRowSeparatorTint(theme.surface2)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { swipeButtons(alarm) }
            }
        }
        .groupedList()
    }

    private func row(_ alarm: StrapAlarm) -> some View {
        let next = AlarmPlanner.nextOccurrence(of: alarm, after: now, calendar: calendar)
        let skipped = AlarmSwipe.skippedRing(of: alarm, now: now)
        return AlarmRow(alarm: alarm,
                        subtitle: AlarmListText.subtitle(of: alarm, next: next, now: now, calendar: calendar),
                        skipPill: skipped.map { AlarmListText.skipPill(skipped: $0, now: now, calendar: calendar) },
                        isOn: Binding(get: { alarm.enabled }, set: { onToggle(alarm, $0) }),
                        onEdit: { onEdit(alarm) })
    }

    @ViewBuilder private func swipeButtons(_ alarm: StrapAlarm) -> some View {
        ForEach(AlarmSwipe.actions(for: alarm, now: now), id: \.self) { action in
            switch action {
            case .skipNext:
                Button { onSkip(alarm) } label: { Label("Skip next", systemImage: "forward.end") }
                    .tint(theme.warning)
            case .undoSkip:
                Button { onUndoSkip(alarm) } label: { Label("Undo skip", systemImage: "arrow.uturn.backward") }
                    .tint(theme.success)
            case .delete:
                Button { onDelete(alarm) } label: { Label("Delete", systemImage: "trash") }
                    .tint(theme.danger)
            }
        }
    }
}
