import SwiftUI

// Hand-written glue around the generated theme (Theme.generated.swift, ThemeTokens.swift): how a
// palette value becomes a Color, how text styles become Fonts, and how the active theme reaches views.
// Views read `@Environment(\.theme)` roles, `ThemeSpace`/`ThemeRadius`/`ThemeSize`/`ComponentMetrics`
// and `.textStyle(...)`; they never contain a colour or size literal.

extension Color {
    /// A 0xRRGGBB palette value.
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255, opacity: 1)
    }
}

extension Theme {
    /// Toggle knob. Fixed white in every theme per the CVI Toggle component, so it is not a palette role.
    static let toggleKnob = Color.white
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(palette: .dark)
}

extension EnvironmentValues {
    /// The active theme. Set once at the root by `.themed()`.
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

// MARK: - Type

extension ThemeTextStyle {
    /// The same style at weight 400 (tile labels, footers: the README's "no caps, 400" variant).
    var regular: ThemeTextStyle {
        ThemeTextStyle(name: name + "-regular", size: size, lineHeight: lineHeight, weight: Self.regularWeight,
                       tracking: 0, monospaced: monospaced)
    }

    /// Weight 500 (unselected segments).
    var medium: ThemeTextStyle { withWeight(Self.mediumWeight) }
    /// Weight 600 (selected segments, day chips).
    var semibold: ThemeTextStyle { withWeight(Self.semiboldWeight) }

    private func withWeight(_ weight: Int) -> ThemeTextStyle {
        ThemeTextStyle(name: "\(name)-\(weight)", size: size, lineHeight: lineHeight, weight: weight,
                       tracking: tracking, monospaced: monospaced)
    }

    private static let regularWeight = 400
    private static let mediumWeight = 500
    private static let semiboldWeight = 600
}

extension Font {
    /// A CVI text style. Inter is not bundled, so sans roles use the system font (SF Pro) at the same
    /// size and weight, and mono roles use SF Mono (`.monospaced`). The README allows this fallback.
    static func token(_ style: ThemeTextStyle) -> Font {
        .system(size: style.size, weight: Font.Weight(cssWeight: style.weight),
                design: style.monospaced ? .monospaced : .default)
    }
}

extension Font.Weight {
    init(cssWeight: Int) {
        switch cssWeight {
        case ..<350: self = .light
        case ..<450: self = .regular
        case ..<550: self = .medium
        case ..<650: self = .semibold
        case ..<750: self = .bold
        default: self = .heavy
        }
    }
}

extension View {
    /// Font plus tracking of a CVI text style.
    func textStyle(_ style: ThemeTextStyle) -> some View {
        font(.token(style)).tracking(style.tracking)
    }

    /// Resolve the theme the user picked (Settings → Appearance) and hand it to every view below,
    /// with the matching system colour scheme so pickers, sheets and the status bar agree.
    func themed() -> some View { modifier(ThemeRoot()) }
}

private struct ThemeRoot: ViewModifier {
    @AppStorage(ThemeChoice.storageKey) private var choice: ThemeChoice = .dark
    @Environment(\.colorScheme) private var systemScheme

    func body(content: Content) -> some View {
        let theme = Theme(palette: choice.palette(systemIsDark: systemScheme == .dark))
        content
            .environment(\.theme, theme)
            .preferredColorScheme(choice.forcesDark.map { $0 ? ColorScheme.dark : ColorScheme.light })
            .tint(theme.accent)
    }
}
