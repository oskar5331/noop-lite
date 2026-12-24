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
/// button on surface) on the right, with optional sync and + buttons (Alarm) before it.
struct StatusLine<Leading: View>: View {
    @Environment(\.theme) private var theme
    let onSettings: () -> Void
    let onAdd: (() -> Void)?
    let onSync: (() -> Void)?
    let leading: Leading

    init(onSettings: @escaping () -> Void, onAdd: (() -> Void)? = nil, onSync: (() -> Void)? = nil,
         @ViewBuilder leading: () -> Leading) {
        self.onSettings = onSettings
        self.onAdd = onAdd
        self.onSync = onSync
        self.leading = leading()
    }

    var body: some View {
        HStack {
            HStack(spacing: ThemeSpace.s2) { leading }
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.inkMuted)
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            Spacer(minLength: ThemeSpace.s2)
            if let onSync {
                IconButton(systemImage: "arrow.triangle.2.circlepath", label: "Sync alarms", action: onSync)
            }
            if let onAdd {
                IconButton(systemImage: "plus", label: "Add alarm", tint: theme.accent, action: onAdd)
            }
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
