import SwiftUI

/// Alarm: big wake time, on/off, repeat days and a one-pulse test buzz.
struct AlarmView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    let onSettings: () -> Void
    @State private var editingTime = false

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(onSettings: onSettings) {
                HStack(spacing: 8) {
                    StatusDot(color: model.alarmEnabled ? Glance.accent : Glance.muted)
                    Text("Silent alarm")
                }
            }
            Spacer(minLength: 12)
            VStack(spacing: 28) {
                Text("Wake at").font(.system(size: 14)).foregroundStyle(Glance.secondary)
                Button { editingTime = true } label: {
                    Text(AlarmText.clock(model.alarmMinutes))
                        .font(.system(size: 104, weight: .bold))
                        .tracking(-5)
                        .monospacedDigit()
                        .foregroundStyle(model.alarmEnabled ? Glance.text : Glance.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Wake at \(AlarmText.clock(model.alarmMinutes))")
                .accessibilityHint("Change wake time")

                onOff
                days
                testBuzz
            }
            .padding(.horizontal, 20)
            Spacer(minLength: 12)
        }
        .sheet(isPresented: $editingTime, onDismiss: {
            // Arm once with the final time, not on every wheel step.
            if model.alarmEnabled { model.applySmartAlarm() }
        }) { timeSheet }
    }

    private var onOff: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            HStack(spacing: 12) {
                Text(statusText(now: ctx.date))
                    .font(.system(size: 16))
                    .foregroundStyle(Glance.secondary)
                Toggle("Alarm on", isOn: Binding(
                    get: { model.alarmEnabled },
                    set: { model.alarmEnabled = $0; model.applySmartAlarm() }))
                    .labelsHidden()
                    .tint(Glance.accent)
            }
        }
    }

    private func statusText(now: Date) -> String {
        guard model.alarmEnabled else { return "Off" }
        guard let next = AppModel.nextSmartAlarmDate(minutes: model.alarmMinutes, weekdays: model.alarmWeekdays,
                                                     from: now) else { return "On" }
        return "On · \(AlarmText.countdown(from: now, to: next))"
    }

    private var days: some View {
        HStack(spacing: 6) {
            ForEach(AlarmDays.displayOrder, id: \.self) { day in
                let on = model.alarmWeekdays.contains(day)
                Button {
                    model.alarmWeekdays = AlarmDays.toggled(day, in: model.alarmWeekdays)
                    if model.alarmEnabled { model.applySmartAlarm() }
                } label: {
                    Text(AlarmDays.letter(day))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(on ? Glance.onAccent : Glance.secondary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(on ? Glance.accent : Color.clear))
                        .overlay(Circle().strokeBorder(on ? Color.clear : Glance.muted, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AlarmDays.name(day))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Repeat days")
    }

    private var testBuzz: some View {
        Button { model.testBuzz() } label: {
            Label("Test buzz", systemImage: "iphone.radiowaves.left.and.right")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Glance.text)
                .padding(.horizontal, 28)
                .frame(minHeight: 52)
                .background(Capsule().fill(Glance.card))
                .overlay(Capsule().strokeBorder(Glance.muted, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!(live.connected && live.encryptedBond))
        .opacity(live.connected && live.encryptedBond ? 1 : 0.5)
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
        VStack(spacing: 16) {
            DatePicker("Wake time", selection: alarmTime, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
            Button("Done") { editingTime = false }
                .font(.system(size: 16, weight: .semibold))
        }
        .padding()
        .presentationDetents([.height(300)])
        .tint(Glance.accent)
    }
}
