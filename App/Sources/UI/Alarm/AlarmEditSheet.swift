import SwiftUI
import WhoopProtocol

/// Add or edit one alarm: wheel time, repeat days (none = rings once), label, Skip switch, Buzz group, Delete.
struct AlarmEditSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    /// Nil adds a new alarm.
    let alarm: StrapAlarm?
    let onDelete: (StrapAlarm) -> Void
    @State private var draft: AlarmDraft
    /// Fixed when the sheet opens so the wheel date and the Skip date stay put.
    @State private var openedAt = Date()
    private let calendar = Calendar.autoupdatingCurrent

    init(alarm: StrapAlarm?, onDelete: @escaping (StrapAlarm) -> Void) {
        self.alarm = alarm
        self.onDelete = onDelete
        _draft = State(initialValue: AlarmDraft(alarm))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            List {
                timeSection
                daysSection
                detailsSection
                buzzSection
                deleteSection
            }
            .groupedList()
        }
        .background(theme.bg.ignoresSafeArea())
    }

    private var topBar: some View {
        HStack {
            Button("Cancel") { dismiss() }.foregroundStyle(theme.inkMuted)
            Spacer()
            Text(alarm == nil ? "New alarm" : "Edit alarm").textStyle(ThemeType.headline)
            Spacer()
            Button("Save", action: save).textStyle(ThemeType.headline).foregroundStyle(theme.accent)
        }
        .textStyle(ThemeType.body)
        .frame(minHeight: ThemeSize.touchMin)
        .padding(.horizontal, ThemeSpace.s5)
        .padding(.top, ThemeSpace.s2)
    }

    // MARK: Sections

    private var wheel: Binding<Date> {
        Binding(get: { AlarmDraft.wheelDate(minutes: draft.minutes, now: openedAt, calendar: calendar) },
                set: { draft.minutes = AlarmDraft.minutes(of: $0, calendar: calendar) })
    }

    private var timeSection: some View {
        Section {
            DatePicker("Time", selection: wheel, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
        }
        .groupedRows()
    }

    private var daysSection: some View {
        Section {
            DayChips(days: AlarmDays.displayOrder, selected: draft.weekdays, letter: AlarmDays.letter,
                     name: AlarmDays.name) { draft.toggleDay($0) }
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets(top: ThemeSpace.s2, leading: ThemeSpace.s2,
                                          bottom: ThemeSpace.s2, trailing: ThemeSpace.s2))
        } header: {
            GroupHeader("Repeat")
        } footer: {
            GroupFooter(draft.isOneOff ? "No day selected: rings once." : "Rings on the selected days.")
        }
        .groupedRows()
    }

    private var detailsSection: some View {
        Section {
            HStack(spacing: ThemeSpace.s3) {
                Text("Label")
                TextField("Optional", text: $draft.label)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(theme.inkMuted)
                    .submitLabel(.done)
            }
            if alarm != nil, !draft.isOneOff, let target = draft.skipTarget(now: openedAt, calendar: calendar) {
                Toggle(isOn: $draft.skipNext) { Text("Skip \(AlarmListText.dateWord(of: target, calendar: calendar))") }
                    .toggleStyle(ThemeToggleStyle(onColor: theme.warning))
            }
        }
        .groupedRows()
    }

    private var buzzSection: some View {
        let canBuzz = live.connected && live.encryptedBond
        return Section {
            ActionRow(title: "Test buzz") { model.testBuzz() }
                .disabled(!canBuzz)
                .opacity(canBuzz ? 1 : ComponentMetrics.disabledOpacity)
            Toggle(isOn: $draft.crescendo) { Text("Crescendo") }
        } header: {
            GroupHeader("Buzz")
        } footer: {
            if !canBuzz { GroupFooter("Connect the strap to test the buzz.") }
        }
        .groupedRows()
    }

    @ViewBuilder private var deleteSection: some View {
        if let alarm {
            Section {
                ActionRow(title: "Delete alarm", destructive: true) {
                    onDelete(alarm)
                    dismiss()
                }
            }
            .groupedRows()
        }
    }

    private func save() {
        let built = draft.alarm(now: openedAt, calendar: calendar)
        if alarm == nil { model.addAlarm(built) } else { model.updateAlarm(built) }
        dismiss()
    }
}
