import SwiftUI

// GroupedList: an overline caps header in ink-muted, then a surface block (radius-lg) of rows at
// row-height with surface-2 hairlines. Labels body ink, values callout ink-muted. Actions in accent,
// destructive actions in danger. Built on the system List so navigation and accessibility stay native.

extension View {
    /// Style a `List` as CVI grouped lists on `bg`, with themed switches.
    func groupedList() -> some View { modifier(GroupedListStyle()) }

    /// Style the rows of one `Section`.
    func groupedRows() -> some View { modifier(GroupedRowStyle()) }
}

private struct GroupedListStyle: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(theme.bg.ignoresSafeArea())
            .environment(\.defaultMinListRowHeight, ThemeSize.rowHeight)
            .toggleStyle(ThemeToggleStyle())
            .textStyle(ThemeType.body)
            .foregroundStyle(theme.ink)
    }
}

private struct GroupedRowStyle: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content
            .listRowBackground(theme.surface)
            .listRowSeparatorTint(theme.surface2)
    }
}

/// Overline caps section header.
struct GroupHeader: View {
    @Environment(\.theme) private var theme
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .textStyle(ThemeType.overline)
            .foregroundStyle(theme.inkMuted)
    }
}

/// Footer under a group: callout ink-muted.
struct GroupFooter: View {
    @Environment(\.theme) private var theme
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).textStyle(ThemeType.footnote.regular).foregroundStyle(theme.inkMuted)
    }
}

/// Label (body ink) and value (callout ink-muted).
struct ValueRow: View {
    @Environment(\.theme) private var theme
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: ThemeSpace.s2) {
            Text(label).textStyle(ThemeType.body).foregroundStyle(theme.ink)
            Spacer(minLength: ThemeSpace.s2)
            Text(value).textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A tappable row: accent for actions, danger for destructive ones.
struct ActionRow: View {
    @Environment(\.theme) private var theme
    let title: String
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .textStyle(ThemeType.body)
                .foregroundStyle(destructive ? theme.danger : theme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
