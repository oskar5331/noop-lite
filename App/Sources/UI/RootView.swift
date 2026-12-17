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

    var body: some View {
        Pages().themed()
    }
}

/// Split from `RootView` so it reads the theme that `.themed()` provides.
private struct Pages: View {
    @Environment(\.theme) private var theme
    @State private var page: RootView.Page = .now
    @State private var showSettings = false
    @State private var showLive = false

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                NowView(onSettings: { showSettings = true }, onLive: { showLive = true })
                    .tag(RootView.Page.now)
                NightView(onSettings: { showSettings = true })
                    .tag(RootView.Page.night)
                AlarmView(onSettings: { showSettings = true })
                    .tag(RootView.Page.alarm)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            PageDots(pages: RootView.Page.allCases, title: \.title, selection: $page)
        }
        .background(theme.bg.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .sheet(isPresented: $showSettings) { SettingsView().themed() }
        .sheet(isPresented: $showLive) { LiveView().themed() }
    }
}
