import SwiftUI

/// Under the tiles on Now: Quick start and Set up, or one button back into the recording while a
/// workout runs, and a link to the list.
struct WorkoutLauncher: View {
    struct Actions {
        let onSetup: () -> Void
        let onRecording: () -> Void
        let onPastWorkouts: () -> Void
    }

    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var workout: WorkoutRecorder
    let actions: Actions
    @State private var startFailed = false
    @State private var starting = false

    var body: some View {
        VStack(spacing: ThemeSpace.s2) {
            if let active = workout.active {
                recordingButton(active)
            } else {
                HStack(spacing: ThemeSpace.s3) {
                    Button("Quick start", action: quickStart).buttonStyle(.primary)
                    Button("Set up", action: actions.onSetup).buttonStyle(.secondary)
                }
                .disabled(starting)
                if startFailed {
                    Text("Couldn't start. Try again.").textStyle(ThemeType.footnote).foregroundStyle(theme.warning)
                }
            }
            Button(action: actions.onPastWorkouts) {
                Text("Past workouts")
                    .textStyle(ThemeType.callout)
                    .foregroundStyle(theme.accent)
                    .frame(minHeight: ThemeSize.touchMin)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .onChange(of: workout.active?.workoutId) { startFailed = false }
    }

    private func recordingButton(_ active: ActiveWorkoutState) -> some View {
        Button(action: actions.onRecording) {
            HStack(spacing: ThemeSpace.s2) {
                Text(active.activity ?? "Workout").lineLimit(1)
                Spacer(minLength: ThemeSpace.s2)
                Circle().fill(theme.onAccent).frame(width: ComponentMetrics.statusDot, height: ComponentMetrics.statusDot)
                Text("REC")
                ElapsedText(since: active.startedAt).textStyle(ThemeType.headline)
            }
        }
        .buttonStyle(.primary)
        .accessibilityHint("Opens the recording")
    }

    private func quickStart() {
        guard !starting else { return }
        starting = true
        startFailed = false
        Task {
            defer { starting = false }
            switch await model.quickStartWorkout() {
            case .recording, .alreadyRecording: break   // RootView presents the recording when the workout becomes active
            case .needsSetup: actions.onSetup()
            case .failed: startFailed = true
            }
        }
    }
}

/// Time since `since`, ticking in whole seconds on the workout's own second boundary.
struct ElapsedText: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { ctx in
            Text(WorkoutText.elapsed(since: since, now: ctx.date)).monospacedDigit()
        }
    }
}
