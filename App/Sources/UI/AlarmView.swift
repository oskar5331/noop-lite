import SwiftUI

/// Alarm: big wake time, on/off, repeat days and a one-pulse test buzz.
struct AlarmView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    let onSettings: () -> Void
    @State private var editingTime = false

    var body: some View {
        VStack(spacing: 0) {
            StatusLine(onSettings: onSettings) {
                StatusDot(color: model.alarmEnabled ? theme.accent : theme.inkFaint)
                Text("Silent alarm")
            }
            Spacer(minLength: ThemeSpace.s3)
            VStack(spacing: ThemeSpace.s6) {
                Text("Wake at").textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
                wakeTime
                onOff
                DayChips(days: AlarmDays.displayOrder, selected: model.alarmWeekdays,
                         letter: AlarmDays.letter, name: AlarmDays.name) { day in
                    model.alarmWeekdays = AlarmDays.toggled(day, in: model.alarmWeekdays)
                    if model.alarmEnabled { model.applySmartAlarm() }
                }
                Button { model.testBuzz() } label: {
                    Label("Test buzz", systemImage: "iphone.radiowaves.left.and.right")
                }
                .buttonStyle(.secondaryCompact)
                .disabled(!(live.connected && live.encryptedBond))
            }
            .padding(.horizontal, ThemeSpace.s5)
            Spacer(minLength: ThemeSpace.s3)
        }
        .sheet(isPresented: $editingTime, onDismiss: {
            // Arm once with the final time, not on every wheel step.
            if model.alarmEnabled { model.applySmartAlarm() }
        }) { timeSheet.themed() }
    }

    private var wakeTime: some View {
        Button { editingTime = true } label: {
            Text(AlarmText.clock(model.alarmMinutes))
                .textStyle(ThemeType.displayTime)
                .monospacedDigit()
                .foregroundStyle(model.alarmEnabled ? theme.ink : theme.inkMuted)
                .lineLimit(1)
                .minimumScaleFactor(ComponentMetrics.displayMinScale)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Wake at \(AlarmText.clock(model.alarmMinutes))")
        .accessibilityHint("Change wake time")
    }

    private var onOff: some View {
        TimelineView(.periodic(from: .now, by: GlanceText.syncedRefreshSeconds)) { ctx in
            Toggle(isOn: Binding(
                get: { model.alarmEnabled },
                set: { model.alarmEnabled = $0; model.applySmartAlarm() })) {
                Text(statusText(now: ctx.date))
                    .textStyle(ThemeType.body)
                    .foregroundStyle(theme.inkMuted)
            }
            .toggleStyle(ThemeToggleStyle())
            .fixedSize()
            .accessibilityLabel("Alarm on")
        }
    }

    private func statusText(now: Date) -> String {
        guard model.alarmEnabled else { return "Off" }
        guard let next = AppModel.nextSmartAlarmDate(minutes: model.alarmMinutes, weekdays: model.alarmWeekdays,
                                                     from: now) else { return "On" }
        return "On · \(AlarmText.countdown(from: now, to: next))"
    }

    private var alarmTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: model.alarmMinutes / 60, minute: model.alarmMinutes % 60,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                model.alarmMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0)
            })
    }

    private var timeSheet: some View {
        VStack(spacing: ThemeSpace.s4) {
            DatePicker("Wake time", selection: alarmTime, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
            Button("Done") { editingTime = false }
                .buttonStyle(.primary)
        }
        .padding(ThemeSpace.s5)
        .presentationDetents([.height(ComponentMetrics.timeSheetHeight)])
        .presentationBackground(theme.bg)
    }
}
