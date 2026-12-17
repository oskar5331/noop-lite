import SwiftUI
import WhoopProtocol

/// The Alarm page: hero (or the "Alarms not set" card), the alarm list under a blurred bottom bar, the
/// confirm sheet, the undo toast and the add/edit sheet.
struct AlarmView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    let onSettings: () -> Void
    /// True while the edit sheet or confirm dialog is up, so the ring cover waits for it to close.
    @Binding var editorOpen: Bool

    enum EditTarget: Identifiable {
        case new
        case existing(StrapAlarm)
        var id: UUID {
            switch self {
            case .new: return Self.newId
            case .existing(let alarm): return alarm.id
            }
        }
        private static let newId = UUID()
        var alarm: StrapAlarm? {
            if case .existing(let alarm) = self { return alarm }
            return nil
        }
    }

    @State private var editing: EditTarget?
    @State private var confirm: AlarmConfirm?
    @State private var toast: AlarmToastContent?
    @State private var highlighted: UUID?
    @State private var heroTransition: AlarmHeroTransition = .slideUp
    private let calendar = Calendar.autoupdatingCurrent

    var body: some View {
        TimelineView(.periodic(from: Date(), by: GlanceText.syncedRefreshSeconds)) { context in
            page(now: context.date)
        }
        .sheet(item: $editing) { target in
            AlarmEditSheet(alarm: target.alarm, onDelete: { delete($0) }).themed()
        }
        .onChange(of: editing != nil || confirm != nil) { _, open in editorOpen = open }
        .onChange(of: model.ringing != nil) { _, ringing in
            // A cover cannot present over a sheet or dialog, so the ring closes them.
            if ringing { editing = nil; confirm = nil }
        }
    }

    private func page(now: Date) -> some View {
        let next = model.nextOccurrence(now: now, calendar: calendar)
        let notSet = model.alarmsNotSet(now: now, calendar: calendar)
        return VStack(spacing: 0) {
            StatusLine(onSettings: onSettings, onAdd: { editing = .new }) {
                StatusDot(color: notSet ? theme.inkFaint : theme.accent)
                Text(notSet ? "Alarms not set" : "Alarms")
            }
            ScrollViewReader { proxy in
                VStack(spacing: ThemeSpace.s4) {
                    top(next: next, notSet: notSet, now: now, proxy: proxy)
                    AlarmListSection(alarms: model.alarms, now: now, calendar: calendar, highlighted: highlighted,
                                     onEdit: { editing = .existing($0) }, onToggle: setEnabled(_:_:),
                                     onSkip: { confirm = .skip([$0.id]) }, onUndoSkip: { model.undoSkip(id: $0.id) },
                                     onDelete: { delete($0) })
                        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
                }
            }
        }
        .confirmationDialog(confirmTitle(now: now), isPresented: confirmShown, titleVisibility: .visible,
                            presenting: confirm) { item in
            Button(item.actionTitle) { perform(item, now: now) }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: highlighted) { await clearHighlight() }
    }

    // MARK: Top

    @ViewBuilder
    private func top(next: AlarmOccurrence?, notSet: Bool, now: Date, proxy: ScrollViewProxy) -> some View {
        if notSet {
            AlarmsNotSetCard(reason: notSetReason, onReconnect: reconnect)
                .padding(.horizontal, ThemeSpace.s5)
        } else {
            AlarmHero(content: heroContent(next, now: now), transition: heroTransition,
                      onTapTime: { reveal(next, proxy: proxy) },
                      onSkip: { heroSkip(next) }, onEdit: { heroEdit(next) })
                .onChange(of: next?.fireAt) { _, _ in pickNextTransition() }
        }
    }

    private func pickNextTransition() {
        var generator = SystemRandomNumberGenerator()
        heroTransition = AlarmHeroTransition.random(avoiding: heroTransition, using: &generator)
    }

    private func heroContent(_ next: AlarmOccurrence?, now: Date) -> AlarmHeroContent? {
        let members = alarms(in: next)
        guard let next, !members.isEmpty else { return nil }
        return AlarmHeroContent(time: AlarmListText.ringingTime(fire: next.fireAt, calendar: calendar),
                                day: AlarmListText.dayWord(of: next.fireAt, now: now, calendar: calendar),
                                countdown: AlarmListText.heroCountdown(fire: next.fireAt, now: now),
                                isOneOff: members.allSatisfy(\.isOneOff),
                                // One skip at a time: a held skip is changed with the row's Undo skip swipe.
                                canSkip: !members.contains { AlarmSwipe.skippedRing(of: $0, now: now) != nil })
    }

    /// The alarms that ring together in an occurrence, in a stable order (label, then id).
    private func alarms(in occurrence: AlarmOccurrence?) -> [StrapAlarm] {
        guard let occurrence else { return [] }
        let ids = Set(occurrence.alarmIds)
        return model.alarms.filter { ids.contains($0.id) }
            .sorted { ($0.label, $0.id.uuidString) < ($1.label, $1.id.uuidString) }
    }

    private func reveal(_ next: AlarmOccurrence?, proxy: ScrollViewProxy) {
        guard let id = alarms(in: next).first?.id else { return }
        highlighted = id
        withAnimation { proxy.scrollTo(id, anchor: .center) }
    }

    private func clearHighlight() async {
        guard highlighted != nil else { return }
        do {
            try await Task.sleep(nanoseconds: UInt64(AlarmListTiming.highlightSeconds * 1_000_000_000))
            withAnimation { highlighted = nil }
        } catch {
            // Cancelled by a newer highlight, which starts its own timer.
        }
    }

    private func heroSkip(_ next: AlarmOccurrence?) {
        let members = alarms(in: next)
        guard !members.isEmpty else { return }
        let ids = members.map(\.id)
        confirm = members.allSatisfy(\.isOneOff) ? .turnOff(ids) : .skip(ids)
    }

    /// Edit opens the first alarm of the occurrence (by label, then id); the rest are in the list.
    private func heroEdit(_ next: AlarmOccurrence?) {
        guard let alarm = alarms(in: next).first else { return }
        editing = .existing(alarm)
    }

    private var notSetReason: AlarmNotSetReason {
        AlarmNotSetReason.choose(lastSyncError: live.lastSyncError, connected: live.connected)
    }

    private func reconnect() {
        AlarmsNotSetCard.perform(notSetReason, scan: { model.scan() },
                                 retry: { model.refreshAlarms(reason: "user", forceRewrite: true) })
    }

    // MARK: Bottom bar and toast

    private var bottomBar: some View {
        VStack(spacing: ThemeSpace.s2) {
            if let toast {
                AlarmToast(content: toast, onUndo: { undo(toast) }, onExpire: { dismissToast(toast) })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func show(_ text: String, previous: [StrapAlarm], deletedIndex: Int? = nil) {
        withAnimation { toast = AlarmToastContent(text: text, previous: previous, deletedIndex: deletedIndex) }
    }

    private func undo(_ content: AlarmToastContent) {
        model.restore(alarms: content.previous, deletedIndex: content.deletedIndex)
        dismissToast(content)
    }

    private func dismissToast(_ content: AlarmToastContent) {
        guard toast?.id == content.id else { return }
        withAnimation { toast = nil }
    }

    // MARK: Confirm and actions

    private var confirmShown: Binding<Bool> {
        Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })
    }

    private func confirmTitle(now: Date) -> String {
        guard let confirm, let alarm = representative(of: confirm) else { return "" }
        return confirm.title(alarm: alarm, now: now, calendar: calendar)
    }

    /// The alarm a confirm is worded after: the first repeating one (a skip names its next ring).
    private func representative(of item: AlarmConfirm) -> StrapAlarm? {
        let members = item.alarmIds.compactMap { id in model.alarms.first { $0.id == id } }
        return members.first { !$0.isOneOff } ?? members.first
    }

    private func perform(_ item: AlarmConfirm, now: Date) {
        let members = item.alarmIds.compactMap { id in model.alarms.first { $0.id == id } }
        guard let lead = representative(of: item) else { return }
        switch item {
        case .skip:
            let fire = AlarmPlanner.nextOccurrence(of: lead, after: now, calendar: calendar)
            let changed = model.editAlarms(ids: item.alarmIds) { alarm in
                if alarm.isOneOff {
                    alarm.enabled = false
                    return true
                }
                return AlarmSkip.skipNext(&alarm, now: now, calendar: calendar)
            }
            guard changed, let fire else { return }
            show(AlarmListText.skippedToast(minutes: lead.minutes, fire: fire, now: now, calendar: calendar),
                 previous: members)
        case .turnOff:
            model.editAlarms(ids: item.alarmIds) { alarm in
                alarm.enabled = false
                return true
            }
            show(AlarmListText.turnedOffToast(minutes: lead.minutes), previous: members)
        }
    }

    /// Turning on never asks; turning off asks first (the switch stays on until confirmed).
    private func setEnabled(_ alarm: StrapAlarm, _ enabled: Bool) {
        if enabled { model.setEnabled(id: alarm.id, true) } else { confirm = .turnOff([alarm.id]) }
    }

    private func delete(_ alarm: StrapAlarm) {
        let index = model.alarms.firstIndex { $0.id == alarm.id }
        model.deleteAlarm(id: alarm.id)
        show(AlarmListText.deletedToast(minutes: alarm.minutes), previous: [alarm], deletedIndex: index)
    }
}
