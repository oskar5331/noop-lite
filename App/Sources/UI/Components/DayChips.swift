import SwiftUI

/// Seven 44 pt round chips. Selected: accent fill with on-accent letter. Unselected: surface-2
/// outline, ink letter.
struct DayChips: View {
    @Environment(\.theme) private var theme
    /// `Calendar` weekdays in display order.
    let days: [Int]
    let selected: Set<Int>
    let letter: (Int) -> String
    let name: (Int) -> String
    let onToggle: (Int) -> Void

    var body: some View {
        HStack(spacing: ThemeSpace.s1 + ThemeSpace.s1 / 2) {
            ForEach(days, id: \.self) { day in chip(day) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Repeat days")
    }

    private func chip(_ day: Int) -> some View {
        let on = selected.contains(day)
        return Button { onToggle(day) } label: {
            Text(letter(day))
                .textStyle(ThemeType.callout.semibold)
                .foregroundStyle(on ? theme.onAccent : theme.ink)
                .frame(width: ThemeSize.touchMin, height: ThemeSize.touchMin)
                .background(Circle().fill(on ? theme.accent : Color.clear))
                .overlay(Circle().strokeBorder(on ? Color.clear : theme.surface2, lineWidth: ComponentMetrics.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name(day))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
