import SwiftUI
import UIKit

/// The recording screen (full-screen cover): live heart rate, elapsed time and max, a range picker and
/// the graph, the rest countdown, Mark, and a held End. The chevron minimizes without ending; RootView closes the cover when the workout ends.
struct WorkoutRecordingView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var live: LiveState
    @ObservedObject var workout: WorkoutRecorder
    /// Called with the workout's id just before End, so the caller can show its overview afterwards.
    var onEnding: (Int64) -> Void = { _ in }
    @State private var range: WorkoutGraphRange = .dynamic
    @State private var ending = false

    /// Re-evaluates the recorder's clock once a second while the cover is showing; the rest cues
    /// themselves ride the app's 0.25 s timer and strap frames.
    /// @State for the same reason as `HRGraphCard.tick`: a `let` timer restarts on every redraw.
    @State private var tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// Fixed layout, no scrolling: everything fits an iPhone 13 to 15 screen.
    var body: some View {
        VStack(spacing: ThemeSpace.s4) {
            topBar
            if let active = workout.active {
                VStack(alignment: .leading, spacing: ThemeSpace.s4) {
                    header(active)
                    readout(active)
                    SegmentedControl(label: "Range", options: WorkoutGraphRange.allCases, title: \.title,
                                     selection: $range)
                    HRGraphCard(title: range.title, makeAxis: range.makeAxis, axisKey: AnyHashable(range),
                                since: active.startedAt)
                    info(active)
                }
                .padding(.horizontal, ThemeSpace.s5)
            }
            Spacer(minLength: 0)
            actions
        }
        .background(theme.bg.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            workout.tick(now: Date(), bpm: nil)
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onReceive(tick) { _ in workout.tick(now: Date(), bpm: nil) }
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack(spacing: ThemeSpace.s3) {
            IconButton(systemImage: "chevron.down", label: "Minimize", tint: theme.ink) { dismiss() }
            StrapStatusItems()
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.inkMuted)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ThemeSpace.s4)
        .padding(.top, ThemeSpace.s2)
    }

    private func header(_ active: ActiveWorkoutState) -> some View {
        VStack(alignment: .leading, spacing: ThemeSpace.s1) {
            HStack(spacing: ThemeSpace.s3) {
                Text(active.activity ?? "Workout").textStyle(ThemeType.title).lineLimit(1)
                Spacer(minLength: ThemeSpace.s2)
                RecBadge()
            }
            if let rest = WorkoutText.restSetting(active.setup) {
                Label(rest, systemImage: "timer")
                    .textStyle(ThemeType.callout)
                    .foregroundStyle(theme.inkMuted)
                    .lineLimit(1)
            }
        }
    }

    private func readout(_ active: ActiveWorkoutState) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: ThemeSpace.s2) {
            Text(live.heartRate.map(String.init) ?? "--")
                .textStyle(ThemeType.displayLarge)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(ComponentMetrics.displayMinScale)
            Text("bpm").textStyle(ThemeType.callout).foregroundStyle(theme.inkMuted)
            Spacer(minLength: ThemeSpace.s2)
            VStack(alignment: .trailing, spacing: ThemeSpace.s1) {
                ElapsedText(since: active.startedAt).textStyle(ThemeType.value)
                Text(workout.maxBpm.map { "max \($0)" } ?? "max --")
                    .textStyle(ThemeType.callout)
                    .foregroundStyle(theme.inkMuted)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func info(_ active: ActiveWorkoutState) -> some View {
        HStack(spacing: ThemeSpace.s2) {
            Text("\(active.placement.displayName) · \(markText)")
                .textStyle(ThemeType.callout)
                .foregroundStyle(theme.inkMuted)
            Spacer(minLength: ThemeSpace.s2)
            if let remaining = workout.restRemaining {
                ResultChip(kind: .waiting, text: "Rest \(WorkoutText.restCountdown(remaining))")
            }
        }
        .frame(minHeight: ComponentMetrics.chipHeight)
    }

    private var markText: String { workout.markCount == 1 ? "1 mark" : "\(workout.markCount) marks" }

    private var actions: some View {
        HStack(spacing: ThemeSpace.s3) {
            Button("Mark") { Task { await workout.mark(source: .button, strapTs: nil, now: Date()) } }
                .buttonStyle(.primary)
            HoldToConfirmButton(title: "End", hint: "hold", onConfirm: end)
        }
        .padding(.horizontal, ThemeSpace.s5)
        .padding(.bottom, ThemeSpace.s3)
    }

    private func end() {
        guard !ending, let id = workout.active?.workoutId else { return }
        ending = true
        let syncWasRunning = live.backfilling
        onEnding(id)
        Task {
            await workout.end(now: Date(), syncInProgress: syncWasRunning)
            ending = false   // still recording if the store refused; RootView closes the cover otherwise
        }
    }
}

/// The red REC marker beside the activity name.
private struct RecBadge: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: ThemeSpace.s1) {
            Circle().fill(theme.danger).frame(width: ComponentMetrics.statusDot, height: ComponentMetrics.statusDot)
            Text("REC").textStyle(ThemeType.overline).foregroundStyle(theme.danger)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Recording")
    }
}
