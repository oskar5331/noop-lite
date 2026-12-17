import SwiftUI
import WhoopProtocol

/// The Alarm page: hero (or the "Alarms not set" card), the alarm list under a blurred bottom bar, the
/// confirm sheet, the undo toast and the add/edit sheet.
struct AlarmView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    let onSettings: () -> Void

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
                                     onSkip: { confirm = .skip($0.id) }, onUndoSkip: { model.undoSkip(id: $0.id) },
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
            AlarmsNotSetCard(reason: AlarmNotSetReason.choose(lastSyncError: live.lastSyncError),
                             onReconnect: reconnect)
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
        guard let next, let alarm = alarm(in: next) else { return nil }
        return AlarmHeroContent(time: AlarmListText.ringingTime(fire: next.fireAt, calendar: calendar),
                                day: AlarmListText.heroDay(fire: next.fireAt, now: now, calendar: calendar),
                                countdown: AlarmListText.heroCountdown(fire: next.fireAt, now: now),
                                isOneOff: alarm.isOneOff)
    }

    private func alarm(in occurrence: AlarmOccurrence) -> StrapAlarm? {
        guard let id = occurrence.alarmIds.first else { return nil }
        return model.alarms.first { $0.id == id }
    }

    private func reveal(_ next: AlarmOccurrence?, proxy: ScrollViewProxy) {
        guard let id = next?.alarmIds.first else { return }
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
        guard let next, let alarm = alarm(in: next) else { return }
        confirm = alarm.isOneOff ? .turnOff(alarm.id) : .skip(alarm.id)
    }

    private func heroEdit(_ next: AlarmOccurrence?) {
        guard let next, let alarm = alarm(in: next) else { return }
        editing = .existing(alarm)
    }

    private func reconnect() {
        AlarmsNotSetCard.open(settingsFor: AlarmNotSetReason.choose(lastSyncError: live.lastSyncError),
                              scan: { model.scan() })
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

    private func show(_ text: String, previous: [StrapAlarm]) {
        withAnimation { toast = AlarmToastContent(text: text, previous: previous) }
    }

    private func undo(_ content: AlarmToastContent) {
        model.restore(content.previous)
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
        guard let confirm, let alarm = model.alarms.first(where: { $0.id == confirm.alarmId }) else { return "" }
        return confirm.title(alarm: alarm, now: now, calendar: calendar)
    }

    private func perform(_ item: AlarmConfirm, now: Date) {
        guard let alarm = model.alarms.first(where: { $0.id == item.alarmId }) else { return }
        let previous = model.alarms
        switch item {
        case .skip:
            guard let fire = AlarmPlanner.nextOccurrence(of: alarm, after: now, calendar: calendar) else { return }
            model.skipNext(id: alarm.id, now: now, calendar: calendar)
            show(AlarmListText.skippedToast(minutes: alarm.minutes, fire: fire, now: now, calendar: calendar),
                 previous: previous)
        case .turnOff:
            model.setEnabled(id: alarm.id, false)
            show(AlarmListText.turnedOffToast(minutes: alarm.minutes), previous: previous)
        }
    }

    /// Turning on never asks; turning off asks first (the switch stays on until confirmed).
    private func setEnabled(_ alarm: StrapAlarm, _ enabled: Bool) {
        if enabled { model.setEnabled(id: alarm.id, true) } else { confirm = .turnOff(alarm.id) }
    }

    private func delete(_ alarm: StrapAlarm) {
        let previous = model.alarms
        model.deleteAlarm(id: alarm.id)
        show(AlarmListText.deletedToast(minutes: alarm.minutes), previous: previous)
    }
}
