import SwiftUI

/// The strap's link and battery as the content of a status line (Now and the workout screens).
struct StrapStatusItems: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var live: LiveState

    var body: some View {
        VStack(alignment: .leading, spacing: ThemeSpace.s1) {
            HStack(spacing: ThemeSpace.s2) {
                let status = live.linkStatus
                StatusDot(color: status.tone.color(in: theme))
                Text(status.text)
                if status.showsBattery, let pct = live.batteryPct {
                    StatusSeparator()
                    // Final mockup (Oskar, 2026-12-21): just the percent; a bolt right after it only while charging.
                    Text("\(Int(pct.rounded()))%").monospacedDigit()
                    if live.charging == true {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: ComponentMetrics.statusGlyph))
                    }
                }
            }
            // Oskar (2026-12-18): the pack gets its own row under the link line, only while one is attached.
            if !live.bluetoothOff, let pack = GlanceText.packPercent(live.packSocPct) {
                Text("Battery pack \(pack)").monospacedDigit()
                    .padding(.leading, ComponentMetrics.statusDot + ThemeSpace.s2)
            }
        }
    }
}

extension StrapLinkStatus.Tone {
    /// The dot colour for this status, the same on every screen.
    func color(in theme: ThemePalette) -> Color {
        switch self {
        case .good: return theme.accent
        case .limited: return theme.warning
        case .idle: return theme.inkFaint
        case .problem: return theme.danger
        }
    }
}
