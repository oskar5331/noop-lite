import SwiftUI

/// Pill chips for Strap test results: Pass (success on success-soft), Waiting/Unknown (warning on
/// warning-soft), Fail (danger on danger-soft). The word carries the meaning; colour supports it.
struct ResultChip: View {
    enum Kind { case pass, waiting, fail }

    @Environment(\.theme) private var theme
    let kind: Kind
    let text: String

    var body: some View {
        HStack(spacing: ThemeSpace.s1) {
            Image(systemName: symbol)
                .font(.system(size: ComponentMetrics.chipGlyph, weight: .bold))
                .accessibilityHidden(true)
            Text(text)
        }
        .textStyle(ThemeType.footnote)
        .foregroundStyle(colors.ink)
        .padding(.horizontal, ComponentMetrics.chipPadding)
        .frame(minHeight: ComponentMetrics.chipHeight)
        .background(colors.fill, in: Capsule())
    }

    private var symbol: String {
        switch kind {
        case .pass: return "checkmark"
        case .waiting: return "clock"
        case .fail: return "xmark"
        }
    }

    private var colors: (ink: Color, fill: Color) {
        switch kind {
        case .pass: return (theme.success, theme.successSoft)
        case .waiting: return (theme.warning, theme.warningSoft)
        case .fail: return (theme.danger, theme.dangerSoft)
        }
    }
}

/// The "Experiment" badge beside the Strap test title (warning on warning-soft).
struct NoticeBadge: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .textStyle(ThemeType.overline)
            .foregroundStyle(theme.warning)
            .padding(.horizontal, ComponentMetrics.chipPadding)
            .frame(minHeight: ComponentMetrics.chipHeight)
            .background(theme.warningSoft, in: Capsule())
    }
}
