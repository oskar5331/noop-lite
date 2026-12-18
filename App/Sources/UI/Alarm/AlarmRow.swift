import SwiftUI
import WhoopProtocol

/// One alarm in the list: time (muted when off), an amber "Skips …" pill, "Label · Days", and the switch.
/// Tapping the text edits; the switch tints amber while the next ring is skipped.
struct AlarmRow: View {
    @Environment(\.theme) private var theme
    let alarm: StrapAlarm
    let subtitle: String
    /// The pill text while the next ring is skipped.
    let skipPill: String?
    let isOn: Binding<Bool>
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: ThemeSpace.s3) {
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: ThemeSpace.s1) {
                    HStack(spacing: ThemeSpace.s2) {
                        Text(AlarmText.clock(alarm.minutes))
                            .textStyle(ThemeType.title)
                            .monospacedDigit()
                            .foregroundStyle(alarm.enabled ? theme.ink : theme.inkMuted)
                        if let skipPill { NoticeBadge(text: skipPill) }
                    }
                    if !subtitle.isEmpty {
                        Text(subtitle).textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(["Alarm \(AlarmText.clock(alarm.minutes))", subtitle].filter { !$0.isEmpty }
                .joined(separator: ", "))
            .accessibilityHint("Edit")
            Toggle(isOn: isOn) { EmptyView() }
                .toggleStyle(ThemeToggleStyle(onColor: skipPill == nil ? nil : theme.warning))
                .fixedSize()
                .accessibilityLabel("\(AlarmText.clock(alarm.minutes)) alarm")
        }
    }
}
