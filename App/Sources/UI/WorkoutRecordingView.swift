import SwiftUI
import UIKit

/// The recording screen (full-screen cover): live heart rate, elapsed time, the graph, Mark, and a
/// held End. The chevron minimizes without ending; RootView closes the cover when the workout ends.
struct WorkoutRecordingView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var live: LiveState
    @ObservedObject var workout: WorkoutRecorder
    @State private var range: LiveRange = .squeezed
    @State private var ending = false

    /// The recorder's countdown and rest timer advance once a second.
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// This screen calls the squeezed range Dynamic; the Live screen keeps its own name for it.
    private static let ranges: [LiveRange] = [.squeezed, .fiveMinutes, .tenMinutes]
    private static func rangeTitle(_ range: LiveRange) -> String {
        range == .squeezed ? "Dynamic" : range.title
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let active = workout.active {
                ScrollView {
                    VStack(alignment: .leading, spacing: ThemeSpace.s5) {
                        header(active)
                        readout(active)
                        SegmentedControl(label: "Range", options: Self.ranges, title: Self.rangeTitle,
                                         selection: $range)
                        HRGraphCard(range: range, since: active.startedAt)
                        info(active)
                    }
                    .padding(.horizontal, ThemeSpace.s5)
                }
            } else {
                Spacer()
            }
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
        HStack(spacing: ThemeSpace.s3) {
            Text(active.activity ?? "Workout").textStyle(ThemeType.title).lineLimit(1)
            Spacer(minLength: ThemeSpace.s2)
            RecBadge()
        }
    }

    private func readout(_ active: ActiveWorkoutState) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: ThemeSpace.s2) {
            Text(live.heartRate.map(String.init) ?? "--")
                .textStyle(ThemeType.displayLarge)
                .monospacedDigit()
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
    }

    private var markText: String { workout.markCount == 1 ? "1 mark" : "\(workout.markCount) marks" }

    private var actions: some View {
        VStack(spacing: ThemeSpace.s3) {
            Button("Mark") { Task { await workout.mark(source: .button, strapTs: nil, now: Date()) } }
                .buttonStyle(.primary)
            HoldToConfirmButton(title: "End", hint: "hold", onConfirm: end)
        }
        .padding(.horizontal, ThemeSpace.s5)
        .padding(.vertical, ThemeSpace.s3)
    }

    private func end() {
        guard !ending else { return }
        ending = true
        Task {
            await workout.end(now: Date())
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
