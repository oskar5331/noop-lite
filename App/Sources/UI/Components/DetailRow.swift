import SwiftUI

/// A row that says what it does: title (body ink) over a one-line description (footnote ink-muted), with a
/// trailing button, chip or switch. Strap test rows always carry the description, never an info button.
struct DetailRow<Trailing: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    var detail: String?
    var titleColor: Color?
    @ViewBuilder let trailing: Trailing

    init(_ title: String, detail: String? = nil, titleColor: Color? = nil,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.detail = detail
        self.titleColor = titleColor
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: ThemeSpace.s3) {
            VStack(alignment: .leading, spacing: ThemeSpace.s1 / 2) {
                Text(title).textStyle(ThemeType.body).foregroundStyle(titleColor ?? theme.ink)
                if let detail {
                    Text(detail).textStyle(ThemeType.footnote.regular).foregroundStyle(theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, ThemeSpace.s1)
    }
}

/// A switch row with a description: the switch sits where a button would.
struct DetailToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            DetailRow(title, detail: detail)
        }
    }
}

/// Small row button: surface-2 fill, 44 pt tall, headline-size label. `.accent` for the one main action of
/// a group (Play, Save note), `.danger` ink for Reboot and Clear, `.ghost` for a quiet text-only action.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case plain, accent, danger, muted, warning, ghost }

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var kind: Kind = .plain
    var fill = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(ThemeType.callout.semibold)
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.horizontal, ComponentMetrics.pillButtonPadding)
            .frame(maxWidth: fill ? .infinity : nil, minHeight: ThemeSize.touchMin)
            .frame(minWidth: ThemeSize.touchMin)
            .background(background, in: RoundedRectangle(cornerRadius: ThemeRadius.md, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? ComponentMetrics.pressedOpacity : 1)
                     : ComponentMetrics.disabledOpacity)
    }

    private var ink: Color {
        switch kind {
        case .plain: return theme.ink
        case .accent: return theme.onAccent
        case .danger: return theme.danger
        case .muted, .ghost: return theme.inkMuted
        case .warning: return theme.bg
        }
    }

    private var background: Color {
        switch kind {
        case .accent: return theme.accent
        case .warning: return theme.warning
        case .ghost: return Color.clear
        default: return theme.surface2
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static func pill(_ kind: PillButtonStyle.Kind, fill: Bool = false) -> PillButtonStyle {
        PillButtonStyle(kind: kind, fill: fill)
    }
}

/// The line under a page title that says what the page checks (callout ink-muted, no background).
struct PageIntro: View {
    @Environment(\.theme) private var theme
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .textStyle(ThemeType.callout)
            .foregroundStyle(theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: ThemeSpace.s1, bottom: 0, trailing: ThemeSpace.s1))
    }
}

/// Warning banner with one action: "Alarm test running until 11:32 · Restore".
struct NoticeBanner: View {
    @Environment(\.theme) private var theme
    let title: String
    let detail: String
    let action: String
    let onAction: () -> Void

    var body: some View {
        HStack(spacing: ThemeSpace.s3) {
            VStack(alignment: .leading, spacing: ThemeSpace.s1 / 2) {
                Text(title).textStyle(ThemeType.callout.semibold).foregroundStyle(theme.warning)
                Text(detail).textStyle(ThemeType.footnote.regular).foregroundStyle(theme.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action, action: onAction).buttonStyle(.pill(.warning))
        }
        .padding(.vertical, ThemeSpace.s3)
        .padding(.leading, ThemeSpace.s4)
        .padding(.trailing, ThemeSpace.s3)
        .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: ThemeRadius.lg, style: .continuous))
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}

/// Soft pill for a hub row's state ("Running", "Seen 3×"): text only, like the boards.
struct StateChip: View {
    @Environment(\.theme) private var theme
    let text: String
    var warning = false

    var body: some View {
        Text(text)
            .textStyle(ThemeType.footnote)
            .foregroundStyle(warning ? theme.warning : theme.success)
            .padding(.horizontal, ComponentMetrics.chipPadding)
            .frame(minHeight: ComponentMetrics.chipHeight)
            .background(warning ? theme.warningSoft : theme.successSoft, in: Capsule())
    }
}

/// Lays children left to right and wraps to a new line when the row is full (Effect lab presets).
struct FlowLayout: Layout {
    var spacing: CGFloat = ThemeSpace.s2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.items.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
