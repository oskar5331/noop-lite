import SwiftUI

/// The undo toast above the bottom bar. It removes itself after `AlarmListTiming.toastSeconds`.
struct AlarmToast: View {
    @Environment(\.theme) private var theme
    let content: AlarmToastContent
    let onUndo: () -> Void
    let onExpire: () -> Void

    var body: some View {
        HStack(spacing: ThemeSpace.s3) {
            Text(content.text).textStyle(ThemeType.body).foregroundStyle(theme.ink).lineLimit(1)
            Spacer(minLength: ThemeSpace.s2)
            Button("Undo", action: onUndo)
                .textStyle(ThemeType.headline)
                .foregroundStyle(theme.accent)
                .frame(minHeight: ThemeSize.touchMin)
        }
        .padding(.horizontal, ThemeSpace.s4)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: ThemeRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ThemeRadius.lg, style: .continuous)
            .strokeBorder(theme.surface2, lineWidth: ComponentMetrics.hairline))
        .shadow(radius: ComponentMetrics.toastShadowRadius)
        .padding(.horizontal, ThemeSpace.s5)
        .accessibilityElement(children: .contain)
        .task(id: content.id) {
            do {
                try await Task.sleep(nanoseconds: UInt64(AlarmListTiming.toastSeconds * 1_000_000_000))
                onExpire()
            } catch {
                // Cancelled: a newer toast replaced this one or the screen went away.
            }
        }
    }
}
