import SwiftUI

/// 51 × 31 switch. On: accent track. Off: surface-2 track. Knob white in every theme.
struct ThemeToggleStyle: ToggleStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    /// Track colour when on; nil is the accent (a skipped alarm uses the warning role).
    var onColor: Color?

    init(onColor: Color? = nil) { self.onColor = onColor }

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: ThemeSpace.s3) {
            configuration.label
            Spacer(minLength: 0)
            Switch(isOn: configuration.isOn, onColor: onColor ?? theme.accent, offColor: theme.surface2)
                .onTapGesture { withAnimation(.easeInOut(duration: ComponentMetrics.toggleAnimationSeconds)) {
                    configuration.isOn.toggle()
                } }
        }
        .contentShape(Rectangle())
        .opacity(isEnabled ? 1 : ComponentMetrics.disabledOpacity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAction { configuration.isOn.toggle() }
    }

    private struct Switch: View {
        let isOn: Bool
        let onColor: Color
        let offColor: Color

        var body: some View {
            Capsule()
                .fill(isOn ? onColor : offColor)
                .frame(width: ComponentMetrics.toggleWidth, height: ComponentMetrics.toggleHeight)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Theme.toggleKnob)
                        .frame(width: ComponentMetrics.toggleKnob, height: ComponentMetrics.toggleKnob)
                        .padding(ComponentMetrics.toggleInset)
                }
                .frame(minHeight: ThemeSize.touchMin)
                .contentShape(Rectangle())
        }
    }
}
