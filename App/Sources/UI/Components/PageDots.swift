import SwiftUI

/// Bottom navigation for the swiped main pages. Active: a 22 pt accent pill and ink label. Inactive:
/// a 6 pt ink-faint dot and ink-muted label. Each dot with its label is one 44 pt target.
struct PageDots<Page: Hashable>: View {
    @Environment(\.theme) private var theme
    let pages: [Page]
    let title: (Page) -> String
    @Binding var selection: Page

    var body: some View {
        HStack(spacing: 0) {
            ForEach(pages, id: \.self) { page in dot(page) }
        }
        .padding(.top, ThemeSpace.s2)
        .padding(.bottom, ThemeSpace.s1)
        .animation(.easeInOut(duration: ComponentMetrics.toggleAnimationSeconds), value: selection)
    }

    private func dot(_ page: Page) -> some View {
        let current = page == selection
        return Button {
            withAnimation(.easeInOut(duration: ComponentMetrics.pageAnimationSeconds)) { selection = page }
        } label: {
            VStack(spacing: ThemeSpace.s2) {
                Capsule()
                    .fill(current ? theme.accent : theme.inkFaint)
                    .frame(width: current ? ComponentMetrics.pageDotActiveWidth : ComponentMetrics.pageDot,
                           height: ComponentMetrics.pageDot)
                Text(title(page))
                    .textStyle(ThemeType.footnote)
                    .foregroundStyle(current ? theme.ink : theme.inkMuted)
            }
            .frame(minWidth: ComponentMetrics.pageDotTargetWidth, minHeight: ThemeSize.touchMin)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title(page))
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}
