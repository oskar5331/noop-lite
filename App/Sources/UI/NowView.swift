import SwiftUI

/// Now: live heart rate inside the tracker ring, strap state on top, Wear and Synced tiles below.
struct NowView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var repo: Repository
    let onSettings: () -> Void
    let onLive: () -> Void
    let workoutActions: WorkoutLauncher.Actions

    var body: some View {
        VStack(spacing: 0) {
            StatusLine(onSettings: onSettings) { StrapStatusItems() }
            Spacer(minLength: ThemeSpace.s3)
            VStack(spacing: ThemeSpace.s6) {
                TrackerRing(fraction: model.ringTracker == .none ? nil : ringState.fraction,
                            heartRate: live.heartRate, isLive: live.connected && live.heartRate != nil,
                            onPulse: onLive)
                if let caption = ringState.caption {
                    Text(caption)
                        .textStyle(ThemeType.callout)
                        .foregroundStyle(theme.inkMuted)
                        .monospacedDigit()
                }
                VStack(spacing: ThemeSpace.s4) {
                    tiles
                    WorkoutLauncher(workout: model.workout, actions: workoutActions)
                }
            }
            .padding(.horizontal, ThemeSpace.s5)
            Spacer(minLength: ThemeSpace.s3)
        }
        .task { await repo.refreshCoverage() }
    }

    private var ringState: (fraction: Double, caption: String?) {
        RingProgress.ring(for: model.ringTracker, steps: repo.stepsToday, stepGoal: model.stepGoal,
                          batteryPct: live.batteryPct, coveragePct: repo.todayCoverage?.percent)
    }

    private var tiles: some View {
        HStack(spacing: ThemeSpace.s3) {
            Tile(label: "Wear", value: live.connected ? (live.worn ? "On wrist" : "Off wrist") : "--")
            TimelineView(.periodic(from: .now, by: GlanceText.syncedRefreshSeconds)) { ctx in
                Tile(label: "Synced", value: GlanceText.ago(live.lastSyncedAt, now: ctx.date))
            }
        }
    }
}
