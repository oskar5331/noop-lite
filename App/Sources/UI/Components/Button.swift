import SwiftUI

/// Round 44 pt icon button on surface (gear, close, pulse). Icon in ink-muted unless tinted.
struct IconButton: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let label: String
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: ComponentMetrics.iconGlyph, weight: .medium))
                .foregroundStyle(tint ?? theme.inkMuted)
                .frame(width: ThemeSize.touchMin, height: ThemeSize.touchMin)
                .background(theme.surface, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Primary button: accent fill, on-accent label, radius-md, 50 pt tall. One per screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(ThemeType.headline)
            .foregroundStyle(theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: ComponentMetrics.buttonHeight)
            .padding(.horizontal, ThemeSpace.s5)
            .background(theme.accent, in: RoundedRectangle(cornerRadius: ThemeRadius.md, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? ComponentMetrics.pressedOpacity : 1)
                     : ComponentMetrics.disabledOpacity)
    }
}

/// Secondary button: surface fill with a surface-2 hairline and an ink label.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: ThemeRadius.md, style: .continuous)
        configuration.label
            .textStyle(ThemeType.headline)
            .foregroundStyle(theme.ink)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: ComponentMetrics.buttonHeight)
            .padding(.horizontal, ThemeSpace.s5)
            .background(theme.surface, in: shape)
            .overlay(shape.strokeBorder(theme.surface2, lineWidth: ComponentMetrics.hairline))
            .opacity(isEnabled ? (configuration.isPressed ? ComponentMetrics.pressedOpacity : 1)
                     : ComponentMetrics.disabledOpacity)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
    static var secondaryCompact: SecondaryButtonStyle { SecondaryButtonStyle(fullWidth: false) }
}
