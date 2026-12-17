import SwiftUI
import UIKit

/// A button that acts only after being held: a danger tint fills from the left while the finger is
/// down, and letting go early cancels. For actions a stray tap must not trigger (ending a workout).
struct HoldToConfirmButton: View {
    /// Long enough that a pocket or a bumped screen cannot end a workout, short enough to feel
    /// deliberate rather than slow.
    static let holdSeconds: TimeInterval = 1.5

    @Environment(\.theme) private var theme
    let title: String
    let hint: String
    let onConfirm: () -> Void
    @State private var progress = 0.0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ThemeRadius.md, style: .continuous)
        ZStack(alignment: .leading) {
            Rectangle().fill(theme.dangerSoft).scaleEffect(x: progress, anchor: .leading)
            HStack(spacing: ThemeSpace.s2) {
                Text(title).textStyle(ThemeType.headline)
                Text(hint).textStyle(ThemeType.micro).foregroundStyle(theme.inkMuted)
            }
            .foregroundStyle(theme.danger)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .frame(height: ComponentMetrics.buttonHeight)   // the fill's Rectangle would otherwise grow without bound
        .background(theme.surface)
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.danger, lineWidth: ComponentMetrics.hairline))
        .contentShape(shape)
        .onLongPressGesture(minimumDuration: Self.holdSeconds, maximumDistance: ThemeSize.touchMin,
                            perform: confirm, onPressingChanged: pressing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint("Press and hold")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onConfirm)
    }

    private func pressing(_ down: Bool) {
        if down {
            withAnimation(.linear(duration: Self.holdSeconds)) { progress = 1 }
        } else {
            withAnimation(.easeOut(duration: ComponentMetrics.toggleAnimationSeconds)) { progress = 0 }
        }
    }

    private func confirm() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onConfirm()
    }
}
