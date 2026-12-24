import SwiftUI
import UIKit

/// The red card that replaces the hero while the next alarm is not on the strap.
struct AlarmsNotSetCard: View {
    @Environment(\.theme) private var theme
    let reason: AlarmNotSetReason
    let onReconnect: () -> Void

    var body: some View {
        VStack(spacing: ThemeSpace.s4) {
            HStack(spacing: ThemeSpace.s4) {
                Image(systemName: "bell.slash")
                    .font(.system(size: ComponentMetrics.iconGlyph, weight: .medium))
                    .foregroundStyle(theme.dangerSoft)
                    .frame(width: ThemeSize.touchMin, height: ThemeSize.touchMin)
                    .background(theme.danger, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: ThemeSpace.s1) {
                    Text("Alarms not set").textStyle(ThemeType.headline).foregroundStyle(theme.danger)
                    Text(reason.text).textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
                }
                Spacer(minLength: 0)
            }
            Button(reason.actionTitle, action: onReconnect)
                .buttonStyle(.secondary)
        }
        .padding(ThemeSpace.s4)
        .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: ThemeRadius.lg, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    /// Reconnect scans for the strap, Retry rewrites the list; a Bluetooth problem is fixed in iOS Settings.
    static func perform(_ reason: AlarmNotSetReason, scan: () -> Void, retry: () -> Void) {
        guard reason.opensSettings else { return reason == .strapNotConnected ? scan() : retry() }
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}
