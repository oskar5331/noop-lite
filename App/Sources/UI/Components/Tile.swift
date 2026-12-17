import SwiftUI

/// Flat surface card. `radius-xl` and `space-4` padding for large cards (graph, Night cards).
struct Card<Content: View>: View {
    @Environment(\.theme) private var theme
    var radius: CGFloat = ThemeRadius.xl
    var padding: CGFloat = ThemeSpace.s4
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// A surface card (radius-lg, space-3 padding): an overline-size label in ink-muted over a value in
/// the value style. Two per row.
struct Tile: View {
    @Environment(\.theme) private var theme
    let label: String
    let value: String

    var body: some View {
        Card(radius: ThemeRadius.lg, padding: ThemeSpace.s3) {
            VStack(alignment: .leading, spacing: ThemeSpace.s1) {
                Text(label)
                    .textStyle(ThemeType.overline.regular)
                    .foregroundStyle(theme.inkMuted)
                Text(value)
                    .textStyle(ThemeType.value)
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(ComponentMetrics.valueMinScale)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
