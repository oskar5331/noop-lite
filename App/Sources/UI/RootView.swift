import SwiftUI

/// The four Glance pages, paged horizontally, with labelled page dots. Settings opens from the gear
/// on every page; the Live screen opens from the pulse button on Now.
struct RootView: View {
    enum Page: Int, CaseIterable, Identifiable {
        case now, night, alarm, workouts
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .now: return "Now"
            case .night: return "Night"
            case .alarm: return "Alarm"
            case .workouts: return "Workouts"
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
    @EnvironmentObject private var model: AppModel
    @State private var page: RootView.Page = .now
    @State private var showSettings = false
    @State private var showLive = false
    @State private var showSetup = false
    @State private var showRecording = false

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                NowView(onSettings: { showSettings = true }, onLive: { showLive = true },
                        workoutActions: WorkoutLauncher.Actions(
                            onSetup: { showSetup = true }, onRecording: { showRecording = true },
                            onPastWorkouts: { withAnimation { page = .workouts } }))
                    .tag(RootView.Page.now)
                NightView(onSettings: { showSettings = true })
                    .tag(RootView.Page.night)
                AlarmView(onSettings: { showSettings = true })
                    .tag(RootView.Page.alarm)
                WorkoutsView(isCurrent: page == .workouts, workout: model.workout,
                             onSettings: { showSettings = true }, onNew: { showSetup = true })
                    .tag(RootView.Page.workouts)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            PageDots(pages: RootView.Page.allCases, title: \.title, selection: $page)
        }
        .background(theme.bg.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .sheet(isPresented: $showSettings) { SettingsView().themed() }
        .sheet(isPresented: $showLive) { LiveView().themed() }
        .modifier(WorkoutPresentation(workout: model.workout, page: $page, showSetup: $showSetup,
                                      showRecording: $showRecording))
    }
}

/// The setup sheet and the recording cover. The recording opens whenever a workout becomes active
/// (Start, Quick start, or one resumed after the app was killed), once the setup sheet is gone, and
/// closes when it ends, landing on the Workouts page.
private struct WorkoutPresentation: ViewModifier {
    @ObservedObject var workout: WorkoutRecorder
    @Binding var page: RootView.Page
    @Binding var showSetup: Bool
    @Binding var showRecording: Bool
    @State private var recordingAfterSetup = false

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showSetup, onDismiss: {
                if recordingAfterSetup {
                    recordingAfterSetup = false
                    showRecording = workout.active != nil
                }
            }) { WorkoutSetupView().themed() }
            .fullScreenCover(isPresented: $showRecording) { WorkoutRecordingView(workout: workout).themed() }
            .onChange(of: workout.active != nil) { _, isActive in
                if isActive {
                    if showSetup {
                        recordingAfterSetup = true
                        showSetup = false
                    } else {
                        showRecording = true
                    }
                } else {
                    showRecording = false
                    withAnimation { page = .workouts }
                }
            }
    }
}
