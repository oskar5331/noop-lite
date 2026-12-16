import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            NowView()
                .tabItem { Label("Now", systemImage: "heart.fill") }
            HistoryView()
                .tabItem { Label("History", systemImage: "moon.zzz.fill") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}
