import SwiftUI

/// The bottom confirm for the hero's Skip and Turn off, as on the mockup: the question and an amber action in
/// one card, Cancel in a second card below it. Presented as a short sheet so it dims the whole screen.
struct AlarmConfirmSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let title: String
    let actionTitle: String
    let onConfirm: () -> Void
    /// Measured, so large text sizes grow the sheet instead of clipping Cancel.
    @State private var height = ComponentMetrics.confirmSheetHeight

    var body: some View {
        VStack(spacing: ThemeSpace.s2) {
            VStack(spacing: 0) {
                Text(title)
                    .textStyle(ThemeType.footnote)
                    .foregroundStyle(theme.inkMuted)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, ThemeSpace.s3)
                    .padding(.horizontal, ThemeSpace.s4)
                    .frame(maxWidth: .infinity)
                Rectangle().fill(theme.surface2).frame(height: ComponentMetrics.hairline)
                button(actionTitle, color: theme.warning) { onConfirm(); dismiss() }
            }
            .background(theme.surface, in: card)
            button("Cancel", color: theme.accent) { dismiss() }
                .background(theme.surface, in: card)
        }
        .padding(.horizontal, ThemeSpace.s2)
        .padding(.bottom, ThemeSpace.s2)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { proxy in
            Color.clear.preference(key: ConfirmHeightKey.self, value: proxy.size.height)
        })
        .onPreferenceChange(ConfirmHeightKey.self) { if $0 > 0 { height = $0 } }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.hidden)
        .presentationBackground(.clear)
    }

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: ThemeRadius.lg, style: .continuous) }

    private func button(_ text: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .textStyle(ThemeType.value)
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: ComponentMetrics.confirmButtonHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ConfirmHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
