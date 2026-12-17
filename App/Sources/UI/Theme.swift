import SwiftUI
import UIKit

/// Glance palette (design canvas variant C), dark and light, following the system appearance.
enum Glance {
    private static func dyn(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    static let bg = dyn(0x0B0D10, 0xF4F5F7)
    static let card = dyn(0x171A1F, 0xFFFFFF)
    static let text = dyn(0xF2F4F5, 0x14171C)
    static let secondary = dyn(0xA3ABB4, 0x5A626C)
    static let divider = dyn(0x262A31, 0xE2E5E9)
    static let track = dyn(0x262A31, 0xE2E5E9)
    static let muted = dyn(0x3A3F47, 0xC9CED5)
    static let accent = dyn(0x4FD1A5, 0x11826A)
    /// Text and icons drawn on an accent fill.
    static let onAccent = dyn(0x0B0D10, 0xFFFFFF)
    static let ring = dyn(0x8FB8FF, 0x2F6FD6)
    static let pulse = dyn(0xFF5A5F, 0xD93A40)
    static let destructive = dyn(0xFF8A80, 0xC0362C)
    static let warning = dyn(0xF2B84B, 0xA86A00)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Round 44 pt icon button on a card-coloured disc (gear, close, pulse).
struct CircleIconButton: View {
    let systemImage: String
    let label: String
    var tint: Color = Glance.secondary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(Glance.card, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The header every page shares: a status line on the left, the Settings gear on the right.
struct PageHeader<Leading: View>: View {
    let onSettings: () -> Void
    @ViewBuilder let leading: Leading

    var body: some View {
        HStack {
            leading
                .font(.system(size: 14))
                .foregroundStyle(Glance.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            CircleIconButton(systemImage: "gearshape", label: "Settings", action: onSettings)
        }
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .padding(.top, 8)
    }
}

/// Small coloured status dot.
struct StatusDot: View {
    var color: Color = Glance.accent
    var body: some View { Circle().fill(color).frame(width: 8, height: 8) }
}

/// Rounded card with the Glance surface colour.
struct GlanceCard<Content: View>: View {
    var radius: CGFloat = 20
    var padding: CGFloat = 16
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Glance.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Small label over a big value (Wear / Synced tiles).
struct ValueTile: View {
    let label: String
    let value: String
    var body: some View {
        GlanceCard(radius: 16, padding: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.system(size: 12)).foregroundStyle(Glance.secondary)
                Text(value).font(.system(size: 20, weight: .bold)).foregroundStyle(Glance.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Grouped-list look for Settings and the Strap test screens.
    func glanceList() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Glance.bg.ignoresSafeArea())
            .tint(Glance.accent)
    }

    func glanceRow() -> some View { listRowBackground(Glance.card) }
}
