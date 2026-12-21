import SwiftUI

extension Color {
    /// A 0xRRGGBB palette value (the app's own copy lives in UI/Theme/Theme.swift, which needs the whole app).
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255, opacity: 1)
    }
}
