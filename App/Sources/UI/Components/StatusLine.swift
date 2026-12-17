import SwiftUI

/// Small connection dot.
struct StatusDot: View {
    @Environment(\.theme) private var theme
    var color: Color?

    var body: some View {
        Circle().fill(color ?? theme.accent)
            .frame(width: ComponentMetrics.statusDot, height: ComponentMetrics.statusDot)
    }
}

/// Top line of a main page: status on the left in callout ink-muted, the Settings gear (a 44 pt round
/// button on surface) on the right.
struct StatusLine<Leading: View>: View {
    @Environment(\.theme) private var theme
    let onSettings: () -> Void
    @ViewBuilder let leading: Leading

    var body: some View {
        HStack {
            HStack(spacing: ThemeSpace.s2) { leading }
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.inkMuted)
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            Spacer(minLength: ThemeSpace.s2)
            IconButton(systemImage: "gearshape", label: "Settings", action: onSettings)
        }
        .padding(.leading, ThemeSpace.s5)
        .padding(.trailing, ThemeSpace.s4)
        .padding(.top, ThemeSpace.s2)
    }
}

/// The separator dot between status items (decoration: ink-faint).
struct StatusSeparator: View {
    @Environment(\.theme) private var theme
    var body: some View { Text("·").foregroundStyle(theme.inkFaint).accessibilityHidden(true) }
}
