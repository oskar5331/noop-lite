import SwiftUI

/// Three to four equal segments. Track surface (surface-2 in light, so it stands off a white card),
/// selected segment control-on with ink text, others ink-muted.
struct SegmentedControl<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    let label: String
    let options: [Value]
    let title: (Value) -> String
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: ThemeSpace.s1) {
            ForEach(options, id: \.self) { option in
                segment(option, title(option))
            }
        }
        .padding(ThemeSpace.s1)
        .background(trackColor, in: RoundedRectangle(cornerRadius: ThemeRadius.md, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    /// surface in dark, surface-2 in light: the light surface is white like the card it sits on.
    private var trackColor: Color { theme.palette.id == ThemePalette.light.id ? theme.surface2 : theme.surface }

    private func segment(_ value: Value, _ title: String) -> some View {
        let selected = value == selection
        return Button {
            withAnimation(.easeInOut(duration: ComponentMetrics.toggleAnimationSeconds)) { selection = value }
        } label: {
            Text(title)
                .textStyle(selected ? ThemeType.callout.semibold : ThemeType.callout.medium)
                .foregroundStyle(selected ? theme.ink : theme.inkMuted)
                .lineLimit(1)
                .minimumScaleFactor(ComponentMetrics.valueMinScale)
                .frame(maxWidth: .infinity, minHeight: ComponentMetrics.segmentHeight)
                .background(selected ? theme.controlOn : Color.clear,
                            in: RoundedRectangle(cornerRadius: ThemeRadius.sm, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
