import SwiftUI

/// The strap's link and battery as the content of a status line (Now and the workout screens).
struct StrapStatusItems: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var live: LiveState

    var body: some View {
        VStack(alignment: .leading, spacing: ThemeSpace.s1) {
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
                        // Final mockup (Oskar, 2026-12-21): just the percent; a bolt right after it only while charging.
                        Text("\(Int(pct.rounded()))%").monospacedDigit()
                        if live.charging == true {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: ComponentMetrics.statusGlyph))
                        }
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
