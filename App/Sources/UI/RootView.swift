import SwiftUI

/// The three Glance pages, paged horizontally, with labelled page dots. Settings opens from the gear
/// on every page; the Live screen opens from the pulse button on Now.
struct RootView: View {
    enum Page: Int, CaseIterable, Identifiable {
        case now, night, alarm
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .now: return "Now"
            case .night: return "Night"
            case .alarm: return "Alarm"
            }
        }
    }

    @State private var page: Page = .now
    @State private var showSettings = false
    @State private var showLive = false

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                NowView(onSettings: { showSettings = true }, onLive: { showLive = true })
                    .tag(Page.now)
                NightView(onSettings: { showSettings = true })
                    .tag(Page.night)
                AlarmView(onSettings: { showSettings = true })
                    .tag(Page.alarm)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            PageDots(page: $page)
        }
        .background(Glance.bg.ignoresSafeArea())
        .foregroundStyle(Glance.text)
        .tint(Glance.accent)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showLive) { LiveView() }
    }
}

/// Bottom page indicator: a pill for the current page, dots for the others, each with its name.
struct PageDots: View {
    @Binding var page: RootView.Page

    var body: some View {
        HStack(spacing: 8) {
            ForEach(RootView.Page.allCases) { p in
                let current = p == page
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { page = p }
                } label: {
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(current ? Glance.accent : Glance.muted)
                            .frame(width: current ? 22 : 8, height: 8)
                        Text(p.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(current ? Glance.text : Glance.secondary)
                    }
                    .frame(minWidth: 64, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(p.title)
                .accessibilityAddTraits(current ? .isSelected : [])
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .animation(.easeInOut(duration: 0.2), value: page)
    }
}
