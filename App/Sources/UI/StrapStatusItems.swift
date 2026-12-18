import SwiftUI

/// The strap's link and battery as the content of a status line (Now and the workout screens).
struct StrapStatusItems: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var live: LiveState

    var body: some View {
        HStack(spacing: ThemeSpace.s2) {
            if live.bluetoothOff {
                // iOS drops the link without a disconnect, so this state names the cause instead.
                StatusDot(color: theme.danger)
                Text("Bluetooth is off")
            } else {
                StatusDot(color: live.connectionStatusIsActive ? theme.accent
                          : (live.connectionStatusIsIdle ? theme.warning : theme.inkFaint))
                Text("WHOOP 5.0 · \(GlanceText.link(connected: live.connected, encryptedBond: live.encryptedBond))")
                if let pct = live.batteryPct {
                    StatusSeparator()
                    Image(systemName: live.charging == true ? "battery.100percent.bolt" : GlanceText.batterySymbol(pct))
                        .font(.system(size: ComponentMetrics.statusGlyph))
                    Text("\(Int(pct.rounded()))%").monospacedDigit()
                }
                if let pack = GlanceText.packPercent(live.packSocPct) {
                    StatusSeparator()
                    Text("Pack \(pack)").monospacedDigit()
                }
            }
        }
    }
}
