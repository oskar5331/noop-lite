import SwiftUI

/// Placeholder alarm screen: the list with an on/off switch each. The real screens replace it (unit U3).
struct AlarmView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    let onSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            StatusLine(onSettings: onSettings) {
                StatusDot(color: model.alarmsNotSet ? theme.inkFaint : theme.accent)
                Text(model.alarmsNotSet ? "Alarms not set" : "Alarms")
            }
            Spacer(minLength: ThemeSpace.s3)
            VStack(spacing: ThemeSpace.s4) {
                ForEach(model.alarms, id: \.id) { alarm in
                    Toggle(isOn: Binding(get: { alarm.enabled },
                                         set: { model.setEnabled(id: alarm.id, $0) })) {
                        Text(AlarmText.clock(alarm.minutes))
                            .textStyle(ThemeType.body)
                            .monospacedDigit()
                            .foregroundStyle(alarm.enabled ? theme.ink : theme.inkMuted)
                    }
                    .toggleStyle(ThemeToggleStyle())
                    .accessibilityLabel("Alarm at \(AlarmText.clock(alarm.minutes))")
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
    }
}
