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
    /// The Alarm page's edit sheet or confirm dialog is up (a ring cover cannot present over it).
    @State private var alarmEditorOpen = false

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                NowView(onSettings: { showSettings = true }, onLive: { showLive = true },
                        workoutActions: WorkoutLauncher.Actions(
                            onSetup: { showSetup = true }, onRecording: openRecording,
                            onPastWorkouts: { withAnimation { page = .workouts } }))
                    .tag(RootView.Page.now)
                NightView(onSettings: { showSettings = true })
                    .tag(RootView.Page.night)
                AlarmView(onSettings: { showSettings = true }, editorOpen: $alarmEditorOpen)
                    .tag(RootView.Page.alarm)
                WorkoutsView(isCurrent: page == .workouts, workout: model.workout,
                             onSettings: { showSettings = true }, onNew: { showSetup = true },
                             onRecording: openRecording)
                    .tag(RootView.Page.workouts)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            PageDots(pages: RootView.Page.allCases, title: \.title, selection: $page)
        }
        .floatingMarkHost(suppressed: showSettings || showLive || showSetup || showRecording || alarmEditorOpen)
        .background(theme.bg.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .modifier(WorkoutPresentation(workout: model.workout, page: $page, showSettings: $showSettings,
                                      showLive: $showLive, showSetup: $showSetup,
                                      showRecording: $showRecording))
        .modifier(AlarmRingingPresentation(
            sheetOpen: showSettings || showLive || showSetup || showRecording || alarmEditorOpen,
            closeSheets: {
                showSettings = false; showLive = false; showSetup = false; showRecording = false
            },
            recordingOpen: showRecording,
            reopenRecording: { showRecording = model.workout.active != nil }))
    }

    /// Now's REC button. Off then on the next run loop, so a flag left true by a presentation that
    /// never happened still opens the cover.
    private func openRecording() {
        showRecording = false
        DispatchQueue.main.async { showRecording = true }
    }
}

/// The settings, live and setup sheets and the recording cover. The recording opens whenever a
/// workout becomes active (Start, Quick start, or one resumed after the app was killed, even before
/// the first render), once any sheet is gone (a cover cannot present over one), and closes when it
/// ends, landing on the Workouts page under the ended workout's overview sheet.
private struct WorkoutPresentation: ViewModifier {
    @ObservedObject var workout: WorkoutRecorder
    @Binding var page: RootView.Page
    @Binding var showSettings: Bool
    @Binding var showLive: Bool
    @Binding var showSetup: Bool
    @Binding var showRecording: Bool
    @State private var recordingAfterSheet = false
    /// The workout whose End was just held; its overview opens once the recording cover is gone.
    @State private var endingWorkout: Int64?
    @State private var summary: WorkoutRef?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showSettings, onDismiss: presentPending) { SettingsView().floatingMarkHost().themed() }
            .sheet(isPresented: $showLive, onDismiss: presentPending) { LiveView().floatingMarkHost().themed() }
            .sheet(isPresented: $showSetup, onDismiss: presentPending) { WorkoutSetupView().floatingMarkHost().themed() }
            .fullScreenCover(isPresented: $showRecording, onDismiss: presentSummary) {
                WorkoutRecordingView(workout: workout, onEnding: { endingWorkout = $0 }).floatingMarkHost().themed()
            }
            .sheet(item: $summary) { WorkoutSummaryView(workoutId: $0.id).floatingMarkHost().themed() }
            .onChange(of: workout.active != nil, initial: true) { wasActive, isActive in
                if isActive {
                    if showSetup || showSettings || showLive {
                        recordingAfterSheet = true
                        showSetup = false
                        showSettings = false
                        showLive = false
                    } else {
                        showRecording = true
                    }
                } else if wasActive || showRecording {
                    recordingAfterSheet = false
                    showRecording = false
                    withAnimation { page = .workouts }
                }
            }
    }

    /// After the cover closes: the overview of a workout that just ended. A cover minimized while the
    /// workout still records leaves nothing to show.
    private func presentSummary() {
        defer { endingWorkout = nil }
        guard workout.active == nil, let id = endingWorkout else { return }
        summary = WorkoutRef(id: id)
    }

    private func presentPending() {
        guard recordingAfterSheet, !showSetup, !showSettings, !showLive else { return }
        recordingAfterSheet = false
        showRecording = workout.active != nil
    }
}
